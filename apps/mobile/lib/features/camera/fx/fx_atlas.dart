import 'dart:math' as math;
import 'dart:ui';

import 'package:beautychange/features/camera/fx/fx_values.dart';

/// 알갱이 모양. 이름이 효과 값의 `shape` 와 같다 (순서 = 그림 칸 자리).
enum GrainShape { dot, flake, hex, halo, cross, heart, star, chip, moon, petal, foil, bokeh }

/// 흰 알갱이 모양을 한 줄로 그려 둔 그림. 색은 그릴 때 입힌다. 앱에서 한 번만 만든다.
class GrainAtlas {
  new _(this.image);

  final Image image;

  static const double cell = 96;
  static final GrainAtlas instance = GrainAtlas._(_make());

  static Image _make() {
    final recorder = PictureRecorder();
    final c = Canvas(recorder);
    const r = cell * 0.46;
    final white = Paint()..color = const Color(0xFFFFFFFF);
    Path poly(List<double> v) =>
        Path()
          ..addPolygon([for (var i = 0; i < v.length; i += 2) Offset(v[i], v[i + 1]) * r], true);
    Paint fade(List<double> alpha, List<double> at, [double radius = r]) => Paint()
      ..shader = Gradient.radial(Offset.zero, radius, [
        for (final a in alpha) Color.fromRGBO(255, 255, 255, a),
      ], at);
    void unit(Path p) {
      c
        ..scale(r)
        ..drawPath(p, white);
    }

    for (final shape in GrainShape.values) {
      c
        ..save()
        ..translate((shape.index + 0.5) * cell, cell / 2);
      switch (shape) {
        case GrainShape.dot:
          c.drawCircle(Offset.zero, r, fade([1, 1, 0], [0, 0.72, 1]));
        case GrainShape.flake:
          c.drawPath(
            poly([-0.9, -0.2, -0.3, -0.8, 0.6, -0.7, 0.95, 0.1, 0.3, 0.85, -0.6, 0.6]),
            white,
          );
        case GrainShape.hex:
          c.drawPath(
            poly([-0.95, 0, -0.48, -0.83, 0.48, -0.83, 0.95, 0, 0.48, 0.83, -0.48, 0.83]),
            white,
          );
        case GrainShape.halo:
          c.drawCircle(Offset.zero, r, fade([0.9, 0.34, 0.1, 0], [0, 0.16, 0.45, 1]));
        case GrainShape.cross:
          for (final (a, b) in const [(1.0, 0.032), (0.032, 1.0)]) {
            c
              ..save()
              ..scale(a, b)
              ..drawCircle(Offset.zero, cell * 0.48, fade([1, 0.55, 0], [0, 0.35, 1], cell * 0.48))
              ..restore();
          }
          c.drawCircle(Offset.zero, cell * 0.07, fade([0.9, 0], [0, 1], cell * 0.07));
        case GrainShape.heart:
          unit(pathOf('M0 .85 C-1.45 -.1 -.85 -1.15 0 -.42 C.85 -1.15 1.45 -.1 0 .85 Z'));
        case GrainShape.star:
          c.drawPath(
            Path()..addPolygon([
              for (var i = 0; i < 10; i++)
                Offset.fromDirection(-math.pi / 2 + i * math.pi / 5, r * (i.isEven ? 1 : 0.46)),
            ], true),
            white,
          );
        case GrainShape.chip:
          c.drawPath(poly([-0.95, -0.3, 0.9, -0.45, 0.7, 0.3, -0.7, 0.45]), white);
        case GrainShape.moon:
          c.drawPath(
            Path.combine(
              PathOperation.difference,
              Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: cell * 0.44)),
              Path()..addOval(
                Rect.fromCircle(
                  center: const Offset(cell * 0.2, -cell * 0.06),
                  radius: cell * 0.38,
                ),
              ),
            ),
            white,
          );
        case GrainShape.petal:
          unit(
            pathOf('M0 .95 C-1.1 .2 -.8 -.9 -.18 -.92 L0 -.72 L.18 -.92 C.8 -.9 1.1 .2 0 .95 Z'),
          );
        case GrainShape.foil:
          c.drawPath(
            poly([
              -0.95,
              -0.1,
              -0.6,
              -0.5,
              -0.42,
              -0.36,
              -0.1,
              -0.86,
              0.22,
              -0.6,
              0.5,
              -0.72,
              0.62,
              -0.2, //
              0.96, 0.04, 0.55, 0.28, 0.6, 0.66, 0.12, 0.5, -0.2, 0.9, -0.4, 0.44, -0.78, 0.5,
            ]),
            white,
          );
        case GrainShape.bokeh:
          c.drawCircle(Offset.zero, r, fade([0.62, 0.7, 0.95, 0], [0, 0.72, 0.86, 1]));
      }
      c.restore();
    }
    final picture = recorder.endRecording();
    try {
      return picture.toImageSync((cell * GrainShape.values.length).round(), cell.round());
    } finally {
      picture.dispose();
    }
  }
}
