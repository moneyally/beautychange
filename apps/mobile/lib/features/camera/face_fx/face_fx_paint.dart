import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:beautychange/features/camera/face_fx/face_pose.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';

/// 얼굴 효과 부품. 효과 하나 = 부품 목록 + 값(모양·색·양) — `face_fx_recipes.dart` 가 효과 id 마다 고른다.
/// 그림 파일 없이 전부 코드로 그린다(ADR 0034). 크기는 두 눈 사이 길이 s 단위.
sealed class FacePart {
  const new();
}

enum EarKind { cat, bunny, round, floppy }

/// 머리 위 귀 한 쌍.
class Ears extends FacePart {
  const new(this.kind, this.color, {this.inner});
  final EarKind kind;
  final Color color;
  final Color? inner;
}

enum NoseKind { cat, bunny, round, puppy }

/// 코끝 동물 코 (+ 수염).
class Nose extends FacePart {
  const new(this.kind, this.color, {this.whiskers = false});
  final NoseKind kind;
  final Color color;
  final bool whiskers;
}

/// 볼 블러셔.
class Blush extends FacePart {
  const new(this.color, {this.alpha = 0.32});
  final Color color;
  final double alpha;
}

enum DotKind { freckle, heart, gem }

/// 볼·눈 밑·콧등(+양 볼로 퍼짐, 주근깨 자리).
enum DotRegion { cheeks, underEye, noseBridge }

/// 볼·눈 밑에 흩뿌린 작은 것 (주근깨·하트·보석).
class Dots extends FacePart {
  const new(
    this.kind,
    this.colors, {
    required this.count,
    this.region = DotRegion.cheeks,
    this.size = 1,
  });
  final DotKind kind;
  final List<Color> colors;

  /// 한쪽 볼(눈 밑)에 몇 개.
  final int count;
  final DotRegion region;
  final double size;
}

/// 눈 밑에서 흘러내리는 글리터 눈물.
class Tears extends FacePart {
  const new(this.colors);
  final List<Color> colors;
}

enum LensShape { round, heart, star, wide, soft }

/// 안경 (테 + 렌즈 색).
class Glasses extends FacePart {
  const new(this.shape, this.frame, {this.tint, this.frameWidth = 0.05});
  final LensShape shape;
  final Color frame;
  final Color? tint;
  final double frameWidth;
}

class Crown extends FacePart {
  const new(this.color, {this.gems = const []});
  final Color color;
  final List<Color> gems;
}

class Butterflies extends FacePart {
  const new(this.colors);
  final List<Color> colors;
}

class HairPins extends FacePart {
  const new(this.colors);
  final List<Color> colors;
}

/// 반짝이 자리. eyeCorner = 눈 앞머리 + 애교살 (요즘 유행 '눈 앞머리에 콕콕').
enum GlitterRegion { cheeks, underEye, eyeCorner, glasses, crown, head, face, forehead }

/// 반짝이 가루 ([amount] 0~1). [flares] 면 큰 별빛 몇 개를 더한다.
class Glitter extends FacePart {
  const new(this.amount, this.region, this.colors, {this.flares = false});
  final double amount;
  final GlitterRegion region;
  final List<Color> colors;
  final bool flares;
}

/// [faces](0~1, 바로 선 그림) 마다 [parts] 를 [size] 그림 위에 그린다. [t] 0~1 은 반짝임·날갯짓 시각(되풀이되게 한 바퀴).
/// 미리보기·저장이 같은 함수 — 자리는 [seed] 로 정해져 프레임마다 흔들리지 않는다.
void paintFaceEffect(
  Canvas canvas,
  Size size,
  List<FaceGeometry> faces,
  List<FacePart> parts, {
  double t = 0,
  int seed = 7,
}) {
  for (var fi = 0; fi < faces.length; fi++) {
    final pose = FacePose.of(faces[fi], size);
    if (pose == null) continue;
    for (var pi = 0; pi < parts.length; pi++) {
      final rnd = math.Random(seed * 1009 + fi * 131 + pi * 17);
      _Painter(canvas, pose, rnd, t).part(parts[pi]);
    }
  }
}

class _Painter {
  new(this.c, this.f, this.rnd, this.t);

  final Canvas c;
  final FacePose f;
  final math.Random rnd;
  final double t;

  double get s => f.s;

  /// [p] 에 자리를 잡고(얼굴 기울기·s 크기) 그린다. [sx] 는 고개를 돌린 쪽을 좁힌다.
  void at(Offset p, void Function() draw, {double sx = 1, double rot = 0}) {
    c
      ..save()
      ..translate(p.dx, p.dy)
      ..rotate(f.roll + rot)
      ..scale(s * sx, s);
    draw();
    c.restore();
  }

  void part(FacePart p) => switch (p) {
    Ears() => _ears(p),
    Nose() => _nose(p),
    Blush() => _blush(p),
    Dots() => _dots(p),
    Tears() => _tears(p),
    Glasses() => _glasses(p),
    Crown() => _crown(p),
    Butterflies() => _butterflies(p),
    HairPins() => _pins(p),
    Glitter() => _glitter(p),
  };

  Paint fill(Color color) => Paint()
    ..color = color
    ..isAntiAlias = true;

  Paint stroke(Color color, double w) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..isAntiAlias = true;

  /// 아래로 살짝 어두워지는 채움 (평면 스티커 티를 덜어 준다).
  Paint shade(Color color, Rect r) => Paint()
    ..isAntiAlias = true
    ..shader = Gradient.linear(
      r.topCenter,
      r.bottomCenter,
      [
        Color.lerp(color, const Color(0xFFFFFFFF), 0.18)!,
        color,
        Color.lerp(color, const Color(0xFF000000), 0.14)!,
      ],
      const [0, 0.55, 1],
    );

  // ── 귀 ───────────────────────────────────────────────
  void _ears(Ears e) {
    for (final side in const [-1.0, 1.0]) {
      final sx = side < 0 ? f.sideL : f.sideR;
      switch (e.kind) {
        case EarKind.cat:
          at(
            f.crown + f.u * (side * 0.8 * s * sx) + f.v * (0.12 * s),
            () {
              final outer = _catEar(0.62, 0.72);
              c.drawPath(outer, shade(e.color, outer.getBounds()));
              if (e.inner case final i?) {
                c.drawPath(_catEar(0.36, 0.46).shift(const Offset(0, -0.07)), fill(i));
              }
              c.drawPath(outer, stroke(Color.lerp(e.color, const Color(0xFF000000), 0.25)!, 0.025));
            },
            sx: sx,
            rot: side * 0.32,
          );
        case EarKind.bunny:
          at(
            f.crown + f.u * (side * 0.42 * s * sx) + f.v * (0.05 * s),
            () {
              final outer = Rect.fromCenter(
                center: const Offset(0, -0.62),
                width: 0.42,
                height: 1.4,
              );
              c.drawOval(outer, shade(e.color, outer));
              if (e.inner case final i?) {
                c.drawOval(
                  Rect.fromCenter(center: const Offset(0, -0.56), width: 0.2, height: 1.05),
                  fill(i),
                );
              }
              c.drawOval(outer, stroke(Color.lerp(e.color, const Color(0xFF000000), 0.2)!, 0.022));
            },
            sx: sx,
            rot: side * 0.2,
          );
        case EarKind.round:
          at(f.crown + f.u * (side * 0.95 * s * sx) + f.v * (0.18 * s), () {
            final outer = Rect.fromCircle(center: Offset.zero, radius: 0.36);
            c.drawOval(outer, shade(e.color, outer));
            if (e.inner case final i?) c.drawCircle(const Offset(0, 0.03), 0.19, fill(i));
          }, sx: sx);
        case EarKind.floppy:
          at(f.crown + f.u * (side * 1.25 * s * sx) + f.v * (0.55 * s), () {
            final p = Path()
              ..moveTo(0, -0.35)
              ..cubicTo(side * 0.42, -0.3, side * 0.5, 0.5, side * 0.2, 0.85)
              ..cubicTo(side * 0.05, 1.02, side * -0.18, 0.75, side * -0.12, 0.3)
              ..close();
            c.drawPath(p, shade(e.color, p.getBounds()));
            if (e.inner case final i?) {
              c.drawPath(
                p.transform(_scaleAbout(const Offset(0, 0.2), 0.62)),
                fill(i.withValues(alpha: 0.7)),
              );
            }
          }, sx: sx);
      }
    }
  }

  Path _catEar(double w, double h) => Path()
    ..moveTo(-w / 2, 0)
    ..quadraticBezierTo(-w * 0.42, -h * 0.75, -w * 0.05, -h)
    ..quadraticBezierTo(0, -h * 1.02, w * 0.08, -h * 0.95)
    ..quadraticBezierTo(w * 0.45, -h * 0.55, w / 2, 0)
    ..close();

  Float64List _scaleAbout(Offset o, double k) => Float64List.fromList([
    k, 0, 0, 0, //
    0, k, 0, 0,
    0, 0, 1, 0,
    o.dx * (1 - k), o.dy * (1 - k), 0, 1,
  ]);

  // ── 코 ───────────────────────────────────────────────
  void _nose(Nose n) {
    at(f.noseTip, () {
      final dark = Color.lerp(n.color, const Color(0xFF000000), 0.3)!;
      switch (n.kind) {
        case NoseKind.cat:
          final p = Path()
            ..moveTo(-0.15, -0.06)
            ..quadraticBezierTo(0, -0.11, 0.15, -0.06)
            ..quadraticBezierTo(0.03, 0.12, 0, 0.13)
            ..quadraticBezierTo(-0.03, 0.12, -0.15, -0.06)
            ..close();
          c.drawPath(p, shade(n.color, p.getBounds()));
        case NoseKind.bunny:
          final p = Path()
            ..moveTo(0, 0.08)
            ..cubicTo(-0.16, -0.02, -0.1, -0.12, 0, -0.06)
            ..cubicTo(0.1, -0.12, 0.16, -0.02, 0, 0.08)
            ..close();
          c.drawPath(p, shade(n.color, p.getBounds()));
        case NoseKind.round:
          final r = Rect.fromCenter(center: Offset.zero, width: 0.4, height: 0.28);
          c.drawOval(r, shade(n.color, r));
        case NoseKind.puppy:
          final p = Path()
            ..moveTo(-0.26, -0.08)
            ..quadraticBezierTo(0, -0.2, 0.26, -0.08)
            ..quadraticBezierTo(0.24, 0.14, 0, 0.17)
            ..quadraticBezierTo(-0.24, 0.14, -0.26, -0.08)
            ..close();
          c.drawPath(p, shade(n.color, p.getBounds()));
      }
      // 반짝 하이라이트.
      c.drawOval(
        Rect.fromCenter(center: const Offset(-0.05, -0.05), width: 0.08, height: 0.04),
        fill(const Color(0xFFFFFFFF).withValues(alpha: 0.55)),
      );
      if (n.whiskers) {
        final w = stroke(dark.withValues(alpha: 0.55), 0.018);
        for (final side in const [-1.0, 1.0]) {
          for (var i = -1; i <= 1; i++) {
            final start = Offset(side * 0.32, 0.12 + i * 0.07);
            c.drawLine(start, start + Offset(side * 0.62, i * 0.1 - 0.02), w);
          }
        }
      }
    });
  }

  // ── 볼 ───────────────────────────────────────────────
  void _blush(Blush b) {
    for (final (cheek, sx) in [(f.cheekL, f.sideL), (f.cheekR, f.sideR)]) {
      at(cheek, () {
        final r = Rect.fromCenter(center: Offset.zero, width: 0.95, height: 0.62);
        c.drawOval(
          r,
          Paint()
            // 피부색과 곱해 섞는다 (평평한 색을 얹지 않게 — 메이크업 블렌드 Multiply, 조사 B).
            ..blendMode = BlendMode.multiply
            ..shader = Gradient.radial(
              Offset.zero,
              0.47,
              [b.color.withValues(alpha: b.alpha), b.color.withValues(alpha: 0)],
              null,
              TileMode.clamp,
              Float64List.fromList([1, 0, 0, 0, 0, 0.65, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]),
            ),
        );
      }, sx: sx);
    }
  }

  void _dots(Dots d) {
    if (d.region == DotRegion.noseBridge) return _freckles(d);
    for (final left in const [true, false]) {
      final sx = left ? f.sideL : f.sideR;
      final center = d.region == DotRegion.cheeks
          // 주근깨는 볼에서 코 쪽으로 조금 (사람들이 그리는 자리).
          ? (left ? f.cheekL : f.cheekR) + f.u * ((left ? 1 : -1) * 0.12 * s) - f.v * (0.08 * s)
          : f.underEye(left);
      at(center, () {
        for (var i = 0; i < d.count; i++) {
          final Offset p;
          if (d.region == DotRegion.underEye) {
            // 눈 밑 바깥쪽 반달 위에 줄지어.
            final k = d.count == 1 ? 0.5 : i / (d.count - 1);
            final a = math.pi * (0.15 + 0.7 * k);
            p = Offset((left ? -1 : 1) * math.cos(a) * 0.34, math.sin(a) * 0.12 - 0.04);
          } else {
            final a = rnd.nextDouble() * math.pi * 2;
            final r = math.sqrt(rnd.nextDouble());
            p = Offset(math.cos(a) * r * 0.42, math.sin(a) * r * 0.26);
          }
          final color = d.colors[i % d.colors.length];
          final k = (0.75 + rnd.nextDouble() * 0.5) * d.size;
          switch (d.kind) {
            case DotKind.freckle:
              c.drawOval(
                Rect.fromCenter(center: p, width: 0.036 * k, height: 0.03 * k),
                fill(color.withValues(alpha: 0.3 + rnd.nextDouble() * 0.4)),
              );
            case DotKind.heart:
              _heart(p, 0.21 * k, color, rot: (rnd.nextDouble() - 0.5) * 0.6);
            case DotKind.gem:
              _gem(p, 0.065 * k, color);
          }
        }
      }, sx: sx);
    }
  }

  /// 자연 주근깨: 콧등 가운데 많고 볼로 갈수록 적게, 크기·진하기 제각각, 피부와 곱해 섞음 (조사 C '자연 주근깨').
  void _freckles(Dots d) {
    // 두 눈 사이와 코끝의 가운데쯤 = 콧등.
    final center = Offset.lerp(f.mid, f.noseTip, 0.42)!;
    final sx = (f.sideL + f.sideR) / 2;
    double gauss() {
      // 두 균등 난수 합 근사 (가운데 몰림).
      return (rnd.nextDouble() + rnd.nextDouble() + rnd.nextDouble() - 1.5) / 1.5;
    }

    at(center, () {
      for (var i = 0; i < d.count; i++) {
        final x = gauss() * 1.1;
        // 콧등을 가로질러 광대 위쪽으로 (볼 쪽은 살짝 내려가는 활 모양).
        final y = gauss() * 0.1 + x * x * 0.18;
        // 작은 점이 많고 큰 점은 드물게 (로그 분포).
        final diameter =
            0.012 * math.exp(rnd.nextDouble() * rnd.nextDouble() * math.log(3)) * d.size;
        final color = d.colors[i % d.colors.length];
        c.drawOval(
          Rect.fromCenter(center: Offset(x, y), width: diameter * 1.15, height: diameter),
          fill(color.withValues(alpha: 0.25 + rnd.nextDouble() * 0.35))
            ..blendMode = BlendMode.multiply,
        );
      }
    }, sx: sx);
  }

  void _heart(Offset p, double w, Color color, {double rot = 0}) {
    c
      ..save()
      ..translate(p.dx, p.dy)
      ..rotate(rot);
    final path = _heartPath(w);
    c
      ..drawPath(path, shade(color, path.getBounds()))
      ..drawOval(
        Rect.fromCenter(center: Offset(-w * 0.2, -w * 0.16), width: w * 0.18, height: w * 0.1),
        fill(const Color(0xFFFFFFFF).withValues(alpha: 0.7)),
      )
      ..restore();
  }

  Path _heartPath(double w) => Path()
    ..moveTo(0, 0.38 * w)
    ..cubicTo(-0.6 * w, -0.05 * w, -0.32 * w, -0.58 * w, 0, -0.24 * w)
    ..cubicTo(0.32 * w, -0.58 * w, 0.6 * w, -0.05 * w, 0, 0.38 * w)
    ..close();

  void _gem(Offset p, double r, Color color) {
    final path = Path()
      ..moveTo(p.dx, p.dy - r)
      ..lineTo(p.dx + r * 0.85, p.dy - r * 0.2)
      ..lineTo(p.dx, p.dy + r)
      ..lineTo(p.dx - r * 0.85, p.dy - r * 0.2)
      ..close();
    c
      ..drawPath(
        path,
        Paint()
          ..shader = Gradient.linear(
            p - Offset(r, r),
            p + Offset(r, r),
            [const Color(0xFFFFFFFF), color, Color.lerp(color, const Color(0xFF000000), 0.2)!],
            const [0, 0.5, 1],
          ),
      )
      ..drawPath(path, stroke(const Color(0xFFFFFFFF).withValues(alpha: 0.8), r * 0.12));
    _spark(p + Offset(r * 0.3, -r * 0.4), r * 0.9, const Color(0xFFFFFFFF), 0.9);
  }

  void _tears(Tears tr) {
    for (final left in const [true, false]) {
      final sx = left ? f.sideL : f.sideR;
      // 눈 밑 가운데에서 살짝 코 쪽으로, 아래로 흐른다.
      at(f.underEye(left) + f.v * (0.02 * s), () {
        c.scale(1, 0.62); // 눈 밑에서 볼 가운데까지만
        final path = Path()
          ..moveTo(-0.035, 0)
          ..quadraticBezierTo(-0.06, 0.45, -0.03, 0.82)
          ..lineTo(0.03, 0.82)
          ..quadraticBezierTo(0.05, 0.45, 0.035, 0)
          ..close();
        c.drawPath(
          path,
          Paint()
            ..shader = Gradient.linear(Offset.zero, const Offset(0, 0.82), [
              tr.colors.first.withValues(alpha: 0.65),
              tr.colors.last.withValues(alpha: 0.25),
            ]),
        );
        // 끝 방울.
        final drop = Path()
          ..moveTo(0, 0.78)
          ..cubicTo(0.09, 0.9, 0.08, 1, 0, 1)
          ..cubicTo(-0.08, 1, -0.09, 0.9, 0, 0.78)
          ..close();
        c.drawPath(
          drop,
          Paint()
            ..shader = Gradient.linear(const Offset(-0.08, 0.8), const Offset(0.08, 1), [
              const Color(0xFFFFFFFF),
              tr.colors[tr.colors.length > 1 ? 1 : 0],
            ]),
        );
        for (var i = 0; i < 16; i++) {
          final y = rnd.nextDouble() * 0.95;
          final x = (rnd.nextDouble() - 0.5) * 0.12;
          _spark(
            Offset(x, y),
            0.03 + rnd.nextDouble() * 0.03,
            tr.colors[i % tr.colors.length],
            _twinkle(i),
          );
        }
      }, sx: sx);
    }
  }

  // ── 안경 ─────────────────────────────────────────────
  void _glasses(Glasses g) {
    at(f.mid, () {
      final lenses = [
        for (final x in const [-0.5, 0.5]) _lens(g.shape, Offset(x, 0.02)),
      ];
      final frame = stroke(g.frame, g.frameWidth);
      for (final l in lenses) {
        if (g.tint case final tint?) {
          c.drawPath(
            l,
            Paint()
              ..shader = Gradient.linear(l.getBounds().topCenter, l.getBounds().bottomCenter, [
                tint,
                tint.withValues(alpha: tint.a * 0.45),
              ]),
          );
        }
        // 렌즈 반사 한 줄.
        final b = l.getBounds();
        c
          ..drawLine(
            Offset(b.left + b.width * 0.28, b.top + b.height * 0.25),
            Offset(b.left + b.width * 0.42, b.top + b.height * 0.12),
            stroke(const Color(0xFFFFFFFF).withValues(alpha: 0.5), 0.03),
          )
          ..drawPath(l, frame);
      }
      final bridgeL = lenses[0].getBounds().centerRight;
      final bridgeR = lenses[1].getBounds().centerLeft;
      c
        ..drawPath(
          Path()
            ..moveTo(bridgeL.dx, bridgeL.dy - 0.04)
            ..quadraticBezierTo(0, bridgeL.dy - 0.12, bridgeR.dx, bridgeR.dy - 0.04),
          frame,
        )
        ..drawLine(lenses[0].getBounds().centerLeft, const Offset(-1.05, -0.05), frame)
        ..drawLine(lenses[1].getBounds().centerRight, const Offset(1.05, -0.05), frame);
    });
  }

  Path _lens(LensShape shape, Offset o) => switch (shape) {
    LensShape.round => Path()..addOval(Rect.fromCircle(center: o, radius: 0.36)),
    LensShape.heart => _heartPath(0.95).shift(o + const Offset(0, 0.02)),
    LensShape.star => _starPath(o, 0.42, 0.22),
    LensShape.wide => Path()..addOval(Rect.fromCenter(center: o, width: 0.86, height: 0.5)),
    LensShape.soft =>
      Path()..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: o, width: 0.78, height: 0.58),
          const Radius.circular(0.2),
        ),
      ),
  };

  Path _starPath(Offset o, double r, double inner) {
    final p = Path();
    for (var i = 0; i < 10; i++) {
      final a = -math.pi / 2 + i * math.pi / 5;
      final rr = i.isEven ? r : inner;
      final q = o + Offset(math.cos(a) * rr, math.sin(a) * rr);
      if (i == 0) {
        p.moveTo(q.dx, q.dy);
      } else {
        p.lineTo(q.dx, q.dy);
      }
    }
    return p..close();
  }

  // ── 머리 장식 ────────────────────────────────────────
  void _crown(Crown cr) {
    at(f.headTop - f.v * (0.05 * s), () {
      final p = Path()
        ..moveTo(-0.62, 0)
        ..lineTo(-0.7, -0.5)
        ..lineTo(-0.36, -0.24)
        ..lineTo(0, -0.62)
        ..lineTo(0.36, -0.24)
        ..lineTo(0.7, -0.5)
        ..lineTo(0.62, 0)
        ..quadraticBezierTo(0, 0.08, -0.62, 0)
        ..close();
      final gold = Paint()
        ..shader = Gradient.linear(
          const Offset(0, -0.62),
          const Offset(0, 0.05),
          [
            Color.lerp(cr.color, const Color(0xFFFFFFFF), 0.5)!,
            cr.color,
            Color.lerp(cr.color, const Color(0xFF000000), 0.3)!,
          ],
          const [0, 0.5, 1],
        );
      c
        ..drawPath(p, gold)
        ..drawPath(p, stroke(Color.lerp(cr.color, const Color(0xFF000000), 0.4)!, 0.025));
      for (final tip in const [Offset(-0.7, -0.5), Offset(0, -0.62), Offset(0.7, -0.5)]) {
        c.drawCircle(tip, 0.06, fill(Color.lerp(cr.color, const Color(0xFFFFFFFF), 0.6)!));
      }
      for (var i = 0; i < cr.gems.length; i++) {
        final x = (i - (cr.gems.length - 1) / 2) * 0.36;
        _gem(Offset(x, -0.14), 0.08, cr.gems[i]);
      }
    });
  }

  void _butterflies(Butterflies b) {
    // 머리 위 양옆에 둘, 한쪽 볼 위에 하나.
    final spots = [
      (f.headTop + f.u * (-0.85 * s) - f.v * (0.15 * s), 0.55, -0.4),
      (f.headTop + f.u * (0.95 * s) + f.v * (0.1 * s), 0.7, 0.35),
      (f.cheekR + f.u * (0.35 * s) - f.v * (0.45 * s), 0.42, 0.2),
    ];
    for (var i = 0; i < spots.length; i++) {
      final (p, k, rot) = spots[i];
      final flap = 0.8 + 0.2 * math.sin(2 * math.pi * (t * 2 + i * 0.3));
      final color = b.colors[i % b.colors.length];
      at(p, () {
        c.scale(k * flap, k);
        for (final side in const [-1.0, 1.0]) {
          final up = Rect.fromCenter(center: Offset(side * 0.3, -0.18), width: 0.55, height: 0.5);
          final low = Rect.fromCenter(center: Offset(side * 0.22, 0.2), width: 0.36, height: 0.34);
          final paint = Paint()
            ..shader = Gradient.radial(
              Offset(side * 0.15, 0),
              0.5,
              [const Color(0xFFFFFFFF), color, Color.lerp(color, const Color(0xFF000000), 0.25)!],
              const [0, 0.55, 1],
            );
          c
            ..drawOval(up, paint)
            ..drawOval(low, paint);
        }
        c.drawLine(
          const Offset(0, -0.3),
          const Offset(0, 0.32),
          stroke(const Color(0xFF3A3040), 0.05),
        );
      }, rot: rot);
    }
  }

  void _pins(HairPins h) {
    // 이마 위 한쪽(화면 오른쪽)에 비스듬히.
    for (var i = 0; i < 3; i++) {
      final p = f.forehead + f.u * ((0.55 + i * 0.22) * s) - f.v * ((0.12 + i * 0.06) * s);
      at(p, () {
        final r = RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: 0.48, height: 0.075),
          const Radius.circular(0.04),
        );
        c
          ..drawRRect(r, shade(h.colors[i % h.colors.length], r.outerRect))
          ..drawCircle(const Offset(-0.24, 0), 0.06, fill(const Color(0xFFFFF8F0)))
          ..drawCircle(const Offset(-0.26, -0.02), 0.02, fill(const Color(0xFFFFFFFF)));
      }, rot: -0.55);
    }
  }

  // ── 반짝이 ───────────────────────────────────────────
  void _glitter(Glitter g) {
    final n = (g.amount * 70).round();
    for (var i = 0; i < n; i++) {
      final p = _glitterSpot(g.region);
      // 크기는 로그 분포: 작은 가루가 대부분, 큰 별은 몇 개 (똑같은 별이 줄지으면 싸 보인다 — 조사 C).
      final size = 0.012 * math.exp(math.pow(rnd.nextDouble(), 2.2) * math.log(5)) * s;
      _sparkAt(p, size, g.colors[i % g.colors.length], _twinkle(i), star: size > 0.04 * s);
    }
    if (g.flares) {
      for (var i = 0; i < 4; i++) {
        final p = _glitterSpot(g.region);
        _sparkAt(
          p,
          (0.1 + rnd.nextDouble() * 0.06) * s,
          const Color(0xFFFFFFFF),
          _twinkle(i + 97),
          star: true,
        );
      }
    }
  }

  /// 자리 하나 (그림 좌표).
  Offset _glitterSpot(GlitterRegion r) {
    double n() => rnd.nextDouble() * 2 - 1;
    Offset ell(Offset center, double rx, double ry) {
      final a = rnd.nextDouble() * 2 * math.pi;
      final k = math.sqrt(rnd.nextDouble());
      return center + f.u * (math.cos(a) * k * rx * s) + f.v * (math.sin(a) * k * ry * s);
    }

    final left = rnd.nextBool();
    return switch (r) {
      GlitterRegion.cheeks => ell(left ? f.cheekL : f.cheekR, 0.42, 0.3),
      GlitterRegion.underEye => ell(f.underEye(left), 0.34, 0.12),
      // 절반은 눈 앞머리(코 쪽 눈꼬리), 절반은 애교살.
      GlitterRegion.eyeCorner =>
        rnd.nextBool()
            ? ell(
                (left ? f.eyeL : f.eyeR) + f.u * ((left ? 0.3 : -0.3) * s) + f.v * (0.04 * s),
                0.08,
                0.07,
              )
            : ell(f.underEye(left) - f.v * (0.06 * s), 0.3, 0.07),
      GlitterRegion.glasses => () {
        final a = rnd.nextDouble() * 2 * math.pi;
        return f.mid +
            f.u * ((left ? -0.5 : 0.5) * s + math.cos(a) * 0.4 * s) +
            f.v * (math.sin(a) * 0.4 * s);
      }(),
      GlitterRegion.crown =>
        f.headTop + f.u * (n() * 0.7 * s) - f.v * ((0.05 + rnd.nextDouble() * 0.6) * s),
      GlitterRegion.head =>
        f.headTop + f.u * (n() * 1.2 * s) - f.v * ((rnd.nextDouble() * 0.9 - 0.2) * s),
      GlitterRegion.forehead => ell(f.forehead, 0.8, 0.25),
      GlitterRegion.face => ell((f.mid + f.mouth) / 2, f.faceWidth / s * 0.45, 1),
    };
  }

  /// 반짝임 0.15~1: 알갱이마다 다른 시작점·다른 박자(한 바퀴에 1번 또는 2번 = 1.6초·0.8초)로 sin² 모양.
  /// 다 같이 깜빡이면 싸 보인다 (조사 C). [t] 가 0~1 한 바퀴라 끊김 없이 되풀이된다.
  double _twinkle(int i) {
    final h = math.sin(i * 12.9898 + 78.233) * 43758.5453;
    final phase = h - h.floorToDouble();
    final beats = 1 + (i * 7) % 2;
    final w = math.sin(math.pi * (t * beats + phase));
    return 0.15 + 0.85 * w * w;
  }

  /// 지금 좌표계(s 단위) 안의 반짝이: 네 갈래 + 가운데 점, [star] 면 가는 대각 두 갈래와 작은 빛 번짐.
  /// 빛은 더해 섞는다 (BlendMode.plus — 밝은 곳에서 하얗게 빛나게).
  void _spark(Offset p, double r, Color color, double k, {bool star = false}) {
    final paint = fill(color.withValues(alpha: color.a * k))..blendMode = BlendMode.plus;
    if (star) {
      c.drawCircle(
        p,
        r * 0.9,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = Gradient.radial(p, r * 0.9, [
            color.withValues(alpha: 0.45 * k),
            color.withValues(alpha: 0),
          ]),
      );
    }
    c
      ..drawOval(Rect.fromCenter(center: p, width: r * 0.26, height: r * 2), paint)
      ..drawOval(Rect.fromCenter(center: p, width: r * 2, height: r * 0.26), paint);
    if (star) {
      final thin = stroke(color.withValues(alpha: color.a * k * 0.7), r * 0.06)
        ..blendMode = BlendMode.plus;
      final d = r * 0.55;
      c
        ..drawLine(p - Offset(d, d), p + Offset(d, d), thin)
        ..drawLine(p - Offset(d, -d), p + Offset(d, -d), thin);
    }
    c.drawCircle(
      p,
      r * 0.24,
      fill(const Color(0xFFFFFFFF).withValues(alpha: k))..blendMode = BlendMode.plus,
    );
  }

  /// 그림 좌표의 반짝이 (얼굴 기울기만 따른다).
  void _sparkAt(Offset p, double r, Color color, double k, {bool star = false}) {
    c
      ..save()
      ..translate(p.dx, p.dy)
      ..rotate(f.roll);
    _spark(Offset.zero, r, color, k, star: star);
    c.restore();
  }
}
