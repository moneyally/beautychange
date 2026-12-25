import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:beautychange/features/editor/live/live_decor.dart';
import 'package:beautychange/features/editor/live/push_field.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/foundation.dart' show immutable, listEquals;
import 'package:material_ui/material_ui.dart';

/// 그리기 (overlay.draw, ADR 0046): 손가락으로 사진 위에 긋는다. 저장하는 건 그림이 아니라 획이라
/// 한 획씩 되돌리고, 나중에 다시 열어 이어 그릴 수 있다. 자리는 원본 사진 0~1 (모자이크·손으로 밀기와 같다).

const drawTool = 'overlay.draw';

enum DrawPen {
  pen,
  marker,
  crayon,
  neon,
  erase;

  static DrawPen of(Object? v) =>
      DrawPen.values.firstWhere((m) => m.name == v, orElse: () => DrawPen.pen);
}

/// 한 획. 굵기는 긴 변 대비 반지름.
@immutable
class DrawStroke {
  const new({required this.pen, required this.color, required this.r, required this.points});

  /// 손가락이 그은 획([stroke])을 지금 고른 펜·색으로.
  factory from(PushStroke stroke, {required DrawPen pen, required Color color}) => DrawStroke(
    pen: pen,
    color: color,
    r: pen == DrawPen.erase ? stroke.r * eraserWider : stroke.r,
    points: stroke.points,
  );

  /// 지우개는 펜보다 이만큼 굵다 (가는 펜 굵기 그대로면 지우기 답답하다).
  static const double eraserWider = 2.5;

  final DrawPen pen;
  final Color color;
  final double r;
  final List<Offset> points;

  Map<String, Object?> toJson() {
    double cut(double v) => (v * 100000).round() / 100000;
    return {
      'm': pen.name,
      'r': cut(r),
      'h': '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}',
      'p': [
        for (final p in points) ...[cut(p.dx), cut(p.dy)],
      ],
    };
  }

  static DrawStroke? parse(Object? v) {
    if (v is! Map) return null;
    final (r, p) = (v['r'], v['p']);
    if (r is! num || p is! List || !r.isFinite || r <= 0) return null;
    final points = <Offset>[];
    for (var i = 0; i + 1 < p.length && points.length < maxPushPoints; i += 2) {
      final (x, y) = (p[i], p[i + 1]);
      if (x is! num || y is! num || !x.isFinite || !y.isFinite) return null;
      points.add(Offset(x.toDouble(), y.toDouble()));
    }
    if (points.isEmpty) return null;
    return DrawStroke(
      pen: DrawPen.of(v['m']),
      color: hexColor(v['h']),
      r: r.toDouble().clamp(0.0005, 0.2),
      points: points,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is DrawStroke &&
      other.pen == pen &&
      other.color == color &&
      other.r == r &&
      listEquals(other.points, points);

  @override
  int get hashCode => Object.hash(pen, color, r, points.length, points.first);
}

/// 계획에 든 획 전부.
List<DrawStroke> drawOf(RenderPlan plan) => [
  for (final s in plan.steps)
    if (s.tool.id == drawTool)
      for (final v in (s.params['strokes'] as List? ?? const []).take(maxPushStrokes))
        ?DrawStroke.parse(v),
];

/// 점들을 지나는 매끈한 길 (이웃 점 가운데를 잇는 2차 곡선 — 손 떨림이 각지지 않는다).
Path _smooth(List<Offset> pts) {
  final path = Path()..moveTo(pts.first.dx, pts.first.dy);
  for (var i = 1; i < pts.length - 1; i++) {
    final mid = (pts[i] + pts[i + 1]) / 2;
    path.quadraticBezierTo(pts[i].dx, pts[i].dy, mid.dx, mid.dy);
  }
  return path..lineTo(pts.last.dx, pts.last.dy);
}

/// 획을 [out] 칸에 그린다 (미리보기·저장 공통). [toOut] 은 원본 0~1 → 칸 자리, [unit] 은 원본 긴 변의 칸 길이.
void paintDraw(
  Canvas canvas,
  Size out,
  List<DrawStroke> strokes, {
  required Offset Function(double x, double y) toOut,
  required double unit,
}) {
  if (strokes.isEmpty) return;
  final area = Offset.zero & out;
  // 지우개는 그린 것만 지운다 (사진은 그대로).
  final layered = strokes.any((s) => s.pen == DrawPen.erase);
  canvas
    ..save()
    ..clipRect(area);
  if (layered) canvas.saveLayer(area, Paint());
  for (final s in strokes) {
    final pts = [for (final p in s.points) toOut(p.dx, p.dy)];
    final width = s.r * 2 * unit;
    final dot = pts.every((p) => (p - pts.first).distance < 0.5);
    final path = dot ? null : _smooth(pts);
    void line(Paint paint, double w) {
      if (path == null) {
        canvas.drawCircle(pts.first, w / 2, paint..style = PaintingStyle.fill);
        return;
      }
      canvas.drawPath(
        path,
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = w
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }

    switch (s.pen) {
      case DrawPen.pen:
        line(Paint()..color = s.color, width);
      case DrawPen.marker:
        // 형광펜: 넓고 반투명. 한 번에 긋는 길이라 스스로 겹쳐도 얼룩지지 않는다.
        line(Paint()..color = s.color.withValues(alpha: 0.45), width * 3);
      case DrawPen.neon:
        // 네온: 색 번짐 두 겹 위에 거의 흰 심.
        for (final (k, blur, a) in [(3.4, 2.2, 0.55), (1.9, 0.8, 0.9)]) {
          line(
            Paint()
              ..color = s.color.withValues(alpha: a)
              ..maskFilter = ui.MaskFilter.blur(
                ui.BlurStyle.normal,
                math.max(0.5, width * blur / 2),
              ),
            width * k * 0.7,
          );
        }
        line(Paint()..color = Color.lerp(s.color, const Color(0xFFFFFFFF), 0.86)!, width);
      case DrawPen.crayon:
        _crayon(
          canvas,
          path ?? (Path()..addOval(Rect.fromCircle(center: pts.first, radius: 1))),
          s,
          width,
        );
      case DrawPen.erase:
        line(Paint()..blendMode = BlendMode.clear, width);
    }
  }
  if (layered) canvas.restore();
  canvas.restore();
}

/// 크레용: 굵기 안에 가는 결을 여러 가닥 긋고 군데군데 비운다. 획마다 같은 결이 나오게 자리로 씨앗을 정한다
/// (미리보기와 저장이 같은 그림).
void _crayon(Canvas canvas, Path path, DrawStroke s, double width) {
  final rnd = math.Random(Object.hash((s.points.first.dx * 9999).round(), s.points.length));
  final wide = width * 1.8;
  const threads = 13;
  final metrics = path.computeMetrics().toList();
  canvas.drawPath(
    path,
    Paint()
      ..color = s.color.withValues(alpha: 0.3)
      ..style = PaintingStyle.stroke
      ..strokeWidth = wide * 0.86
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round,
  );
  for (var i = 0; i < threads; i++) {
    final off = (i / (threads - 1) - 0.5) * wide * (0.9 + rnd.nextDouble() * 0.2);
    final paint = Paint()
      ..color = s.color.withValues(alpha: 0.55 + rnd.nextDouble() * 0.4)
      ..style = PaintingStyle.stroke
      ..strokeWidth = wide / threads * (0.8 + rnd.nextDouble() * 0.9)
      ..strokeCap = StrokeCap.round;
    for (final m in metrics) {
      var at = rnd.nextDouble() * width * 0.6;
      while (at < m.length) {
        // 가장자리 가닥일수록 더 자주 끊긴다.
        final edge = off.abs() / (wide / 2);
        final run = width * (0.7 + rnd.nextDouble() * (3.2 - 2.2 * edge));
        final to = math.min(at + run, m.length);
        final step = math.max(width * 0.35, 1.5);
        final thread = Path();
        var first = true;
        for (var d = at; ; d = math.min(d + step, to)) {
          final t = m.getTangentForOffset(d);
          if (t == null) break;
          final n = Offset(-t.vector.dy, t.vector.dx);
          final p = t.position + n * (off + (rnd.nextDouble() - 0.5) * width * 0.09);
          first ? thread.moveTo(p.dx, p.dy) : thread.lineTo(p.dx, p.dy);
          first = false;
          if (d >= to) break;
        }
        canvas.drawPath(thread, paint);
        at = to + width * (0.12 + rnd.nextDouble() * (0.25 + 0.7 * edge));
      }
    }
  }
}
