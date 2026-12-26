import 'dart:async';
import 'dart:io' show File;
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:beautychange/features/editor/live/sticker_name.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// 꾸미기: 글자·스티커·프레임 (ADR 0042). 미리보기와 저장이 이 파일의 같은 함수를 부른다.
///
/// 글자·스티커 자리는 원본 사진 기준이라 자르기·돌리기를 따라간다. 뒤집은 사진에서도 글자는 거꾸로 서지 않는다.

const textTool = 'overlay.text';
const stickerTool = 'overlay.sticker';
const frameTool = 'overlay.frame';

/// 사진 위에 손잡이로 만지는 도구.
const Set<String> layerTools = {textTool, stickerTool};

/// 글자·스티커 하나와 어느 도구 것인지.
typedef Placed = ({String tool, DecorLayer layer});

/// 계획에 든 글자·스티커 전부, 아래에서 위 순서.
List<Placed> decorLayersOf(RenderPlan plan) => stacked([
  for (final s in plan.steps)
    if (layerTools.contains(s.tool.id))
      for (final l in DecorLayer.parseAll(s.params['layers'])) (tool: s.tool.id, layer: l),
]);

/// 겹치는 순서대로 (아래에서 위).
List<Placed> stacked(List<Placed> all) {
  // 같은 순서 번호면 계획 순서 그대로 (List.sort 는 순서를 지켜 준다는 약속이 없다).
  final at = {for (final (i, p) in all.indexed) p: i};
  return all..sort((a, b) {
    final z = a.layer.z.compareTo(b.layer.z);
    return z != 0 ? z : at[a]!.compareTo(at[b]!);
  });
}

// ───────────────────────── 프레임 ─────────────────────────

/// 프레임 값: 모양·색·두께(0~1).
typedef Frame = ({String kind, Color color, double size});

/// 계획의 프레임. 없으면 null.
Frame? frameOf(RenderPlan plan) {
  for (final s in plan.steps.toList().reversed) {
    if (s.tool.id != frameTool) continue;
    final kind = s.params['frame'];
    if (kind is! String || kind == 'none') return null;
    return (
      kind: kind,
      color: hexColor(s.params['color']),
      size: (((s.params['size'] as num?) ?? 50) / 100).clamp(0.0, 1.0),
    );
  }
  return null;
}

/// 사진 바깥 여백. 사진을 덮지 않고 종이를 넓힌다 — 얼굴이 프레임에 가리지 않게.
/// 값은 사진 크기([photo]) 기준 길이.
EdgeInsets frameMargin(Frame? f, Size photo) {
  if (f == null) return EdgeInsets.zero;
  final u = photo.shortestSide * (0.5 + f.size);
  return switch (f.kind) {
    'instant' => EdgeInsets.fromLTRB(u * 0.06, u * 0.065, u * 0.06, u * 0.235),
    // 필름 구멍은 긴 쪽을 따라 난다.
    'film' when photo.width >= photo.height => EdgeInsets.symmetric(
      vertical: u * 0.12,
      horizontal: u * 0.03,
    ),
    'film' => EdgeInsets.symmetric(vertical: u * 0.03, horizontal: u * 0.12),
    'stitch' || 'scallop' => EdgeInsets.all(u * 0.08),
    'tape' => EdgeInsets.fromLTRB(u * 0.06, u * 0.085, u * 0.06, u * 0.06),
    'round' => EdgeInsets.all(u * 0.05),
    _ => EdgeInsets.all(u * 0.035),
  };
}

/// 종이([outer]) 안에서 사진이 놓이는 칸. [photo] 는 사진 비율을 아는 크기 (픽셀이든 화면이든).
Rect photoIn(Frame? f, Size photo, Size outer) {
  final m = frameMargin(f, photo);
  final k = outer.width / (photo.width + m.horizontal);
  return Rect.fromLTWH(m.left * k, m.top * k, photo.width * k, photo.height * k);
}

Size framedSize(Frame? f, Size photo) => frameMargin(f, photo).inflateSize(photo);

Color hexColor(Object? v, [Color fallback = const Color(0xFFFFFFFF)]) =>
    v is String && v.length == 7 && v.startsWith('#')
    ? Color(0xFF000000 | (int.tryParse(v.substring(1), radix: 16) ?? 0xFFFFFF))
    : fallback;

/// 이 색 위에 얹을 때 잘 읽히는 색.
Color inkOn(Color c) =>
    c.computeLuminance() > 0.42 ? const Color(0xFF1B1B1F) : const Color(0xFFFFFFFF);

/// 사진 둘레의 종이. 사진 자리는 비워 둔다 — 사진이 덜 그려진 채 저장되는 것을 알아볼 수 있게 (solid_render.dart).
void paintFrameBack(Canvas canvas, Size outer, Rect inner, Frame f) {
  final paper = f.kind == 'film' ? const Color(0xFF121214) : f.color;
  canvas.drawPath(
    Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & outer)
      // 맞닿은 줄이 비치지 않게 반 픽셀 겹친다.
      ..addRect(inner.deflate(0.5)),
    Paint()..color = paper,
  );
}

/// 사진 위에 얹을 테두리 장식. [inner] 는 [photoIn].
void paintFrameFront(Canvas canvas, Size outer, Rect inner, Frame f) {
  final u = inner.shortestSide;
  final dark = Color.lerp(f.color, inkOn(f.color), 0.28)!;
  switch (f.kind) {
    case 'instant':
      // 필름이 종이 안쪽에 눌린 자국.
      canvas.drawRect(
        inner.deflate(u * 0.0015),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = u * 0.003
          ..color = const Color(0x1F000000),
      );
    case 'round':
      canvas.drawPath(
        Path.combine(
          PathOperation.difference,
          Path()..addRect(inner.inflate(u * 0.002)),
          Path()..addRRect(RRect.fromRectAndRadius(inner, Radius.circular(u * 0.07))),
        ),
        Paint()..color = f.color,
      );
    case 'film':
      _filmHoles(canvas, outer, inner);
    case 'stitch':
      _stitch(canvas, outer, inner, dark);
    case 'scallop':
      _scallop(canvas, inner, f.color);
    case 'tape':
      _tape(canvas, inner, f.color);
  }
}

/// 필름 양옆 구멍과 번호. 상표는 쓰지 않는다.
void _filmHoles(Canvas canvas, Size outer, Rect inner) {
  final wide = inner.width >= inner.height;
  final band = wide ? inner.top : inner.left;
  final long = wide ? outer.width : outer.height;
  final hole = Size(band * 0.34, band * 0.46);
  final count = math.max(6, (long / (band * 0.86)).round());
  final step = long / count;
  final light = Paint()..color = const Color(0xFFF3F1EC);
  final far = wide ? outer.height : outer.width;
  for (var i = 0; i < count; i++) {
    final along = step * (i + 0.5);
    for (final across in [band * 0.4, far - band * 0.4]) {
      final r = Rect.fromCenter(
        center: wide ? Offset(along, across) : Offset(across, along),
        width: wide ? hole.width : hole.height,
        height: wide ? hole.height : hole.width,
      );
      canvas.drawRRect(RRect.fromRectAndRadius(r, Radius.circular(band * 0.08)), light);
    }
  }
  final amber = TextStyle(
    fontFamily: BcFont.family,
    fontWeight: FontWeight.w600,
    fontSize: band * 0.17,
    color: const Color(0xFFF0A24A),
    letterSpacing: band * 0.02,
  );
  for (final (i, mark) in ['12', '12A', '13'].indexed) {
    final tp = TextPainter(
      text: TextSpan(text: mark, style: amber),
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.noScaling,
    )..layout();
    canvas.save();
    // 사진과 구멍 사이 가는 틈. 세로 필름은 글자도 필름 방향으로 눕는다.
    if (wide) {
      canvas.translate(long * (0.2 + 0.3 * i), far - band * 0.72 - tp.height / 2);
    } else {
      canvas
        ..translate(band * 0.79 + tp.height / 2, long * (0.2 + 0.3 * i))
        ..rotate(math.pi / 2);
    }
    if (!wide || band * 0.17 < band) tp.paint(canvas, Offset.zero);
    canvas.restore();
    tp.dispose();
  }
}

void _stitch(Canvas canvas, Size outer, Rect inner, Color thread) {
  final line = Rect.fromLTRB(
    inner.left * 0.52,
    inner.top * 0.52,
    outer.width - inner.left * 0.52,
    outer.height - inner.top * 0.52,
  );
  final w = inner.left * 0.11;
  final paint = Paint()
    ..color = thread
    ..strokeWidth = w
    ..strokeCap = StrokeCap.round;
  void run(Offset a, Offset b) {
    final len = (b - a).distance;
    final n = math.max(3, (len / (w * 7)).round());
    final d = (b - a) / n.toDouble();
    for (var i = 0; i < n; i++) {
      canvas.drawLine(a + d * (i + 0.22), a + d * (i + 0.78), paint);
    }
  }

  run(line.topLeft, line.topRight);
  run(line.topRight, line.bottomRight);
  run(line.bottomRight, line.bottomLeft);
  run(line.bottomLeft, line.topLeft);
}

void _scallop(Canvas canvas, Rect inner, Color color) {
  final paint = Paint()..color = color;
  void run(Offset a, Offset b) {
    final len = (b - a).distance;
    final n = math.max(4, (len / (inner.shortestSide * 0.075)).round());
    final step = len / n;
    for (var i = 0; i <= n; i++) {
      canvas.drawCircle(a + (b - a) * (i / n), step * 0.42, paint);
    }
  }

  run(inner.topLeft, inner.topRight);
  run(inner.topRight, inner.bottomRight);
  run(inner.bottomRight, inner.bottomLeft);
  run(inner.bottomLeft, inner.topLeft);
}

void _tape(Canvas canvas, Rect inner, Color paper) {
  final u = inner.shortestSide;
  // 종이가 흰색·크림이면 분홍 테이프, 색 종이면 크림 테이프.
  final pale = HSLColor.fromColor(paper).saturation < 0.45;
  final color = pale ? const Color(0xD9FFC4D3) : const Color(0xDDFBF3DC);
  final (w, h) = (u * 0.34, u * 0.085);
  canvas
    ..save()
    ..translate(inner.center.dx, inner.top)
    ..rotate(-0.045);
  // 톱니 모양으로 찢은 끝.
  final path = Path()..moveTo(-w / 2, -h / 2);
  const teeth = 6;
  path.lineTo(w / 2, -h / 2);
  for (var i = 1; i <= teeth; i++) {
    path.lineTo(w / 2 + (i.isOdd ? -h * 0.09 : 0), -h / 2 + h * i / teeth);
  }
  path.lineTo(-w / 2, h / 2);
  for (var i = 1; i <= teeth; i++) {
    path.lineTo(-w / 2 + (i.isOdd ? h * 0.09 : 0), h / 2 - h * i / teeth);
  }
  path.close();
  canvas
    ..drawPath(
      path.shift(Offset(0, h * 0.06)),
      Paint()
        ..color = const Color(0x26000000)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, h * 0.06),
    )
    ..drawPath(path, Paint()..color = color)
    ..clipPath(path);
  final stripe = Paint()
    ..color = const Color(0x40FFFFFF)
    ..strokeWidth = h * 0.16;
  for (var x = -w; x < w; x += h * 0.55) {
    canvas.drawLine(Offset(x, h), Offset(x + h * 1.2, -h), stripe);
  }
  canvas.restore();
}

// ───────────────────────── 자리 ─────────────────────────

/// 원본 사진 기준 자리를 지금 보이는 칸으로 옮기는 계산 (그리기·손잡이 공통).
@immutable
class DecorSpace {
  const new({
    required this.recipe,
    required this.baseW,
    required this.baseH,
    required this.outer,
    this.frame,
  });

  final LiveRecipe recipe;
  final int baseW;
  final int baseH;

  /// 프레임까지 넣은 전체 칸.
  final Size outer;
  final Frame? frame;

  Size get _photo {
    final o = recipe.outputSize(baseW, baseH);
    return Size(o.w.toDouble(), o.h.toDouble());
  }

  /// 사진이 놓인 칸.
  Rect get inner => photoIn(frame, _photo, outer);

  double get _long => math.max(baseW, baseH).toDouble();

  Offset toOut(double x, double y) {
    final r = inner;
    return recipe.baseToOut(baseW, baseH, r.size, x, y) + r.topLeft;
  }

  Offset toBase(Offset p) {
    final r = inner;
    return recipe.outToBase(baseW, baseH, r.size, p - r.topLeft);
  }

  /// 원본 긴 변이 화면에서 차지하는 길이.
  double get unit {
    final a = toOut(0.5, 0.5);
    final b = toOut(0.5 + _long * 0.01 / baseW, 0.5);
    return (b - a).distance * 100;
  }

  bool get _mirrored => recipe.flipH != recipe.flipV;

  /// 원본 기준 기울기 → 화면 기울기. 뒤집은 사진이면 기운 쪽만 바뀐다 (글자가 거꾸로 서지 않는다).
  double angleOut(double turn) => (_mirrored ? -turn : turn) + recipe.angle * math.pi / 180;

  /// [angleOut] 의 거꾸로.
  double angleBase(double out) {
    final a = out - recipe.angle * math.pi / 180;
    return _mirrored ? -a : a;
  }

  /// 얹은 것 하나의 화면 칸.
  LayerBox boxOf(DecorLayer l) {
    final s = l.size * unit;
    final natural = naturalSize(l);
    return LayerBox(
      center: toOut(l.x, l.y),
      size: l.sticker != null ? natural * (s / natural.longestSide) : natural * (s / _DecorText.em),
      angle: angleOut(l.turn),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is DecorSpace &&
      other.outer == outer &&
      other.frame == frame &&
      other.baseW == baseW &&
      other.baseH == baseH &&
      other.recipe.angle == recipe.angle &&
      other.recipe.flipH == recipe.flipH &&
      other.recipe.flipV == recipe.flipV &&
      other.recipe.cropAspect == recipe.cropAspect &&
      CropRect.tryParse(other.recipe.cropRect) == CropRect.tryParse(recipe.cropRect);

  @override
  int get hashCode => Object.hash(outer, frame, baseW, baseH, recipe.angle);
}

/// 기울어진 네모.
@immutable
class LayerBox {
  const new({required this.center, required this.size, required this.angle});

  final Offset center;
  final Size size;
  final double angle;

  /// 화면 자리 → 상자 안 자리 (가운데가 0).
  Offset local(Offset p) => _turn(p - center, -angle);

  /// 상자 안 자리 → 화면 자리.
  Offset global(Offset p) => center + _turn(p, angle);

  static Offset _turn(Offset v, double a) =>
      Offset(v.dx * math.cos(a) - v.dy * math.sin(a), v.dx * math.sin(a) + v.dy * math.cos(a));

  /// 손가락이 닿았나. 작은 것도 [reach] 안이면 잡힌다.
  bool hit(Offset p, {double reach = BcSize.touchTarget / 2}) {
    final q = local(p);
    return q.dx.abs() <= math.max(size.width / 2, reach) &&
        q.dy.abs() <= math.max(size.height / 2, reach);
  }
}

/// 크기 배수를 곱하기 전 크기: 글자는 글자 크기 [_DecorText.em] 일 때, 스티커는 그림 픽셀.
Size naturalSize(DecorLayer l) {
  if (l.sticker case final id?) {
    final s = StickerDef.byId(id);
    return s == null
        ? MySticker.sizeOf(id) ?? const Size(1, 1)
        : Size(s.width.toDouble(), s.height.toDouble());
  }
  return _DecorText.of(l).size;
}

// ───────────────────────── 글자 ─────────────────────────

/// 글자 한 덩이를 늘 같은 크기([em])로 놓아 두고, 그릴 때만 키우고 줄인다 →
/// 줄바꿈이 화면 크기와 상관없이 같아 미리보기와 저장이 어긋나지 않는다.
class _DecorText {
  new _(this.layer) {
    final f = DecorFont.byId(layer.font);
    _font = f;
    _fill = _painter(Paint()..color = _ink);
    _fill.layout(maxWidth: em * 13);
    final pad = switch (layer.style) {
      DecorStyle.box => const Offset(em * 0.3, em * 0.16),
      DecorStyle.strip => const Offset(em * 0.26, em * 0.1),
      DecorStyle.bubble => const Offset(em * 0.5, em * 0.28),
      _ => Offset.zero,
    };
    _pad = pad;
    size = Size(
      _fill.width + pad.dx * 2,
      _fill.height + pad.dy * 2 + (layer.style == DecorStyle.bubble ? _tail : 0),
    );
  }

  /// 기억해 둔 것을 준다. 글자·글꼴·색·모양이 같으면 다시 놓지 않는다 (끄는 동안 화면마다 부른다).
  factory of(DecorLayer l) {
    final key = (l.text, l.font, l.color, l.style, l.align);
    final hit = _cache.remove(key);
    if (hit != null) return _cache[key] = hit;
    if (_cache.length >= 48) _cache.remove(_cache.keys.first)?._dispose();
    return _cache[key] = _DecorText._(l);
  }

  static const double em = 100;

  /// 말풍선 꼬리 길이.
  static const double _tail = em * 0.3;
  static final _cache = <Object, _DecorText>{};

  final DecorLayer layer;
  late final DecorFont _font;
  late final TextPainter _fill;
  late final Offset _pad;
  late final Size size;

  Color get _color => hexColor(layer.color);

  /// 글자 색: 바탕이면 바탕 위에서 읽히는 색, 빛이면 흰빛이 도는 색, 나머지는 고른 색.
  Color get _ink => switch (layer.style) {
    DecorStyle.box || DecorStyle.strip || DecorStyle.bubble => inkOn(_color),
    DecorStyle.glow => Color.lerp(_color, const Color(0xFFFFFFFF), 0.78)!,
    _ => _color,
  };

  TextPainter _painter(Paint paint, {List<Shadow>? shadows}) => TextPainter(
    text: TextSpan(
      text: layer.text,
      style: TextStyle(
        fontFamily: _font.family,
        // 글꼴에 없는 글자는 앱 글꼴로 (빈 네모가 나오지 않게).
        fontFamilyFallback: const [BcFont.family],
        fontWeight: FontWeight.values.firstWhere((w) => w.value == _font.weight),
        fontVariations: [FontVariation.weight(_font.weight.toDouble())],
        fontSize: em * _font.scale,
        height: 1.25 / _font.scale,
        leadingDistribution: TextLeadingDistribution.even,
        foreground: paint,
        shadows: shadows,
      ),
    ),
    textAlign: switch (layer.align) {
      DecorAlign.left => TextAlign.left,
      DecorAlign.center => TextAlign.center,
      DecorAlign.right => TextAlign.right,
    },
    textDirection: TextDirection.ltr,
    // 기기 글자 크기 설정이 사진에 끼어들지 않게.
    textScaler: TextScaler.noScaling,
    textWidthBasis: TextWidthBasis.longestLine,
  );

  void _dispose() => _fill.dispose();

  void _extra(Canvas canvas, Paint paint, {List<Shadow>? shadows}) {
    _painter(paint, shadows: shadows)
      ..layout(maxWidth: em * 13)
      ..paint(canvas, _pad)
      ..dispose();
  }

  /// 왼쪽 위가 (0, 0).
  void paint(Canvas canvas) {
    switch (layer.style) {
      case DecorStyle.plain:
        break;
      case DecorStyle.shadow:
        _extra(
          canvas,
          Paint()..color = _ink,
          shadows: const [
            Shadow(color: Color(0x73000000), blurRadius: em * 0.12, offset: Offset(0, em * 0.03)),
          ],
        );
      case DecorStyle.outline:
        _extra(
          canvas,
          Paint()
            ..color = inkOn(_color)
            ..style = PaintingStyle.stroke
            ..strokeWidth = em * 0.15
            ..strokeJoin = StrokeJoin.round,
        );
      case DecorStyle.glow:
        _extra(
          canvas,
          Paint()..color = _ink,
          shadows: [
            for (final (blur, a) in [(0.08, 0.95), (0.22, 0.8), (0.5, 0.6)])
              Shadow(
                color: _color.withValues(alpha: a),
                blurRadius: em * blur,
              ),
          ],
        );
      case DecorStyle.box:
        _box(canvas, em * 0.24);
      case DecorStyle.strip:
        _box(canvas, 0);
      case DecorStyle.bubble:
        _bubble(canvas);
    }
    _fill.paint(canvas, _pad);
  }

  /// 한 덩이 둥근 바탕에 왼쪽 아래 꼬리.
  void _bubble(Canvas canvas) {
    final body = Offset.zero & Size(size.width, size.height - _tail);
    final r = Radius.circular(math.min(body.height / 2, em * 0.62));
    final x = math.max(r.x * 0.7, body.width * 0.18);
    final path = Path.combine(
      PathOperation.union,
      Path()..addRRect(RRect.fromRectAndRadius(body, r)),
      Path()
        ..moveTo(x, body.bottom - em * 0.2)
        ..quadraticBezierTo(x + em * 0.02, body.bottom + _tail * 0.7, x - em * 0.16, size.height)
        ..quadraticBezierTo(
          x + em * 0.24,
          body.bottom + _tail * 0.75,
          x + em * 0.42,
          body.bottom - em * 0.1,
        )
        ..close(),
    );
    canvas.drawPath(path, Paint()..color = _color);
  }

  /// 줄마다 글자 길이만큼 바탕을 깔고 하나로 잇는다. 길이가 엇비슷한 줄은 한 덩이로 —
  /// 몇 픽셀 차이로 계단이 지면 지저분하다.
  void _box(Canvas canvas, double radius) {
    final lines = <Rect>[];
    var top = 0.0;
    for (final m in _fill.computeLineMetrics()) {
      final r = Rect.fromLTWH(m.left, top, m.width, m.height);
      top += m.height;
      if (m.width <= 0) continue;
      final last = lines.lastOrNull;
      if (last != null &&
          last.bottom == r.top &&
          (last.left - r.left).abs() < em * 0.4 &&
          (last.right - r.right).abs() < em * 0.4) {
        lines.last = last.expandToInclude(r);
      } else {
        lines.add(r);
      }
    }
    var path = Path();
    for (final r in lines) {
      final box = Rect.fromLTRB(r.left, r.top, r.right + _pad.dx * 2, r.bottom + _pad.dy * 2);
      path = Path.combine(
        PathOperation.union,
        path,
        Path()..addRRect(RRect.fromRectAndRadius(box, Radius.circular(radius))),
      );
    }
    canvas.drawPath(path, Paint()..color = _color);
  }
}

/// 글자 한 덩이를 [area] 안에 꽉 차게 그린다 (느낌 고르는 칸).
void paintTextIn(Canvas canvas, Rect area, DecorLayer layer) {
  final text = _DecorText.of(layer);
  final fit = applyBoxFit(BoxFit.contain, text.size, area.size).destination;
  final at = Alignment.center.inscribe(fit, area);
  canvas
    ..save()
    ..translate(at.left, at.top)
    ..scale(fit.width / text.size.width);
  text.paint(canvas);
  canvas.restore();
}

// ───────────────────────── 스티커 ─────────────────────────

/// 스티커 그림을 한 번만 풀어 둔다. 미리보기와 저장이 같은 그림을 쓴다.
class StickerImages {
  final _ready = <String, ui.Image>{};
  final _loading = <String, Future<ui.Image?>>{};

  /// 내 스티커 그림이 있는 자리 (앱이 켜질 때 정한다).
  Future<File> Function(String id)? mine;

  ui.Image? operator [](String id) => _ready[id];

  /// [layers] 에 쓰인 그림을 다 푼다. 새로 푼 게 있으면 true.
  Future<bool> load(Iterable<Placed> layers, {AssetBundle? bundle}) async {
    final need = {
      for (final p in layers)
        if (p.layer.sticker case final id? when !_ready.containsKey(id)) id,
    };
    if (need.isEmpty) return false;
    await Future.wait([for (final id in need) _one(id, bundle ?? rootBundle)]);
    return need.any(_ready.containsKey);
  }

  Future<ui.Image?> _one(String id, AssetBundle bundle) => _loading.putIfAbsent(id, () async {
    try {
      final Uint8List bytes;
      if (StickerDef.byId(id) case final def?) {
        bytes = (await bundle.load(def.asset)).buffer.asUint8List();
      } else if (MySticker.isMine(id) && mine != null) {
        bytes = await (await mine!(id)).readAsBytes();
      } else {
        return null;
      }
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      final codec = await ui.instantiateImageCodecFromBuffer(buffer);
      final image = (await codec.getNextFrame()).image;
      codec.dispose();
      return _ready[id] = image;
    } on Object {
      unawaited(_loading.remove(id)); // 다음에 다시 풀어 본다.
      return null;
    }
  });
}

final stickerImages = StickerImages();

// ───────────────────────── 그리기 ─────────────────────────

/// 글자·스티커를 아래부터 차례로 그린다. 프레임 여백 위에도 그려진다.
void paintDecor(Canvas canvas, DecorSpace space, List<Placed> layers, {StickerImages? images}) {
  if (layers.isEmpty) return;
  canvas
    ..save()
    ..clipRect(Offset.zero & space.outer);
  for (final (tool: _, :layer) in layers) {
    final box = space.boxOf(layer);
    if (box.size.isEmpty || !box.size.isFinite) continue;
    canvas
      ..save()
      ..translate(box.center.dx, box.center.dy)
      ..rotate(box.angle);
    final area = Rect.fromCenter(
      center: Offset.zero,
      width: box.size.width,
      height: box.size.height,
    );
    final fade = layer.opacity < 100;
    if (fade) {
      canvas.saveLayer(
        area.inflate(area.shortestSide * 0.8),
        Paint()..color = Color.fromRGBO(0, 0, 0, layer.opacity / 100),
      );
    }
    if (layer.sticker case final id?) {
      if ((images ?? stickerImages)[id] case final image?) {
        final tint = StickerDef.byId(id)?.tint ?? false;
        if (layer.flip) canvas.scale(-1, 1);
        canvas.drawImageRect(
          image,
          Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
          area,
          Paint()
            ..filterQuality = FilterQuality.medium
            ..colorFilter = tint ? ColorFilter.mode(hexColor(layer.color), BlendMode.srcIn) : null,
        );
      }
    } else {
      final text = _DecorText.of(layer);
      final k = box.size.width / text.size.width;
      canvas
        ..translate(area.left, area.top)
        ..scale(k);
      text.paint(canvas);
    }
    if (fade) canvas.restore();
    canvas.restore();
  }
  canvas.restore();
}
