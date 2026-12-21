import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// 손가락으로 한 번 칠한 선. 점은 사진 기준 0~1 좌표, 굵기는 사진 짧은 변에 대한 비율이라
/// 화면 크기와 보낼 사진 크기가 달라도 같은 곳을 가리킨다.
@immutable
class EraseStroke {
  const new(this.points, this.width);

  final List<Offset> points;
  final double width;
}

/// PNG 머리(IHDR)의 가로·세로. PNG 가 아니면 null.
(int, int)? pngSize(Uint8List b) {
  const sig = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
  if (b.length < 24) return null;
  for (var i = 0; i < sig.length; i++) {
    if (b[i] != sig[i]) return null;
  }
  if (String.fromCharCodes(b.sublist(12, 16)) != 'IHDR') return null;
  final d = ByteData.sublistView(b);
  return (d.getUint32(16), d.getUint32(20));
}

/// 칠한 선 → 서버로 보낼 마스크 PNG (서버 templates::mask_ok 와 같은 규칙).
///
/// 사진과 같은 가로·세로, 칠한 곳은 완전 투명(알파 0 = 고칠 곳), 나머지는 불투명 검정.
/// 출처: openai-python images.edit 의 mask 설명 ("fully transparent areas … indicate where image
/// should be edited", PNG, 4MB 미만, 같은 크기). 선 가장자리도 반투명이 섞이지 않게 계단(안티에일리어스 끔)으로 그린다.
Future<Uint8List> renderEraseMask(List<EraseStroke> strokes, int width, int height) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final size = Size(width.toDouble(), height.toDouble());
  canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF000000));
  paintEraseStrokes(
    canvas,
    strokes,
    size,
    Paint()
      ..blendMode = BlendMode.clear
      ..isAntiAlias = false,
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  picture.dispose();
  try {
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    if (data == null) throw StateError('마스크를 PNG 로 만들지 못했어요');
    return data.buffer.asUint8List();
  } finally {
    image.dispose();
  }
}

/// 선을 [size] 크기 그림 위에 그린다 (화면 미리보기와 마스크가 같은 계산을 쓴다).
/// [paint] 의 색·섞기는 부르는 쪽이 정하고, 굵기·끝 모양은 여기서 정한다.
void paintEraseStrokes(Canvas canvas, List<EraseStroke> strokes, Size size, Paint paint) {
  final short = math.min(size.width, size.height);
  for (final s in strokes) {
    if (s.points.isEmpty) continue;
    final w = s.width * short;
    if (s.points.length == 1) {
      final p = s.points.first;
      canvas.drawCircle(
        Offset(p.dx * size.width, p.dy * size.height),
        w / 2,
        Paint()
          ..color = paint.color
          ..blendMode = paint.blendMode
          ..isAntiAlias = paint.isAntiAlias
          ..style = PaintingStyle.fill,
      );
      continue;
    }
    final path = Path()..moveTo(s.points.first.dx * size.width, s.points.first.dy * size.height);
    for (final p in s.points.skip(1)) {
      path.lineTo(p.dx * size.width, p.dy * size.height);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = paint.color
        ..blendMode = paint.blendMode
        ..isAntiAlias = paint.isAntiAlias
        ..style = PaintingStyle.stroke
        ..strokeWidth = w
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }
}
