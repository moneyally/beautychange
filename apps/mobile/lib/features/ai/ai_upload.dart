import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:edit_core/edit_core.dart';

/// 올리기 전에 사진을 긴 변 [maxEdge] 이하 PNG 로 다시 만든다.
///
/// - 다시 그리므로 위치(GPS)·기기 같은 메타데이터가 모두 빠진다 (개인정보 처리방침 제1조).
/// - HEIC 처럼 서버가 받지 않는 형식도 PNG 가 된다.
/// - [aiMaxInputBytes] 를 넘으면 더 줄인다.
Future<Uint8List> prepareForUpload(Uint8List bytes, {int maxEdge = 2048}) async {
  var edge = maxEdge;
  while (true) {
    final png = await _redraw(bytes, edge);
    if (png.length <= aiMaxInputBytes || edge <= 512) return png;
    edge = (edge * 0.75).round();
  }
}

Future<Uint8List> _redraw(Uint8List bytes, int maxEdge) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  final descriptor = await ui.ImageDescriptor.encoded(buffer);
  final w = descriptor.width;
  final h = descriptor.height;
  final scale = w > h ? maxEdge / w : maxEdge / h;
  final codec = await descriptor.instantiateCodec(
    targetWidth: scale < 1 ? (w * scale).round() : w,
    targetHeight: scale < 1 ? (h * scale).round() : h,
  );
  try {
    final frame = await codec.getNextFrame();
    final data = await frame.image.toByteData(format: ui.ImageByteFormat.png);
    frame.image.dispose();
    if (data == null) throw StateError('PNG 로 바꾸지 못했어요');
    return data.buffer.asUint8List();
  } finally {
    codec.dispose();
    descriptor.dispose();
    buffer.dispose();
  }
}
