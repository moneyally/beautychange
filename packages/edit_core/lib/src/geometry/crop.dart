import 'dart:math' as math;

import 'package:meta/meta.dart';

/// 자를 영역의 한 변 최소 길이 (그림 대비). 손가락으로 줄이다 사라지지 않게.
const minCropSide = 0.05;

/// 자르기 영역. 돌리기·뒤집기를 마친 그림 기준 0~1 (왼쪽 위가 0,0).
///
/// 저장 값(`edit.crop` 의 `rect`)은 `{x, y, w, h}` 지도이고, 그릴 때 [resolveCrop] 이 비율까지 맞춰
/// 이 값을 만든다. 미리보기·저장·네이티브 엔진이 모두 이 계산 하나를 쓴다 (ADR 0016).
@immutable
class CropRect {
  const new(this.x, this.y, this.w, this.h);

  /// 그림 안으로 넣고 최소 크기를 지키고 소수 넷째 자리로 맞춘다 (같은 영역 = 같은 해시).
  factory clamped(double x, double y, double w, double h) {
    final cw = _round(w.isFinite ? w.clamp(minCropSide, 1.0) : 1.0);
    final ch = _round(h.isFinite ? h.clamp(minCropSide, 1.0) : 1.0);
    final cx = _round(x.isFinite ? x.clamp(0.0, 1.0 - cw) : 0.0);
    final cy = _round(y.isFinite ? y.clamp(0.0, 1.0 - ch) : 0.0);
    return CropRect(cx, cy, cw, ch);
  }

  static const full = CropRect(0, 0, 1, 1);

  final double x;
  final double y;
  final double w;
  final double h;

  bool get isFull => x == 0 && y == 0 && w == 1 && h == 1;

  /// 잘린 결과 픽셀 크기. [width]·[height] 는 돌린 뒤 그림 크기.
  ({int w, int h}) pixelSize(int width, int height) =>
      (w: math.max(1, (width * w).round()), h: math.max(1, (height * h).round()));

  Map<String, Object?> toJson() => {'x': x, 'y': y, 'w': w, 'h': h};

  /// 저장 값에서 읽는다. 모양이 틀리면 null.
  static CropRect? tryParse(Object? value) {
    if (value is! Map) return null;
    final x = value['x'];
    final y = value['y'];
    final w = value['w'];
    final h = value['h'];
    if (x is! num || y is! num || w is! num || h is! num) return null;
    return CropRect.clamped(x.toDouble(), y.toDouble(), w.toDouble(), h.toDouble());
  }

  static double _round(double v) => (v * 10000).roundToDouble() / 10000;

  @override
  bool operator ==(Object other) =>
      other is CropRect && other.x == x && other.y == y && other.w == w && other.h == h;

  @override
  int get hashCode => Object.hash(x, y, w, h);

  @override
  String toString() => 'CropRect($x, $y, $w, $h)';
}

/// 비율 선택지 → 가로/세로. 자유(`free`)·모르는 값이면 null.
///
/// `rW_H` 는 이름 그대로 W:H. `id_photo` 는 여권·주민등록증 사진 규격 3.5×4.5cm (= 7:9).
/// 이력서 반명함(3×4cm)은 3:4 선택지와 같다.
double? cropAspectRatio(String? aspect) {
  if (aspect == null) return null;
  if (aspect == 'id_photo') return 3.5 / 4.5;
  final m = _ratioName.firstMatch(aspect);
  if (m == null) return null;
  final w = int.parse(m.group(1)!);
  final h = int.parse(m.group(2)!);
  if (w == 0 || h == 0) return null;
  return w / h;
}

final _ratioName = RegExp(r'^r(\d+)_(\d+)$');

/// 실제로 자를 칸. [width]·[height] 는 돌린 뒤 그림 크기(비율만 쓰므로 미리보기·원본 어느 크기든 같다).
///
/// - 영역이 없으면 전체(비율이 있으면 가운데에서 가장 크게).
/// - 비율이 있으면 영역 가운데를 지키며 한쪽을 줄여 비율을 맞춘다 — 자른 뒤 90° 돌려도 비율이 남는다.
CropRect resolveCrop({
  required double width,
  required double height,
  Object? rect,
  String? aspect,
}) {
  final base = CropRect.tryParse(rect) ?? CropRect.full;
  final ratio = cropAspectRatio(aspect);
  if (ratio == null || width <= 0 || height <= 0) return base;
  var w = base.w;
  var h = base.h;
  final current = w * width / (h * height);
  if ((current - ratio).abs() < 1e-6) return base;
  if (current > ratio) {
    w = h * height * ratio / width;
  } else {
    h = w * width / (ratio * height);
  }
  final cx = base.x + base.w / 2;
  final cy = base.y + base.h / 2;
  // 반올림하면 비율이 조금 흔들리므로 여기서는 반올림하지 않는다 (저장 값만 반올림).
  final x = (cx - w / 2).clamp(0.0, 1.0 - w);
  final y = (cy - h / 2).clamp(0.0, 1.0 - h);
  return CropRect(x, y, w, h);
}
