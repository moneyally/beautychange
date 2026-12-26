import 'dart:math' as math;
import 'dart:ui';

import 'package:beautychange/features/camera/fx/fx_values.dart';
import 'package:beautychange/features/camera/fx/mesh_data.dart';
import 'package:beautychange/features/camera/fx/mesh_face.dart';

/// 얼굴에 붙이는 보석·진주 (ADR 0062). 점들을 잇는 선 위에 고르게 놓는다. 깎은 면마다 밝기가 다르다.
class Gems {
  new(Json j)
    : _ids = idsOf(j['line']),
      _n = numOf(j['n'], 1).toInt().clamp(1, 60),
      _size = numsOf(j['size'], const [0.08]),
      _off = switch (numsOf(j['off'], const [0, 0])) {
        [final x, final y, ...] => Offset(x, y),
        _ => Offset.zero,
      },
      _rot = numOf(j['rot'], 0),
      _kinds = [
        for (final k in j['kind'] is List<Object?> ? j['kind']! as List<Object?> : [j['kind']])
          GemKind.values.asNameMap()[k] ?? GemKind.gem,
      ],
      _colors = switch (colorsOf(j['cols'])) {
        [] => const [Color(0xFFFFFFFF)],
        final l => l,
      },
      _sides = switch (j['side']) {
        'L' || 'C' => const [1],
        'R' => const [-1],
        _ => const [1, -1],
      };

  final List<int> _ids;
  final int _n;
  final List<double> _size;
  final Offset _off;
  final double _rot;
  final List<GemKind> _kinds;
  final List<Color> _colors;
  final List<int> _sides;

  void paint(Canvas canvas, MeshFace f, double t) {
    if (_ids.isEmpty) return;
    for (final side in _sides) {
      final ids = [
        for (final i in _ids)
          if (side == 1) i else meshMate[i],
      ];
      final line = _smooth(f, ids, side);
      final far = [0.0];
      for (var i = 1; i < line.length; i++) {
        far.add(far.last + (line[i].$1 - line[i - 1].$1).distance);
      }
      for (var k = 0; k < _n; k++) {
        final w = _n == 1 ? 0.0 : k / (_n - 1);
        var i = far.indexWhere((d) => d >= far.last * w - 1e-6);
        if (i < 0) i = far.length - 1;
        final (at, n) = line[i];
        final show = smoothstep(0.1, 0.4, n.$3);
        if (show <= 0) continue;
        final q = w * (_size.length - 1);
        final j = q.floor().clamp(0, _size.length - 1);
        final j1 = math.min(j + 1, _size.length - 1);
        final r = (_size[j] + (_size[j1] - _size[j]) * (q - j)) * f.e / 2;
        // 빛이 도는 만큼 다른 그림: 고개를 돌리거나 시간이 지나면 다른 면이 번쩍인다.
        final turn = ((n.$1 * 1.6 + n.$2 * 0.6 + t + k * 0.37) * _Gem.looks).floor() % _Gem.looks;
        final image = _Gem.of(_kinds[k % _kinds.length], _colors[k % _colors.length], turn);
        final lean = math.atan2(n.$2, n.$1);
        canvas
          ..save()
          ..translate(at.dx, at.dy)
          ..rotate(lean)
          ..scale(0.35 + 0.65 * n.$3, 1)
          ..rotate(f.roll + _rot * side - lean)
          ..drawImageRect(
            image,
            Offset.zero & const Size.square(_Gem.side),
            Rect.fromCircle(center: Offset.zero, radius: r * _Gem.room),
            Paint()
              ..filterQuality = FilterQuality.medium
              ..color = Color.fromRGBO(0, 0, 0, show)
              ..colorFilter = f.shade,
          )
          ..restore();
      }
    }
  }

  /// 점들을 매끈하게 잇는 선과 그 자리에서 살이 보는 쪽.
  List<(Offset, V3)> _smooth(MeshFace f, List<int> ids, int side) {
    final at = [for (final i in ids) f.off(f.at(i), _off.dx * side, _off.dy)];
    V3 normal(int i) => (f.nx[ids[i]], f.ny[ids[i]], f.nz[ids[i]]);
    if (at.length == 1) return [(at[0], normal(0))];
    final out = <(Offset, V3)>[];
    for (var i = 0; i < at.length - 1; i++) {
      final a = at[math.max(0, i - 1)];
      final b = at[i];
      final c = at[i + 1];
      final d = at[math.min(at.length - 1, i + 2)];
      final na = normal(i);
      final nb = normal(i + 1);
      for (var q = 0; q < 12; q++) {
        final u = q / 12;
        final p =
            (b * 2 +
                (c - a) * u +
                (a * 2 - b * 5 + c * 4 - d) * u * u +
                (b * 3 - a - c * 3 + d) * u * u * u) *
            0.5;
        out.add((
          p,
          unit3((
            na.$1 * (1 - u) + nb.$1 * u,
            na.$2 * (1 - u) + nb.$2 * u,
            na.$3 * (1 - u) + nb.$3 * u,
          )),
        ));
      }
    }
    return out..add((at.last, normal(ids.length - 1)));
  }
}

enum GemKind { gem, pearl, heart, drop, marquise }

/// 보석 그림 하나씩. 깎은 면을 장면마다 다 그리면 무거워서 빛 방향 [looks] 가지로 한 번만 그려 둔다.
abstract final class _Gem {
  static const double side = 128;
  static const looks = 6;

  /// 그림 반지름 / 보석 반지름 (그림자와 물방울 끝이 안 잘리게).
  static const double room = 1.7;
  static final _made = <(GemKind, int, int), Image>{};

  static Image of(GemKind kind, Color color, int look) {
    final key = (kind, color.toARGB32(), look);
    return _made[key] ??= () {
      if (_made.length > 120) _made.remove(_made.keys.first)?.dispose();
      final recorder = PictureRecorder();
      final c = Canvas(recorder)
        ..translate(side / 2, side / 2)
        ..scale(side / 2 / room);
      _draw(c, kind, color, look);
      final picture = recorder.endRecording();
      try {
        return picture.toImageSync(side.round(), side.round());
      } finally {
        picture.dispose();
      }
    }();
  }

  static Path _shape(GemKind kind, double r) => switch (kind) {
    GemKind.heart =>
      Path()
        ..moveTo(0, 0.95 * r)
        ..cubicTo(-1.6 * r, -0.1 * r, -0.9 * r, -1.25 * r, 0, -0.45 * r)
        ..cubicTo(0.9 * r, -1.25 * r, 1.6 * r, -0.1 * r, 0, 0.95 * r),
    GemKind.drop =>
      Path()
        ..moveTo(0, -1.45 * r)
        ..cubicTo(0.35 * r, -0.7 * r, 0.85 * r, -0.25 * r, 0.85 * r, 0.3 * r)
        ..cubicTo(0.85 * r, 1.25 * r, -0.85 * r, 1.25 * r, -0.85 * r, 0.3 * r)
        ..cubicTo(-0.85 * r, -0.25 * r, -0.35 * r, -0.7 * r, 0, -1.45 * r),
    GemKind.marquise =>
      Path()
        ..moveTo(0, -1.35 * r)
        ..quadraticBezierTo(0.95 * r, 0, 0, 1.35 * r)
        ..quadraticBezierTo(-0.95 * r, 0, 0, -1.35 * r),
    _ => Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: r)),
  };

  static void _draw(Canvas c, GemKind kind, Color k, int look) {
    const white = Color(0xFFFFFFFF);
    MaskFilter soft(double s) => MaskFilter.blur(BlurStyle.normal, s);
    // 살에 닿은 그림자.
    c.drawPath(
      _shape(kind, 1.04).shift(const Offset(0.06, 0.2)),
      Paint()
        ..color = const Color(0x66301410)
        ..maskFilter = soft(0.16),
    );
    if (kind == GemKind.pearl) {
      c
        ..drawCircle(
          Offset.zero,
          1,
          Paint()
            ..shader = Gradient.radial(
              const Offset(-0.28, -0.34),
              1.5,
              [
                white,
                Color.lerp(k, white, 0.55)!,
                k,
                Color.lerp(k, const Color(0xFF7A6468), 0.55)!,
              ],
              [0, 0.3, 0.62, 1],
            ),
        )
        ..drawCircle(
          const Offset(0.2, 0.42),
          0.5,
          Paint()
            ..color = const Color(0x55FFF3EC)
            ..maskFilter = soft(0.2),
        )
        ..drawOval(
          Rect.fromCenter(center: const Offset(-0.34, -0.42), width: 0.42, height: 0.3),
          Paint()
            ..color = const Color(0xF2FFFFFF)
            ..maskFilter = soft(0.06),
        );
      return;
    }
    Color lit(double v) => v < 1
        ? Color.lerp(Color.lerp(k, const Color(0xFF241A2C), 0.72), k, v.clamp(0, 1))!
        : Color.lerp(k, white, (v - 1).clamp(0, 1))!;
    double h(int i) => hash(i, look * 3 + kind.index, 5);
    Offset pt(double a, double r) => Offset(math.cos(a) * r, math.sin(a) * r);
    void tri(Offset a, Offset b, Offset d, double v) =>
        c.drawPath(Path()..addPolygon([a, b, d], true), Paint()..color = lit(v));
    const step = math.pi / 8;
    final sun = math.atan2(-0.8, -0.6) + (look / looks - 0.5) * 0.9;
    c
      ..save()
      ..clipPath(_shape(kind, 1))
      ..drawPaint(Paint()..color = lit(0.7));
    // 바깥 깎은 면.
    for (var i = 0; i < 8; i++) {
      final a = i * 2 * step;
      for (final (x, y, z, q) in [
        (pt(a - step, 1.7), pt(a + step, 1.7), pt(a, 0.58), 0.0),
        (pt(a, 0.58), pt(a + step, 1.7), pt(a + 2 * step, 0.58), step),
      ]) {
        final d = math.max(0, math.cos(a + q - sun));
        tri(
          x,
          y,
          z,
          0.55 + 0.75 * d + 0.55 * math.pow(d, 6) + (h(i * 3 + (q > 0 ? 1 : 0)) - 0.5) * 0.7,
        );
      }
    }
    // 가운데 면: 안쪽에서 되비치는 별 무늬.
    final table = Path()..addPolygon([for (var i = 0; i < 8; i++) pt(i * 2 * step, 0.6)], true);
    c
      ..save()
      ..clipPath(table);
    for (var i = 0; i < 16; i++) {
      tri(
        Offset.zero,
        pt(i * step, 0.7),
        pt(i * step + step, 0.7),
        kind == GemKind.gem
            ? (i.isEven ? 1.05 + 0.9 * h(i + 40) : 0.25 + 0.75 * h(i + 60))
            : 0.55 + 0.95 * h(i + 40),
      );
    }
    c
      ..drawPaint(
        Paint()
          ..shader = Gradient.linear(const Offset(-0.6, -0.6), const Offset(0.5, 0.5), const [
            Color(0x99FFFFFF),
            Color(0x00FFFFFF),
          ]),
      )
      ..restore()
      ..drawPath(
        table,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.035
          ..color = const Color(0x77FFFFFF),
      )
      ..restore()
      ..drawPath(
        _shape(kind, 0.97),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.07
          ..shader = Gradient.linear(
            const Offset(-0.7, -0.8),
            const Offset(0.7, 0.8),
            [
              const Color(0xDDFFFFFF),
              const Color(0x22FFFFFF),
              Color.lerp(k, const Color(0xFF3A2A44), 0.6)!.withValues(alpha: 0.7),
            ],
            [0, 0.5, 1],
          ),
      );
    if (look.isOdd) return;
    // 번쩍 (두 그림에 하나).
    c
      ..save()
      ..translate(-0.38, -0.42);
    for (final (a, b) in const [(1.1, 0.07), (0.07, 1.1)]) {
      c
        ..save()
        ..scale(a, b)
        ..drawCircle(
          Offset.zero,
          1,
          Paint()..shader = Gradient.radial(Offset.zero, 1, const [white, Color(0x00FFFFFF)]),
        )
        ..restore();
    }
    c.restore();
  }
}
