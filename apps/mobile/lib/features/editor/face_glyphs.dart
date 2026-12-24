import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// 얼굴 부위 도구 그림 (24×24 칸, 선 하나 굵기). 기본 아이콘 글꼴에는 코·입술·눈썹이 없어서 직접 그린다.
/// 도구마다 '부위 + 어디로 움직이나' 를 보여 준다 — 이름을 안 읽어도 알게.
const Map<String, void Function(FaceGlyphPen)> faceGlyphs = {
  'face.shape.slim': _slim,
  'face.shape.small': _small,
  'face.chin.length': _chin,
  'face.jaw.vline': _vline,
  'face.width': _width,
  'face.midface.length': _midface,
  'face.cheekbone': _cheekbone,
  'face.forehead.height': _forehead,
  'face.eyes.size': _eyeSize,
  'face.eyes.height': _eyeHeight,
  'face.eyes.distance': _eyeDistance,
  'face.eyes.tilt': _eyeTilt,
  'face.eyes.aegyo': _aegyo,
  'face.nose.size': _noseSize,
  'face.nose.wing': _noseWing,
  'face.nose.bridge': _noseBridge,
  'face.nose.tip': _noseTip,
  'face.philtrum': _philtrum,
  'face.mouth.size': _mouthSize,
  'face.lips.thickness': _lips,
  'face.mouth.smile': _smile,
  'face.brows.height': _browHeight,
  'face.brows.tilt': _browTilt,
  'face.brows.thickness': _browThickness,
  'body.liquify': _hand,
};

/// [faceGlyphs] 하나를 그리는 위젯.
class FaceGlyph extends StatelessWidget {
  const new(this.toolId, {super.key, required this.size, required this.color});

  final String toolId;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _GlyphPainter(toolId, color));
}

class _GlyphPainter extends CustomPainter {
  new(this.toolId, this.color);

  final String toolId;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(size.width / 24, size.height / 24);
    faceGlyphs[toolId]?.call(FaceGlyphPen(canvas, color));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GlyphPainter old) => old.toolId != toolId || old.color != color;
}

/// 24×24 칸 위의 펜: 얼굴·눈·코·입·눈썹 모양과 화살표.
class FaceGlyphPen {
  new(this.canvas, Color color)
    : line = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
      fill = Paint()..color = color,
      faint = Paint()
        ..color = color.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;

  final Canvas canvas;
  final Paint line;
  final Paint fill;

  /// 움직이는 자리가 아닌 나머지 (옅게 — 화살표가 먼저 보인다).
  final Paint faint;

  void path(List<double> move, List<List<double>> curves, {Paint? paint, bool close = false}) {
    final p = Path()..moveTo(move[0], move[1]);
    for (final c in curves) {
      c.length == 2 ? p.lineTo(c[0], c[1]) : p.cubicTo(c[0], c[1], c[2], c[3], c[4], c[5]);
    }
    if (close) p.close();
    canvas.drawPath(p, paint ?? line);
  }

  void seg(double x0, double y0, double x1, double y1, {Paint? paint}) =>
      canvas.drawLine(Offset(x0, y0), Offset(x1, y1), paint ?? line);

  /// (x0,y0) → (x1,y1) 화살표.
  void arrow(double x0, double y0, double x1, double y1) {
    seg(x0, y0, x1, y1);
    final a = math.atan2(y1 - y0, x1 - x0);
    for (final s in [2.5, -2.5]) {
      seg(x1, y1, x1 + 2.4 * math.cos(a + s), y1 + 2.4 * math.sin(a + s));
    }
  }

  /// 양쪽 화살표.
  void both(double x0, double y0, double x1, double y1) {
    final mx = (x0 + x1) / 2;
    final my = (y0 + y1) / 2;
    arrow(mx, my, x0, y0);
    arrow(mx, my, x1, y1);
  }

  void turned(double degrees, void Function() draw) {
    canvas
      ..save()
      ..translate(12, 12)
      ..rotate(degrees * math.pi / 180)
      ..translate(-12, -12);
    draw();
    canvas.restore();
  }

  void face({double rx = 6, double ry = 8.5, double cy = 12, Paint? paint}) => canvas.drawOval(
    Rect.fromCenter(center: Offset(12, cy), width: rx * 2, height: ry * 2),
    paint ?? line,
  );

  void eye({double cx = 12, double cy = 12, double w = 8, double h = 4.6, Paint? paint}) {
    path(
      [cx - w, cy],
      [
        [cx - w * 0.5, cy - h * 1.3, cx + w * 0.5, cy - h * 1.3, cx + w, cy],
        [cx + w * 0.5, cy + h * 1.3, cx - w * 0.5, cy + h * 1.3, cx - w, cy],
      ],
      paint: paint,
      close: true,
    );
    canvas.drawCircle(Offset(cx, cy), h * 0.45, fill);
  }

  void nose({double dy = 0, Paint? paint}) => path(
    [11, 3.5 + dy],
    [
      [11, 8 + dy, 7.5, 11.5 + dy, 7.5, 14.5 + dy],
      [7.5, 17 + dy, 10, 16.8 + dy, 12, 18 + dy],
      [14, 16.8 + dy, 16.5, 17 + dy, 16.5, 14.5 + dy],
    ],
    paint: paint,
  );

  void lips({double cy = 12, double w = 8, double up = 3.4, double low = 4.4, Paint? paint}) {
    path(
      [12 - w, cy],
      [
        [12 - w * 0.55, cy - up, 12 - w * 0.25, cy - up * 1.25, 12, cy - up * 0.75],
        [12 + w * 0.25, cy - up * 1.25, 12 + w * 0.55, cy - up, 12 + w, cy],
        [12 + w * 0.5, cy + low * 1.25, 12 - w * 0.5, cy + low * 1.25, 12 - w, cy],
      ],
      paint: paint,
      close: true,
    );
    path(
      [12 - w * 0.6, cy],
      [
        [12 - w * 0.2, cy + 0.8, 12 + w * 0.2, cy + 0.8, 12 + w * 0.6, cy],
      ],
      paint: paint,
    );
  }

  void brow({double dy = 0, double thick = 1.5}) {
    final w = line.strokeWidth;
    line.strokeWidth = thick;
    path(
      [4, 10 + dy],
      [
        [8, 6 + dy, 15, 5.5 + dy, 20, 9 + dy],
      ],
    );
    line.strokeWidth = w;
  }
}

void _slim(FaceGlyphPen p) => p
  ..face(rx: 5)
  ..arrow(1.5, 14, 5, 14)
  ..arrow(22.5, 14, 19, 14);

void _small(FaceGlyphPen p) => p
  ..face(rx: 7.5, ry: 10, paint: p.faint)
  ..face(rx: 4.5, ry: 6);

void _chin(FaceGlyphPen p) => p
  ..face(ry: 7, cy: 9)
  ..both(12, 17.5, 12, 23);

void _vline(FaceGlyphPen p) => p
  ..path(
    [5.5, 9],
    [
      [5.5, 1.5, 18.5, 1.5, 18.5, 9],
    ],
    paint: p.faint,
  )
  ..path(
    [5.5, 9],
    [
      [5.5, 14, 10, 20.5, 12, 20.5],
      [14, 20.5, 18.5, 14, 18.5, 9],
    ],
  );

void _width(FaceGlyphPen p) => p
  ..face(rx: 4.5)
  ..arrow(19, 12, 22.5, 12)
  ..arrow(5, 12, 1.5, 12);

void _midface(FaceGlyphPen p) => p
  ..face(rx: 8, ry: 10, paint: p.faint)
  ..seg(7, 7.5, 10, 7.5)
  ..seg(14, 7.5, 17, 7.5)
  ..seg(9.5, 16.5, 14.5, 16.5)
  ..both(12, 8.5, 12, 15);

void _cheekbone(FaceGlyphPen p) => p
  ..path(
    [7, 3],
    [
      [5, 6, 4.5, 9, 6.5, 11.5],
      [6.5, 16, 9, 20.5, 12, 20.5],
      [15, 20.5, 17.5, 16, 17.5, 11.5],
      [19.5, 9, 19, 6, 17, 3],
    ],
    paint: p.faint,
  )
  ..arrow(1, 9.5, 4.5, 9.5)
  ..arrow(23, 9.5, 19.5, 9.5);

void _forehead(FaceGlyphPen p) => p
  ..face(rx: 7, ry: 9, cy: 13.5, paint: p.faint)
  ..path(
    [6.2, 9],
    [
      [9, 6.5, 15, 6.5, 17.8, 9],
    ],
  )
  ..both(12, 1, 12, 6.5);

void _eyeSize(FaceGlyphPen p) => p
  ..eye(w: 6, h: 3.6)
  ..arrow(5.5, 6, 2.5, 3)
  ..arrow(18.5, 6, 21.5, 3)
  ..arrow(5.5, 18, 2.5, 21)
  ..arrow(18.5, 18, 21.5, 21);

void _eyeHeight(FaceGlyphPen p) => p
  ..eye(h: 4)
  ..arrow(12, 6, 12, 2)
  ..arrow(12, 18, 12, 22);

void _eyeDistance(FaceGlyphPen p) => p
  ..eye(cx: 5.5, cy: 9, w: 4, h: 2.6)
  ..eye(cx: 18.5, cy: 9, w: 4, h: 2.6)
  ..both(6, 17, 18, 17);

void _eyeTilt(FaceGlyphPen p) {
  p
    ..turned(-16, () => p.eye(w: 7.5, h: 4))
    ..arrow(21, 13, 21, 5.5);
}

void _aegyo(FaceGlyphPen p) => p
  ..eye(cy: 9, h: 4, paint: p.faint)
  ..path(
    [5, 14],
    [
      [8.5, 18.5, 15.5, 18.5, 19, 14],
    ],
  )
  ..path(
    [8, 19],
    [
      [10.5, 20.8, 13.5, 20.8, 16, 19],
    ],
  );

void _noseSize(FaceGlyphPen p) => p
  ..nose(dy: 1)
  ..arrow(4.5, 6.5, 1.5, 3.5)
  ..arrow(19.5, 6.5, 22.5, 3.5);

void _noseWing(FaceGlyphPen p) => p
  ..nose(dy: 1)
  ..arrow(1.5, 15.5, 5, 15.5)
  ..arrow(22.5, 15.5, 19, 15.5);

void _noseBridge(FaceGlyphPen p) => p
  ..nose(dy: 1, paint: p.faint)
  ..seg(9.7, 4, 9.7, 12)
  ..seg(14.3, 4, 14.3, 12)
  ..arrow(2.5, 8, 6.5, 8)
  ..arrow(21.5, 8, 17.5, 8);

void _noseTip(FaceGlyphPen p) => p
  ..nose(dy: -1.5)
  ..both(12, 18.5, 12, 23.5);

void _philtrum(FaceGlyphPen p) => p
  ..path(
    [8, 3],
    [
      [8, 6, 10, 5.8, 12, 7],
      [14, 5.8, 16, 6, 16, 3],
    ],
  )
  ..both(12, 9, 12, 14.5)
  ..lips(cy: 19, w: 6.5, up: 2.4, low: 3, paint: p.faint);

void _mouthSize(FaceGlyphPen p) => p
  ..lips(cy: 9.5, w: 6.5)
  ..both(3, 19, 21, 19);

void _lips(FaceGlyphPen p) => p
  ..lips(up: 3, low: 3.8)
  ..arrow(12, 6, 12, 2)
  ..arrow(12, 18, 12, 22);

void _smile(FaceGlyphPen p) => p
  ..path(
    [4.5, 11],
    [
      [7.5, 18, 16.5, 18, 19.5, 11],
    ],
  )
  ..arrow(4.5, 9.5, 3, 4.5)
  ..arrow(19.5, 9.5, 21, 4.5);

void _browHeight(FaceGlyphPen p) => p
  ..brow(dy: -1, thick: 2.4)
  ..both(12, 11.5, 12, 21);

void _browTilt(FaceGlyphPen p) {
  p
    ..turned(-14, () => p.brow(dy: 5, thick: 2.4))
    ..arrow(21.5, 21, 21.5, 14.5);
}

void _browThickness(FaceGlyphPen p) => p
  ..brow(dy: -2)
  ..brow(dy: 8, thick: 4.2);

void _hand(FaceGlyphPen p) => p
  // 손가락 끝이 밀고 가는 자국.
  ..path(
    [3, 8],
    [
      [8, 8, 9, 4, 13, 4],
      [18, 4, 18, 12, 13, 12],
      [9, 12, 8, 8.5, 3, 8.5],
    ],
    paint: p.faint,
  )
  ..canvas.drawCircle(const Offset(13, 8), 2.2, p.fill)
  ..arrow(5, 18, 20, 18);
