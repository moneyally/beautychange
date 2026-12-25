import 'dart:async';
import 'dart:ui' as ui;

import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:flutter/widgets.dart';

/// 편집기에서 같은 사진을 여러 곳(미리보기·얼굴 동그라미·필터 그림·룩 그림)이 쓴다. 한 번만 풀어 나눠 쓴다.
///
/// 사진 한 장을 풀 때마다 그래픽 칩에 올리고 다 끝날 때까지 기다린다 (엔진 image_decoder_impeller.cc 의
/// WaitUntilCompleted). 저마다 따로 풀면 그 기다림이 겹쳐, 느린 그래픽에서는 몇 초씩 빈 화면이었다
/// (2026-12-25 아이폰 흉내 폰, 두 명 사진).
class OpenPhotos {
  final _open = <String, _Open>{};

  /// 미리보기 크기([LivePhoto.previewLongEdge])로 푼 사진. 받은 그림은 받은 쪽이 놓는다(dispose).
  Future<ui.Image> take(String path) async {
    final o = _hold(path);
    try {
      return (await o.image).clone();
    } finally {
      _letGo(path, o);
    }
  }

  /// 사진을 보여 주는 동안 풀어 둔 것을 놓지 않게 잡는다. 돌려준 것을 부르면 놓는다.
  VoidCallback keep(String path) {
    final o = _hold(path);
    var kept = true;
    return () {
      if (!kept) return;
      kept = false;
      _letGo(path, o);
    };
  }

  _Open _hold(String path) {
    final o = _open.putIfAbsent(path, () {
      final made = _Open(decodePhoto(path, maxLongEdge: LivePhoto.previewLongEdge));
      // 못 푼 것은 기억하지 않는다 — 다시 시도하면 처음부터 푼다.
      made.image.ignore();
      unawaited(
        made.image.then<void>(
          (_) {},
          onError: (Object _) {
            if (identical(_open[path], made)) _open.remove(path);
          },
        ),
      );
      return made;
    });
    o.users++;
    return o;
  }

  void _letGo(String path, _Open o) {
    if (--o.users > 0) return;
    if (identical(_open[path], o)) _open.remove(path);
    unawaited(o.image.then<void>((i) => i.dispose(), onError: (Object _) {}));
  }
}

class _Open {
  new(this.image);

  final Future<ui.Image> image;
  int users = 0;
}

/// 앱에서 하나.
final openPhotos = OpenPhotos();

/// 앱이 뒤로 가 있으면 돌아올 때까지 기다린다 (그동안은 그래픽을 못 써 그림이 비거나 사진 풀기가 실패한다).
Future<void> untilOnScreen() {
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

/// [step] 을 [tries] 번까지 해 본다. 그래픽이 잠깐 거절한 것(앱이 뒤로 감·밀림)은 조금 뒤엔 된다.
Future<T> withRetries<T>(Future<T> Function() step, {int tries = 3}) async {
  for (var i = 1; ; i++) {
    try {
      return await step();
    } on Object {
      if (i >= tries) rethrow;
      await untilOnScreen();
      await Future<void>.delayed(Duration(milliseconds: 250 * i));
    }
  }
}
