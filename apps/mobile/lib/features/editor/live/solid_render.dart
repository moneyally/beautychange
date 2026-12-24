import 'dart:async';
import 'dart:typed_data';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:flutter/widgets.dart';

/// 저장할 그림이 온전히 그려졌는지 보고, 아니면 다시 그린다.
/// 그래픽 장치는 덜 그린 그림도 오류 없이 돌려줄 때가 있다: 아이폰은 앱이 뒤로 가면 그리기를 거절하고,
/// 흉내 폰에서는 32줄마다 빈 띠가 생겼다 (2026-12-24, 저장된 사진에 흰 줄). 빈 칸은 투명하게 남아 JPEG 에서 흰색이 된다.

/// 다시 그려 보는 횟수 (처음 포함).
const solidTries = 4;

/// 안 그려진 칸이 있나. 경계가 살짝 비치는 것(반투명)이나 점 몇 개는 세지 않는다.
bool hasHoles(Uint8List rgba) {
  var n = 0;
  for (var i = 3; i < rgba.length; i += 4) {
    if (rgba[i] < 128 && ++n > 64) return true;
  }
  return false;
}

/// 원본 사진 자체에 투명한 데가 있나 (투명 PNG). 작게 풀어 본다.
Future<bool> isSeeThrough(String path) async {
  final small = await decodePhoto(path, maxLongEdge: 512);
  try {
    final data = await small.toByteData();
    return data != null && hasHoles(data.buffer.asUint8List());
  } finally {
    small.dispose();
  }
}

/// [draw] 로 그린 픽셀을 돌려준다. 원본([source])은 꽉 찬 사진인데 결과에 빈 칸이 있으면 다시 그리고,
/// 끝까지 안 되면 [EngineErrorCode.gpuLost] — 깨진 사진을 저장하고 '저장했어요'라고 하지 않는다.
Future<Uint8List> solidPixels(Future<Uint8List> Function() draw, {required String source}) async {
  for (var i = 1; ; i++) {
    final rgba = await draw();
    if (!hasHoles(rgba)) return rgba;
    if (await isSeeThrough(source)) return rgba;
    if (i == solidTries) throw const EngineException(EngineErrorCode.gpuLost, 'holes');
    await _onScreen();
    await Future<void>.delayed(Duration(milliseconds: 150 * i));
  }
}

/// 앱이 뒤로 가 있으면 돌아올 때까지 기다린다 (그동안은 그려도 비어 나온다).
Future<void> _onScreen() {
  bool away(AppLifecycleState? s) => s == AppLifecycleState.paused || s == AppLifecycleState.hidden;
  if (!away(WidgetsBinding.instance.lifecycleState)) return Future.value();
  final back = Completer<void>();
  late final AppLifecycleListener listener;
  listener = AppLifecycleListener(
    onStateChange: (s) {
      if (away(s) || back.isCompleted) return;
      listener.dispose();
      back.complete();
    },
  );
  return back.future;
}
