import 'dart:math' as math;

import 'package:edit_core/src/gen/decor.g.dart';
import 'package:meta/meta.dart';

/// 꾸미기 글꼴 하나. 원본은 ssot/decor.yaml, 인스턴스는 생성 코드가 만든다.
@immutable
class DecorFont {
  const new({
    required this.id,
    required this.family,
    required this.weight,
    required this.scale,
    required this.label,
  });

  final String id;
  final String family;
  final int weight;

  /// 글꼴마다 다른 눈 크기를 맞추는 배수.
  final double scale;

  /// ARB 키.
  final String label;

  static DecorFont byId(String? id) =>
      builtInDecorFonts.firstWhere((f) => f.id == id, orElse: () => builtInDecorFonts.first);
}

/// 스티커 묶음 (고르는 판의 탭).
@immutable
class StickerGroup {
  const new({required this.id, required this.label, required this.tint});

  final String id;

  /// ARB 키.
  final String label;

  /// 흰 그림이라 고른 색을 입힌다 (낙서).
  final bool tint;
}

/// 스티커 그림 하나. 크기는 그림 파일 픽셀.
@immutable
class StickerDef {
  const new({required this.id, required this.group, required this.width, required this.height});

  final String id;
  final String group;
  final int width;
  final int height;

  bool get tint => builtInStickerGroups.any((g) => g.id == group && g.tint);

  String get asset => 'assets/stickers/$id.webp';

  static final Map<String, StickerDef> _byId = {for (final s in builtInStickers) s.id: s};
  static StickerDef? byId(String? id) => _byId[id];
}

/// 글자 모양. 테두리·바탕의 두 번째 색은 고른 색에서 저절로 정한다 (글자가 늘 읽히게).
enum DecorStyle { plain, shadow, outline, box, glow, strip, bubble }

enum DecorAlign { left, center, right }

/// 글자 느낌: 글꼴·모양·색·맞춤·크기·자리 한 벌. 원본은 ssot/decor.yaml `looks`.
/// 저장된 작업에는 풀어 놓은 값만 남는다 → 목록이 바뀌어도 옛 글자는 그대로다.
@immutable
class TextLook {
  const new({
    required this.id,
    required this.label,
    required this.font,
    required this.style,
    required this.color,
    required this.align,
    required this.size,
    required this.x,
    required this.y,
    this.turn = 0,
  });

  final String id;

  /// ARB 키.
  final String label;
  final String font;
  final DecorStyle style;
  final String color;
  final DecorAlign align;

  /// 글자 크기 (보이는 사진 짧은 변 대비).
  final double size;

  /// 처음 놓이는 자리 (보이는 사진 0~1).
  final double x;
  final double y;

  /// 기울기 (도, 시계 방향).
  final int turn;

  /// [l] 이 이 느낌 그대로인가 (글꼴·모양·색 — 자리·크기·맞춤은 옮기고 키워도 같은 느낌이다).
  bool matches(DecorLayer l) =>
      l.text != null && l.font == font && l.style == style && l.color == color;

  static TextLook? of(DecorLayer? l) =>
      l == null ? null : builtInTextLooks.where((k) => k.matches(l)).firstOrNull;

  DecorLayer dress(DecorLayer l) =>
      l.copyWith(font: font, style: style, color: color, align: align);
}

/// 사진 위에 얹는 것 하나 (글자 또는 스티커, ADR 0042).
///
/// 자리·크기·기울기는 **원본 사진 기준**이라 나중에 자르거나 돌려도 같은 곳에 붙어 있다.
@immutable
class DecorLayer {
  const new({
    required this.n,
    required this.x,
    required this.y,
    required this.size,
    this.turn = 0,
    this.opacity = 100,
    this.z = 0,
    this.color = '#FFFFFF',
    this.text,
    this.font = 'basic',
    this.style = DecorStyle.plain,
    this.align = DecorAlign.center,
    this.sticker,
    this.flip = false,
  });

  /// 번호 (같은 도구 안에서 겹치지 않는다).
  final int n;

  /// 가운데 자리 (원본 0~1). 틀 여백에 놓으면 0~1 을 조금 벗어난다.
  final double x;
  final double y;

  /// 글자 = 글자 크기, 스티커 = 긴 변. 원본 긴 변 대비.
  final double size;

  /// 기울기 (라디안, 시계 방향).
  final double turn;

  /// 0~100.
  final int opacity;

  /// 겹치는 순서. 글자와 스티커를 함께 센다 (큰 것이 위).
  final int z;

  /// `#RRGGBB`. 색을 입히는 스티커(낙서)도 이 색.
  final String color;

  final String? text;
  final String font;
  final DecorStyle style;
  final DecorAlign align;

  final String? sticker;
  final bool flip;

  static const maxLayers = 40;
  static const maxText = 200;
  static const minSize = 0.012;
  static const maxSize = 1.6;

  DecorLayer copyWith({
    int? n,
    double? x,
    double? y,
    double? size,
    double? turn,
    int? opacity,
    int? z,
    String? color,
    String? text,
    String? font,
    DecorStyle? style,
    DecorAlign? align,
    bool? flip,
  }) => DecorLayer(
    n: n ?? this.n,
    x: x ?? this.x,
    y: y ?? this.y,
    size: size ?? this.size,
    turn: turn ?? this.turn,
    opacity: opacity ?? this.opacity,
    z: z ?? this.z,
    color: color ?? this.color,
    text: text ?? this.text,
    font: font ?? this.font,
    style: style ?? this.style,
    align: align ?? this.align,
    sticker: sticker,
    flip: flip ?? this.flip,
  );

  Map<String, Object?> toJson() {
    double cut(double v) => (v * 100000).round() / 100000;
    return {
      'n': n,
      'x': cut(x),
      'y': cut(y),
      's': cut(size),
      'r': cut(turn),
      'o': opacity,
      'z': z,
      'c': color,
      if (text != null) ...{'t': text, 'f': font, 'st': style.name, 'al': align.name},
      if (sticker != null) ...{'k': sticker, if (flip) 'fl': true},
    };
  }

  /// 그릴 수 없는 값(글자도 스티커도 아님, 빈 글자, 숫자 아님)이면 null. 범위를 벗어난 값은 안으로 맞춘다.
  static DecorLayer? parse(Object? v) {
    if (v is! Map) return null;
    double? at(String k) => switch (v[k]) {
      final num a when a.isFinite => a.toDouble(),
      _ => null,
    };
    final (x, y, s) = (at('x'), at('y'), at('s'));
    if (x == null || y == null || s == null) return null;
    final sticker = v['k'];
    final raw = v['t'];
    final text = raw is String ? _cut(raw) : null;
    if (sticker is! String && (text == null || text.trim().isEmpty)) return null;
    T pick<T extends Enum>(List<T> all, Object? name, T fallback) =>
        all.firstWhere((e) => e.name == name, orElse: () => fallback);
    final color = v['c'];
    return DecorLayer(
      n: (at('n') ?? 0).round(),
      x: x.clamp(-0.6, 1.6),
      y: y.clamp(-0.6, 1.6),
      size: s.clamp(minSize, maxSize),
      turn: (at('r') ?? 0) % (2 * math.pi),
      opacity: (at('o') ?? 100).round().clamp(5, 100),
      z: (at('z') ?? 0).round(),
      color: color is String && _hex.hasMatch(color) ? color.toUpperCase() : '#FFFFFF',
      text: sticker is String ? null : text,
      font: v['f'] is String ? v['f']! as String : 'basic',
      style: pick(DecorStyle.values, v['st'], DecorStyle.plain),
      align: pick(DecorAlign.values, v['al'], DecorAlign.center),
      sticker: sticker is String ? sticker : null,
      flip: v['fl'] == true,
    );
  }

  static List<DecorLayer> parseAll(Object? v) => [
    if (v is List)
      for (final e in v.take(maxLayers)) ?parse(e),
  ];

  static List<Object?> normalize(Object? v) => [for (final l in parseAll(v)) l.toJson()];

  /// 이모지(두 칸짜리 글자) 가운데를 자르지 않게.
  static String _cut(String s) {
    if (s.length <= maxText) return s;
    final half = s.codeUnitAt(maxText - 1) & 0xFC00 == 0xD800;
    return s.substring(0, half ? maxText - 1 : maxText);
  }

  static final _hex = RegExp(r'^#[0-9A-Fa-f]{6}$');

  @override
  bool operator ==(Object other) =>
      other is DecorLayer &&
      other.n == n &&
      other.x == x &&
      other.y == y &&
      other.size == size &&
      other.turn == turn &&
      other.opacity == opacity &&
      other.z == z &&
      other.color == color &&
      other.text == text &&
      other.font == font &&
      other.style == style &&
      other.align == align &&
      other.sticker == sticker &&
      other.flip == flip;

  @override
  int get hashCode =>
      Object.hash(n, x, y, size, turn, opacity, z, color, text, font, style, align, sticker, flip);
}
