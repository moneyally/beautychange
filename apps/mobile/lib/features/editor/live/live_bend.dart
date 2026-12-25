import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:edit_core/edit_core.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// 원본을 펴는 두 가지 (ADR 0050): 다리 길이(가로 띠만 세로로 늘리기) → 원근(기운 사진 세우기).
/// 돌리기·자르기보다 앞. 자리는 전부 원본 0~1 ↔ 편 그림 0~1.
///
/// 그림을 새로 굽지 않고 그릴 때 바로 편다([drawBent]) — 얼굴·붓·스티커 자리는 [forward]·[back] 이 같은 식으로 따라간다.
@immutable
class Bend {
  const new({
    this.top = 0,
    this.bottom = 0,
    this.stretch = 0,
    this.vertical = 0,
    this.horizontal = 0,
  });

  factory of({Map<String, Object?>? legs, Map<String, Object?>? perspective}) {
    double unit(Map<String, Object?>? m, String k, double by) => ((m?[k] as num?) ?? 0) / by;
    final (a, b) = legsBand(legs?['band']);
    final s = unit(legs, 'amount', 100).clamp(0.0, 1.0) * legsMax;
    return Bend(
      top: s == 0 ? 0 : a,
      bottom: s == 0 ? 0 : b,
      stretch: s,
      vertical: unit(perspective, 'vertical', 50).clamp(-1.0, 1.0),
      horizontal: unit(perspective, 'horizontal', 50).clamp(-1.0, 1.0),
    );
  }

  static const none = Bend();

  /// 다리 길이 막대 100 = 띠가 이만큼 더 길어진다. 더 늘리면 신발·바닥이 티 난다.
  static const legsMax = 0.4;

  /// 띠 처음 자리 (몸 어림이 없을 때): 골반쯤 ~ 발목쯤.
  static const legsStart = (0.52, 0.92);

  /// 띠가 이보다 얇아지지 않는다.
  static const minBand = 0.08;

  /// 원근 막대 끝에서 가까운 변과 먼 변의 차이.
  static const tiltMax = 0.6;

  /// 늘릴 띠의 위·아래 (원본 0~1).
  final double top;
  final double bottom;
  final double stretch;

  /// -1~1. 세로 + = 위쪽을 넓게 (올려다본 사진 세우기), 가로 + = 왼쪽을 넓게.
  final double vertical;
  final double horizontal;

  bool get stretches => stretch > 0 && bottom > top;
  bool get tilts => vertical != 0 || horizontal != 0;
  bool get isNone => !stretches && !tilts;

  /// 띠 안에서 늘어나는 정도가 서서히 커졌다 작아지는 폭 (띠 높이 대비) — 경계에 꺾인 자국이 안 보이게.
  static const _ease = 0.2;

  /// ∫ 무게 (0~y). 무게 = 띠 안 1, 양 끝 [_ease] 만큼 0→1.
  double _area(double y) {
    final h = bottom - top;
    final e = h * _ease;
    final t = (y - top).clamp(0.0, h);
    if (t <= e) return t * t / (2 * e);
    if (t <= h - e) return e / 2 + (t - e);
    final r = h - t;
    return h - e - r * r / (2 * e);
  }

  /// 늘린 뒤 세로가 원래의 몇 배.
  double get grow => stretches ? 1 + stretch * _area(1) : 1;

  double _down(double y) => stretches ? (y + stretch * _area(y)) / grow : y;

  double _up(double v) {
    if (!stretches) return v;
    // 늘 커지는 함수라 반씩 좁힌다 (사진 밖 자리는 띠 밖이라 그대로 옮긴 것).
    final to = v * grow;
    if (to <= 0) return to;
    if (v >= 1) return to - stretch * _area(1);
    var (lo, hi) = (0.0, 1.0);
    for (var i = 0; i < 40; i++) {
      final m = (lo + hi) / 2;
      m + stretch * _area(m) < to ? lo = m : hi = m;
    }
    return (lo + hi) / 2;
  }

  double get _a => horizontal * tiltMax;
  double get _b => vertical * tiltMax;

  /// 기울인 뒤에도 빈 구석이 안 보이게 키우는 배율.
  double get _cover => 1 + (_a.abs() + _b.abs()) / 2;

  /// 원본 0~1 → 편 그림 0~1 (사진 밖으로 나갈 수 있다).
  Offset forward(double x, double y) {
    final v = _down(y);
    if (!tilts) return Offset(x, v);
    final (u, w) = (x - 0.5, v - 0.5);
    final d = 1 + _a * u + _b * w;
    return Offset(u / d * _cover + 0.5, w / d * _cover + 0.5);
  }

  /// [forward] 의 거꾸로.
  Offset back(double x, double y) {
    if (!tilts) return Offset(x, _up(y));
    final (p, q) = ((x - 0.5) / _cover, (y - 0.5) / _cover);
    // p = u/d, q = w/d, d = 1 + a·u + b·w → d = 1 / (1 - a·p - b·q)
    final d = 1 / math.max(1 - _a * p - _b * q, 1e-6);
    return Offset(p * d + 0.5, _up(q * d + 0.5));
  }

  /// [dst] 안에 그린 것을 기울이는 변환 ([dst] 가운데가 원점이 아니어도 된다).
  Float64List tiltMatrix(Rect dst) {
    final c = dst.center;
    final s = _cover;
    final a = _a / dst.width;
    final b = _b / dst.height;
    // T(c) · P · T(-c). P: (X, Y) → (sX, sY) / (1 + aX + bY)
    final k = 1 - a * c.dx - b * c.dy;
    return Float64List.fromList([
      s + c.dx * a, c.dy * a, 0, a, //
      c.dx * b, s + c.dy * b, 0, b, //
      0, 0, 1, 0, //
      -s * c.dx + c.dx * k, -s * c.dy + c.dy * k, 0, k, //
    ]);
  }

  @override
  bool operator ==(Object other) =>
      other is Bend &&
      other.top == top &&
      other.bottom == bottom &&
      other.stretch == stretch &&
      other.vertical == vertical &&
      other.horizontal == horizontal;

  @override
  int get hashCode => Object.hash(top, bottom, stretch, vertical, horizontal);
}

/// 저장된 띠 값(`{x, y, w, h}`) → 위·아래. 없거나 틀리면 처음 자리.
(double, double) legsBand(Object? value) {
  final r = value == null ? null : CropRect.tryParse(value);
  if (r == null) return Bend.legsStart;
  final top = r.y.clamp(0.0, 1.0 - Bend.minBand);
  return (top, (r.y + r.h).clamp(top + Bend.minBand, 1.0));
}

/// 위·아래 → 저장할 띠 값.
Map<String, Object?> legsBandValue(double top, double bottom) =>
    CropRect.clamped(0, top, 1, math.max(bottom - top, Bend.minBand)).toJson();

/// 원본 그림 [image] 를 [bend] 대로 펴서 [dst] 칸에 그린다 (미리보기·저장 공통).
void drawBent(Canvas canvas, ui.Image image, Rect dst, Paint paint, Bend bend) {
  final src = Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble());
  if (bend.isNone) {
    canvas.drawImageRect(image, src, dst, paint);
    return;
  }
  canvas.save();
  if (bend.tilts) canvas.transform(bend.tiltMatrix(dst));
  if (!bend.stretches) {
    canvas
      ..drawImageRect(image, src, dst, paint)
      ..restore();
    return;
  }
  // 띠를 여러 줄로 나눈 그물 하나로 그린다 (조각 그림을 이어 붙이면 이음새에 가는 줄이 보인다).
  final rows = <double>[
    0,
    for (var i = 0; i <= _bands; i++) bend.top + (bend.bottom - bend.top) * i / _bands,
    1,
  ];
  final at = <Offset>[];
  final from = <Offset>[];
  for (final y in rows) {
    final v = dst.top + bend._down(y) * dst.height;
    at
      ..add(Offset(dst.left, v))
      ..add(Offset(dst.right, v));
    from
      ..add(Offset(0, y * src.height))
      ..add(Offset(src.width, y * src.height));
  }
  final mesh = ui.Vertices(ui.VertexMode.triangleStrip, at, textureCoordinates: from);
  // 진하기·색 거르개는 층에 맡긴다 (그물 그리기는 그림판마다 이 둘을 다르게 다룬다).
  canvas
    ..saveLayer(dst, paint)
    ..drawVertices(
      mesh,
      BlendMode.srcOver,
      Paint()
        ..shader = ui.ImageShader(
          image,
          TileMode.clamp,
          TileMode.clamp,
          Matrix4.identity().storage,
          filterQuality: FilterQuality.medium,
        ),
    )
    ..restore()
    ..restore();
  mesh.dispose();
}

const _bands = 24;
