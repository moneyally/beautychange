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

enum DotKind { freckle, heart, gem, star }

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

/// 렌즈 모양. catEye·butterfly·aviator 는 바깥쪽(귀 쪽)이 다르게 생겨 양쪽을 거울로 그린다.
/// shield = 두 눈을 한 장으로 덮는 고글 (코 다리 없음).
enum LensShape {
  round,
  heart,
  star,
  wide,
  soft,
  catEye,
  butterfly,
  aviator,
  slim,
  square,
  flower,
  shield,
}

/// 안경 (테 + 렌즈 색 + 장식). [rhinestones] = 테를 따라 박은 큐빅 색, [chain] = 다리 끝에서 늘어지는 진주 줄 색.
class Glasses extends FacePart {
  const new(
    this.shape,
    this.frame, {
    this.tint,
    this.frameWidth = 0.05,
    this.rhinestones,
    this.chain,
  });
  final LensShape shape;
  final Color frame;
  final Color? tint;
  final double frameWidth;
  final Color? rhinestones;
  final Color? chain;
}

/// 판다 눈 무늬: 눈을 감싸는 진한 얼룩 (눈 자리는 뚫어 눈은 그대로 보인다). 바깥 아래로 처진 판다 모양.
class EyePatches extends FacePart {
  const new(this.color, {this.alpha = 0.85});
  final Color color;
  final double alpha;
}

/// 눈두덩 섀도 (피부와 곱해 섞음 — 블러셔와 같은 방식).
class EyeShadow extends FacePart {
  const new(this.color, {this.alpha = 0.3});
  final Color color;
  final double alpha;
}

/// 입술 윤기: 입술 테두리 안에만 색을 곱해 얹고 아랫입술 가운데에 빛 한 점.
class LipShine extends FacePart {
  const new(this.color, {this.alpha = 0.3});
  final Color color;
  final double alpha;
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
/// eyelids = 눈두덩, lips = 입술 테두리 안, noseBridge = 콧등·광대 위 띠, falling = 얼굴 둘레로 천천히 떨어짐.
enum GlitterRegion {
  cheeks,
  underEye,
  eyeCorner,
  glasses,
  crown,
  head,
  face,
  forehead,
  eyelids,
  lips,
  noseBridge,
  falling,
}

/// 반짝이 알갱이 모양: 빛(네 갈래) · 작은 하트 · 작은 별.
enum GlitterBit { spark, heart, star }

/// 반짝이 가루 ([amount] 0~1). [flares] 면 큰 별빛 몇 개를 더한다.
/// [holo] 면 알갱이마다 무지갯빛이 시각에 따라 돈다 (오로라·홀로그램 가루).
class Glitter extends FacePart {
  const new(
    this.amount,
    this.region,
    this.colors, {
    this.flares = false,
    this.bit = GlitterBit.spark,
    this.holo = false,
  });
  final double amount;
  final GlitterRegion region;
  final List<Color> colors;
  final bool flares;
  final GlitterBit bit;
  final bool holo;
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
    EyePatches() => _patches(p),
    EyeShadow() => _shadow(p),
    LipShine() => _lipShine(p),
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
            case DotKind.star:
              _star(p, 0.1 * k, color, rot: (rnd.nextDouble() - 0.5) * 0.8);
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

  /// 작은 별 스티커 (지금 좌표계 안, 반지름 [r]).
  void _star(Offset p, double r, Color color, {double rot = 0, double alpha = 1}) {
    c
      ..save()
      ..translate(p.dx, p.dy)
      ..rotate(rot);
    final path = _starPath(Offset.zero, r, r * 0.45);
    c
      ..drawPath(path, shade(color.withValues(alpha: color.a * alpha), path.getBounds()))
      ..drawCircle(
        Offset(-r * 0.15, -r * 0.2),
        r * 0.14,
        fill(const Color(0xFFFFFFFF).withValues(alpha: 0.75 * alpha)),
      )
      ..restore();
  }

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

  // ── 판다 눈 무늬·섀도·입술 ───────────────────────────
  void _patches(EyePatches e) {
    for (final left in const [true, false]) {
      final side = left ? -1.0 : 1.0;
      at(
        left ? f.eyeL : f.eyeR,
        () {
          // 피부와 곱해 섞는 고리 모양: 눈 자리(가운데)는 거의 그대로, 둘레가 진하고, 바깥 끝은 부드럽게 사라진다.
          // 무늬 가운데는 눈보다 바깥·아래 — 판다처럼 아래로 처져 보이게.
          const c0 = Offset(0.07, 0.1);
          final center = Offset(side * c0.dx, c0.dy);
          final m = Float64List.fromList([1, 0, 0, 0, 0, 0.74, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]);
          c.drawOval(
            Rect.fromCenter(center: center, width: 0.9, height: 0.68),
            Paint()
              ..blendMode = BlendMode.multiply
              ..shader = Gradient.radial(
                center,
                0.45,
                [
                  e.color.withValues(alpha: 0),
                  e.color.withValues(alpha: 0),
                  e.color.withValues(alpha: e.alpha),
                  e.color.withValues(alpha: e.alpha * 0.9),
                  e.color.withValues(alpha: 0),
                ],
                const [0, 0.36, 0.56, 0.8, 1],
                TileMode.clamp,
                m,
              ),
          );
        },
        sx: left ? f.sideL : f.sideR,
        rot: side * 0.38,
      );
    }
  }

  void _shadow(EyeShadow e) {
    for (final left in const [true, false]) {
      at(f.eyelid(left), () {
        final m = Float64List.fromList([1, 0, 0, 0, 0, 0.42, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]);
        c.drawOval(
          Rect.fromCenter(center: Offset.zero, width: 0.66, height: 0.3),
          Paint()
            ..blendMode = BlendMode.multiply
            ..shader = Gradient.radial(
              Offset.zero,
              0.33,
              [e.color.withValues(alpha: e.alpha), e.color.withValues(alpha: 0)],
              null,
              TileMode.clamp,
              m,
            ),
        );
      }, sx: left ? f.sideL : f.sideR);
    }
  }

  Path? _lipsPath() {
    if (f.lips.length < 4) return null;
    final p = Path()..moveTo(f.lips.first.dx, f.lips.first.dy);
    for (final q in f.lips.skip(1)) {
      p.lineTo(q.dx, q.dy);
    }
    return p..close();
  }

  void _lipShine(LipShine l) {
    final path = _lipsPath();
    if (path == null) return;
    c.drawPath(path, fill(l.color.withValues(alpha: l.alpha))..blendMode = BlendMode.multiply);
    // 아랫입술 가운데 빛 한 점 (아랫선 점들의 가운데에서 조금 위).
    final lower = f.lips.sublist(f.lips.length ~/ 2);
    final at0 = FaceGeometry.meanOf(lower) - f.v * (0.05 * s);
    c
      ..save()
      ..translate(at0.dx, at0.dy)
      ..rotate(f.roll)
      ..drawOval(
        Rect.fromCenter(center: Offset.zero, width: 0.18 * s, height: 0.05 * s),
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = Gradient.radial(Offset.zero, 0.09 * s, [
            const Color(0xFFFFFFFF).withValues(alpha: 0.45),
            const Color(0x00FFFFFF),
          ]),
      )
      ..restore();
  }

  // ── 안경 ─────────────────────────────────────────────
  void _glasses(Glasses g) {
    at(f.mid, () {
      final frame = stroke(g.frame, g.frameWidth);
      final shield = g.shape == LensShape.shield;
      final lenses = shield
          ? [_shieldPath()]
          : [
              for (final side in const [-1.0, 1.0]) _lens(g.shape, Offset(side * 0.5, 0.02), side),
            ];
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
        // 렌즈 반사 한 줄 (고글은 양쪽에 하나씩).
        final b = l.getBounds();
        for (final x in shield ? const [0.18, 0.68] : const [0.28]) {
          c.drawLine(
            Offset(b.left + b.width * x, b.top + b.height * 0.28),
            Offset(b.left + b.width * (x + 0.12), b.top + b.height * 0.14),
            stroke(const Color(0xFFFFFFFF).withValues(alpha: 0.5), 0.03),
          );
        }
        c.drawPath(l, frame);
        if (g.rhinestones case final stone?) _rim(l, stone);
      }
      final outerL = lenses.first.getBounds().centerLeft;
      final outerR = lenses.last.getBounds().centerRight;
      if (!shield) {
        final bridgeL = lenses[0].getBounds().centerRight;
        final bridgeR = lenses[1].getBounds().centerLeft;
        c.drawPath(
          Path()
            ..moveTo(bridgeL.dx, bridgeL.dy - 0.04)
            ..quadraticBezierTo(0, bridgeL.dy - 0.12, bridgeR.dx, bridgeR.dy - 0.04),
          frame,
        );
      }
      final templeL = Offset(math.min(-1.05, outerL.dx - 0.08), -0.05);
      final templeR = Offset(math.max(1.05, outerR.dx + 0.08), -0.05);
      c
        ..drawLine(outerL, templeL, frame)
        ..drawLine(outerR, templeR, frame);
      if (g.chain case final pearl?) {
        for (final (temple, side) in [(templeL, -1.0), (templeR, 1.0)]) {
          _pearls(temple, Offset(side * 1.35, 0.7), Offset(side * 1.12, 1.55), pearl);
        }
      }
    });
  }

  /// 렌즈 하나. [side] −1 = 화면 왼쪽 렌즈 — 바깥쪽 모양(캣아이 끝 등)이 귀 쪽으로 가게 좌우를 뒤집는다.
  Path _lens(LensShape shape, Offset o, double side) {
    Path mirrored(Path p) => p.transform(
      Float64List.fromList([side, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, o.dx, o.dy, 0, 1]),
    );
    return switch (shape) {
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
      // 바깥 위 끝이 올라간 고양이 눈.
      LensShape.catEye => mirrored(
        Path()
          ..moveTo(-0.34, -0.06)
          ..quadraticBezierTo(0.02, -0.22, 0.46, -0.3)
          ..quadraticBezierTo(0.38, 0.06, 0.2, 0.2)
          ..quadraticBezierTo(-0.1, 0.3, -0.3, 0.16)
          ..quadraticBezierTo(-0.42, 0.06, -0.34, -0.06)
          ..close(),
      ),
      // 위가 넓게 바깥으로 펼쳐진 나비 날개.
      LensShape.butterfly => mirrored(
        Path()
          ..moveTo(-0.3, -0.1)
          ..quadraticBezierTo(-0.02, -0.5, 0.56, -0.36)
          ..quadraticBezierTo(0.62, 0, 0.34, 0.12)
          ..quadraticBezierTo(0.42, 0.28, 0.16, 0.32)
          ..quadraticBezierTo(-0.12, 0.34, -0.26, 0.18)
          ..quadraticBezierTo(-0.4, 0.04, -0.3, -0.1)
          ..close(),
      ),
      // 위는 곧고 아래가 코 쪽으로 처진 물방울 (조종사 안경).
      LensShape.aviator => mirrored(
        Path()
          ..moveTo(-0.38, -0.14)
          ..quadraticBezierTo(0, -0.24, 0.4, -0.2)
          ..quadraticBezierTo(0.5, 0.08, 0.32, 0.28)
          ..quadraticBezierTo(0.08, 0.44, -0.18, 0.34)
          ..quadraticBezierTo(-0.42, 0.22, -0.38, -0.14)
          ..close(),
      ),
      // 90년대 가는 타원.
      LensShape.slim => Path()..addOval(Rect.fromCenter(center: o, width: 0.84, height: 0.26)),
      LensShape.square =>
        Path()..addRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: o, width: 0.84, height: 0.68),
            const Radius.circular(0.08),
          ),
        ),
      // 꽃잎 여섯 장.
      LensShape.flower => () {
        final p = Path();
        for (var i = 0; i <= 72; i++) {
          final a = i / 72 * 2 * math.pi;
          // 둥근 꽃잎(코사인의 0.5제곱 — 끝은 둥글고 사이는 오목하게).
          final r = 0.22 + 0.15 * math.pow(0.5 + 0.5 * math.cos(6 * a), 0.5);
          final q = o + Offset(math.cos(a) * r, math.sin(a) * r);
          i == 0 ? p.moveTo(q.dx, q.dy) : p.lineTo(q.dx, q.dy);
        }
        return p..close();
      }(),
      LensShape.shield => _shieldPath(),
    };
  }

  /// 두 눈을 한 장으로 덮는 고글 (가운데가 코 위로 살짝 파임).
  Path _shieldPath() => Path()
    ..moveTo(-0.95, -0.2)
    ..quadraticBezierTo(0, -0.34, 0.95, -0.2)
    ..quadraticBezierTo(1.02, 0.18, 0.62, 0.32)
    ..quadraticBezierTo(0.22, 0.38, 0.08, 0.2)
    ..quadraticBezierTo(0, 0.13, -0.08, 0.2)
    ..quadraticBezierTo(-0.22, 0.38, -0.62, 0.32)
    ..quadraticBezierTo(-1.02, 0.18, -0.95, -0.2)
    ..close();

  /// 테를 따라 박은 큐빅 (같은 간격, 빛나는 점).
  void _rim(Path lens, Color stone) {
    for (final m in lens.computeMetrics()) {
      final n = math.max(8, (m.length / 0.13).round());
      for (var i = 0; i < n; i++) {
        final pos = m.getTangentForOffset(m.length * i / n)?.position;
        if (pos == null) continue;
        c.drawCircle(
          pos,
          0.034,
          Paint()
            ..shader = Gradient.radial(pos - const Offset(0.01, 0.01), 0.04, [
              const Color(0xFFFFFFFF),
              stone,
            ]),
        );
        if (i % 3 == 0) _spark(pos, 0.05, const Color(0xFFFFFFFF), _twinkle(i + 31));
      }
    }
  }

  /// [from] 에서 [to] 까지 늘어진 진주 줄 ([ctrl] 쪽으로 처짐).
  void _pearls(Offset from, Offset ctrl, Offset to, Color pearl) {
    const n = 16;
    for (var i = 1; i <= n; i++) {
      final k = i / n;
      final q = from * ((1 - k) * (1 - k)) + ctrl * (2 * (1 - k) * k) + to * (k * k);
      c.drawCircle(
        q,
        0.038,
        Paint()
          ..shader = Gradient.radial(
            q - const Offset(0.012, 0.014),
            0.045,
            [const Color(0xFFFFFFFF), pearl, Color.lerp(pearl, const Color(0xFF000000), 0.18)!],
            const [0, 0.6, 1],
          ),
      );
    }
  }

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
    if (g.region == GlitterRegion.falling) return _falling(g);
    final lips = g.region == GlitterRegion.lips ? _lipsPath() : null;
    if (g.region == GlitterRegion.lips && lips == null) return;
    if (lips != null) {
      c
        ..save()
        ..clipPath(lips);
    }
    final n = (g.amount * (lips != null ? 45 : 70)).round();
    for (var i = 0; i < n; i++) {
      final p = _glitterSpot(g.region);
      // 크기는 로그 분포: 작은 가루가 대부분, 큰 별은 몇 개 (똑같은 별이 줄지으면 싸 보인다 — 조사 C).
      // 오로라 가루는 색이 보이게 한 단계 크게.
      final size =
          (g.holo ? 0.02 : 0.012) * math.exp(math.pow(rnd.nextDouble(), 2.2) * math.log(5)) * s;
      _bitAt(
        p,
        size,
        _colorOf(g, i, p),
        _twinkle(i),
        g.bit,
        star: size > 0.04 * s,
        add: !g.holo || i.isEven,
      );
    }
    if (lips != null) c.restore();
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

  /// 얼굴 둘레로 천천히 떨어지는 가루·하트·별. 알갱이마다 시작 시각이 달라 한꺼번에 깜빡이지 않고,
  /// 떨어지는 동안 나타났다 사라져서 한 바퀴([t] 0→1)가 끊김 없이 되풀이된다.
  void _falling(Glitter g) {
    final big = g.bit != GlitterBit.spark;
    final n = (g.amount * (big ? 40 : 95)).round();
    for (var i = 0; i < n; i++) {
      final x = (rnd.nextDouble() * 2 - 1) * 1.55;
      final y0 = rnd.nextDouble() * 2.9 - 1.7;
      final phase = rnd.nextDouble();
      final local = (t + phase) % 1;
      final fade = math.sin(math.pi * local);
      final sway = math.sin(2 * math.pi * (local + phase)) * 0.06;
      final p = f.mid + f.u * ((x + sway) * s) + f.v * ((y0 + local * 0.8) * s);
      final size = (big ? 0.09 + rnd.nextDouble() * 0.09 : 0.022 + rnd.nextDouble() * 0.05) * s;
      _bitAt(p, size, _colorOf(g, i, p), fade * (0.55 + 0.45 * _twinkle(i)), g.bit);
    }
  }

  /// 알갱이 색: 정해 둔 색을 돌려 쓰거나, [Glitter.holo] 면 자리·시각에 따라 도는 무지갯빛.
  Color _colorOf(Glitter g, int i, Offset p) {
    if (!g.holo) return g.colors[i % g.colors.length];
    final h = (math.sin(i * 3.17) * 0.5 + 0.5 + t + (p.dx + p.dy) / (8 * s)) % 1;
    return _hsv(h * 360, 0.75, 1);
  }

  static Color _hsv(double h, double sat, double val) {
    final c0 = val * sat;
    final x = c0 * (1 - ((h / 60) % 2 - 1).abs());
    final m = val - c0;
    final (r, g, b) = switch (h ~/ 60) {
      0 => (c0, x, 0.0),
      1 => (x, c0, 0.0),
      2 => (0.0, c0, x),
      3 => (0.0, x, c0),
      4 => (x, 0.0, c0),
      _ => (c0, 0.0, x),
    };
    return Color.from(alpha: 1, red: r + m, green: g + m, blue: b + m);
  }

  /// 그림 좌표에 알갱이 하나: 빛은 [_sparkAt], 하트·별은 작은 스티커(밝기 [k]).
  /// [add] false 면 빛을 더하지 않고 그 색 그대로 얹는다 (밝은 피부 위에서도 무지갯빛이 보이게 — 오로라 가루).
  void _bitAt(
    Offset p,
    double r,
    Color color,
    double k,
    GlitterBit bit, {
    bool star = false,
    bool add = true,
  }) {
    switch (bit) {
      case GlitterBit.spark:
        _sparkAt(p, r, color, k, star: star, add: add);
      case GlitterBit.heart:
        c
          ..save()
          ..translate(p.dx, p.dy)
          ..rotate(f.roll);
        final path = _heartPath(r * 2);
        c
          ..drawPath(path, fill(color.withValues(alpha: color.a * k)))
          ..drawCircle(
            Offset(-r * 0.4, -r * 0.3),
            r * 0.16,
            fill(const Color(0xFFFFFFFF).withValues(alpha: 0.7 * k)),
          )
          ..restore();
      case GlitterBit.star:
        c
          ..save()
          ..translate(p.dx, p.dy)
          ..rotate(f.roll);
        _star(Offset.zero, r, color, alpha: k);
        c.restore();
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
      GlitterRegion.eyelids => ell(f.eyelid(left), 0.3, 0.09),
      // 입술 테두리 상자 안 아무 데나 (그리기 전에 입술로 잘라 낸다).
      GlitterRegion.lips => () {
        final b =
            (_lipsPath() ?? (Path()..addOval(Rect.fromCircle(center: f.mouth, radius: s * 0.3))))
                .getBounds();
        return Offset(b.left + rnd.nextDouble() * b.width, b.top + rnd.nextDouble() * b.height);
      }(),
      // 콧등을 가로질러 광대 위로 휘는 띠 (주근깨 자리와 같은 모양).
      GlitterRegion.noseBridge => () {
        final x = n() * 1.05;
        final y = n() * 0.08 + x * x * 0.18;
        return Offset.lerp(f.mid, f.noseTip, 0.42)! + f.u * (x * s) + f.v * (y * s);
      }(),
      GlitterRegion.falling => ell(f.mid, 1.5, 1.6),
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
  void _spark(Offset p, double r, Color color, double k, {bool star = false, bool add = true}) {
    final mode = add ? BlendMode.plus : BlendMode.srcOver;
    final paint = fill(color.withValues(alpha: color.a * k))..blendMode = mode;
    if (star) {
      c.drawCircle(
        p,
        r * 0.9,
        Paint()
          ..blendMode = mode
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
      final thin = stroke(color.withValues(alpha: color.a * k * 0.7), r * 0.06)..blendMode = mode;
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
  void _sparkAt(Offset p, double r, Color color, double k, {bool star = false, bool add = true}) {
    c
      ..save()
      ..translate(p.dx, p.dy)
      ..rotate(f.roll);
    _spark(Offset.zero, r, color, k, star: star, add: add);
    c.restore();
  }
}
