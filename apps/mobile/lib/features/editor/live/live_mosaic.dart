import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/push_field.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/foundation.dart' show immutable, listEquals;
import 'package:material_ui/material_ui.dart';

/// 모자이크 (overlay.mosaic, ADR 0042): 문지른 자리를 칸으로 뭉개거나 흐린다.
///
/// 가린 자리의 사진은 결과 파일에 남지 않는다. 칸 하나가 사진 긴 변의 1/14~1/60 이라 되돌려 읽을 만큼 남기지 않는다.

const mosaicTool = 'overlay.mosaic';

enum MosaicMode {
  pixel,
  blur,
  erase;

  static MosaicMode of(Object? v) =>
      MosaicMode.values.firstWhere((m) => m.name == v, orElse: () => MosaicMode.pixel);
}

/// 한 획. 자리는 원본 사진 0~1, 굵기는 긴 변 대비.
@immutable
class MosaicStroke {
  const new({required this.mode, required this.r, required this.cells, required this.points});

  /// 손가락이 그은 획([stroke])을 지금 고른 방식으로.
  factory from(PushStroke stroke, {required MosaicMode mode, required int strength}) =>
      MosaicStroke(mode: mode, r: stroke.r, cells: cellsFor(strength), points: stroke.points);

  /// 세기 0~100 → 긴 변에 들어가는 칸 수. 10 단위로 끊는다 (칸 수마다 작은 그림을 하나씩 만든다).
  static int cellsFor(int strength) {
    final k = (strength / 10).round().clamp(0, 10) / 10;
    return (60 * math.pow(14 / 60, k)).round();
  }

  final MosaicMode mode;
  final double r;
  final int cells;
  final List<Offset> points;

  Map<String, Object?> toJson() {
    double cut(double v) => (v * 10000).round() / 10000;
    return {
      'm': mode.name,
      'r': cut(r),
      'c': cells,
      'p': [
        for (final p in points) ...[cut(p.dx), cut(p.dy)],
      ],
    };
  }

  static MosaicStroke? parse(Object? v) {
    if (v is! Map) return null;
    final (r, c, p) = (v['r'], v['c'], v['p']);
    if (r is! num || c is! num || p is! List || !r.isFinite || !c.isFinite || r <= 0) return null;
    final points = <Offset>[];
    for (var i = 0; i + 1 < p.length && points.length < maxPushPoints; i += 2) {
      final (x, y) = (p[i], p[i + 1]);
      if (x is! num || y is! num || !x.isFinite || !y.isFinite) return null;
      points.add(Offset(x.toDouble(), y.toDouble()));
    }
    if (points.isEmpty) return null;
    return MosaicStroke(
      mode: MosaicMode.of(v['m']),
      r: r.toDouble().clamp(0.004, 0.6),
      cells: c.round().clamp(14, 60),
      points: points,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MosaicStroke &&
      other.mode == mode &&
      other.r == r &&
      other.cells == cells &&
      listEquals(other.points, points);

  @override
  int get hashCode => Object.hash(mode, r, cells, points.length, points.first);
}

/// 계획에 든 획 전부.
List<MosaicStroke> mosaicOf(RenderPlan plan) => [
  for (final s in plan.steps)
    if (s.tool.id == mosaicTool)
      for (final v in (s.params['strokes'] as List? ?? const []).take(maxPushStrokes))
        ?MosaicStroke.parse(v),
];

/// 얼굴 하나를 덮는 획: 이마에서 턱까지 얼굴 폭 굵기로.
MosaicStroke faceStroke(
  FaceGeometry f,
  int baseW,
  int baseH, {
  required MosaicMode mode,
  required int strength,
}) {
  final long = math.max(baseW, baseH).toDouble();
  Offset px(Offset p) => Offset(p.dx * baseW, p.dy * baseH);
  final pts = [for (final p in f.oval) px(p)];
  final eyes = (px(f.leftEyeCenter) + px(f.rightEyeCenter)) / 2;
  final side = px(f.rightEyeCenter) - px(f.leftEyeCenter);
  // 얼굴의 옆 방향·아래 방향 (기운 얼굴도 그 기울기대로).
  final across = side.distance == 0 ? const Offset(1, 0) : side / side.distance;
  final down = Offset(-across.dy, across.dx);
  double along(Offset p, Offset axis) => (p - eyes).dx * axis.dx + (p - eyes).dy * axis.dy;
  final ys = [for (final p in pts) along(p, down)];
  final xs = [for (final p in pts) along(p, across)];
  final (y0, y1) = (ys.reduce(math.min), ys.reduce(math.max));
  final (x0, x1) = (xs.reduce(math.min), xs.reduce(math.max));
  final half = (x1 - x0) / 2 * 1.12;
  final mid = (x0 + x1) / 2;
  // 양 끝이 둥글어서 굵기만큼 안쪽에서 시작하고 끝난다. 이마 위는 머리선까지 조금 더.
  final a = math.min(y0 - (y1 - y0) * 0.1 + half, (y0 + y1) / 2);
  final b = math.max(y1 + (y1 - y0) * 0.04 - half, (y0 + y1) / 2);
  Offset at(double y) {
    final p = eyes + across * mid + down * y;
    return Offset(p.dx / baseW, p.dy / baseH);
  }

  return MosaicStroke(
    mode: mode,
    r: half / long,
    cells: MosaicStroke.cellsFor(strength),
    points: [at(a), at(b)],
  );
}

/// 모자이크를 만들 작은 결과 그림의 긴 변. 여기서 칸 수만큼 더 줄인다.
const mosaicSourceLongEdge = 320;

/// 결과와 같은 비율로 긴 변 [mosaicSourceLongEdge] 인 크기.
({int w, int h}) mosaicSourceSize(int w, int h) {
  final k = mosaicSourceLongEdge / math.max(w, h);
  return (w: math.max(1, (w * k).round()), h: math.max(1, (h * k).round()));
}

/// 칸 그림들: (칸 수, 흐림인가) → 그림. source 는 결과를 작게 그린 것.
typedef MosaicTiles = Map<(int, bool), ui.Image>;

/// 칸 그림 하나를 만드는 차례: 그림 → 그다음 그림 (마지막 것이 칸 그림).
typedef _Step = ({int w, int h, bool soft});

/// 획에 필요한 칸 그림마다 만드는 차례. unit = 원본 긴 변이 결과에서 차지하는 길이.
Map<(int, bool), List<_Step>> _steps(
  ui.Image source,
  List<MosaicStroke> strokes,
  Size out,
  double unit,
) {
  final all = <(int, bool), List<_Step>>{};
  for (final s in strokes) {
    if (s.mode == MosaicMode.erase) continue;
    final soft = s.mode == MosaicMode.blur;
    all.putIfAbsent((s.cells, soft), () {
      final cell = unit / s.cells;
      final w = math.max(1, (out.width / cell).round());
      final h = math.max(1, (out.height / cell).round());
      final steps = <_Step>[];
      // 반씩 줄여 간다 — 한 번에 확 줄이면 몇 점만 골라 읽어 칸 색이 튄다.
      var (nw, nh) = (source.width, source.height);
      do {
        nw = math.max(w, (nw / 2).ceil());
        nh = math.max(h, (nh / 2).ceil());
        steps.add((w: nw, h: nh, soft: false));
      } while (nw != w || nh != h);
      // 흐림: 칸으로 뭉갠 것을 다시 키우며 번지게 한다 — 뭉갠 다음이라 원래 모양이 돌아오지 않는다.
      if (soft) steps.add((w: w * 6, h: h * 6, soft: true));
      return steps;
    });
  }
  return all;
}

ui.Picture _step(ui.Image from, _Step to) {
  final rec = ui.PictureRecorder();
  Canvas(rec).drawImageRect(
    from,
    Rect.fromLTWH(0, 0, from.width.toDouble(), from.height.toDouble()),
    Rect.fromLTWH(0, 0, to.w.toDouble(), to.h.toDouble()),
    Paint()
      ..filterQuality = FilterQuality.low
      ..imageFilter = to.soft
          ? ui.ImageFilter.blur(sigmaX: 3.6, sigmaY: 3.6, tileMode: TileMode.clamp)
          : null,
  );
  return rec.endRecording();
}

/// 미리보기용: 그래픽 칩에서 바로. source 는 결과를 작게 그린 것.
MosaicTiles mosaicTilesSync(ui.Image source, List<MosaicStroke> strokes, Size out, double unit) =>
    _steps(source, strokes, out, unit).map((key, steps) {
      var image = source;
      for (final s in steps) {
        final pic = _step(image, s);
        final next = pic.toImageSync(s.w, s.h);
        pic.dispose();
        if (!identical(image, source)) image.dispose();
        image = next;
      }
      return MapEntry(key, image);
    });

/// 저장용: 다 그려질 때까지 기다린다.
Future<MosaicTiles> mosaicTiles(
  ui.Image source,
  List<MosaicStroke> strokes,
  Size out,
  double unit,
) async {
  final tiles = <(int, bool), ui.Image>{};
  for (final MapEntry(:key, value: steps) in _steps(source, strokes, out, unit).entries) {
    var image = source;
    for (final s in steps) {
      final pic = _step(image, s);
      final next = await pic.toImage(s.w, s.h);
      pic.dispose();
      if (!identical(image, source)) image.dispose();
      image = next;
    }
    tiles[key] = image;
  }
  return tiles;
}

/// 획을 [out] 칸에 그린다 (미리보기·저장 공통). [toOut] 은 원본 0~1 → 칸 자리.
void paintMosaic(
  Canvas canvas,
  Size out,
  List<MosaicStroke> strokes,
  MosaicTiles tiles, {
  required Offset Function(double x, double y) toOut,
  required double unit,
}) {
  if (strokes.isEmpty) return;
  // 지우개는 앞에 가린 것만 걷어 낸다 (사진은 그대로).
  final layered = strokes.any((s) => s.mode == MosaicMode.erase);
  canvas
    ..save()
    ..clipRect(Offset.zero & out);
  if (layered) canvas.saveLayer(Offset.zero & out, Paint());
  for (final s in strokes) {
    final pts = [for (final p in s.points) toOut(p.dx, p.dy)];
    final dot = pts.every((p) => (p - pts.first).distance < 0.5);
    void stroke(Paint paint, double width) => dot
        ? canvas.drawCircle(pts.first, width / 2, paint)
        : canvas.drawPath(
            Path()..addPolygon(pts, false),
            paint
              ..style = PaintingStyle.stroke
              ..strokeWidth = width
              ..strokeCap = StrokeCap.round
              ..strokeJoin = StrokeJoin.round,
          );
    final width = s.r * 2 * unit;
    final paint = Paint();
    if (s.mode == MosaicMode.erase) {
      paint.blendMode = BlendMode.clear;
    } else {
      // 칸 그림을 못 만들었어도 가린 자리의 사진은 절대 보이지 않는다 (아래에 회색을 먼저 깐다).
      stroke(Paint()..color = const Color(0xFF8E8E93), math.max(width - 2, width * 0.9));
      final tile = tiles[(s.cells, s.mode == MosaicMode.blur)];
      if (tile == null) continue;
      paint.shader = ImageShader(
        tile,
        TileMode.clamp,
        TileMode.clamp,
        Matrix4.diagonal3Values(out.width / tile.width, out.height / tile.height, 1).storage,
        filterQuality: s.mode == MosaicMode.blur ? FilterQuality.low : FilterQuality.none,
      );
    }
    stroke(paint, width);
  }
  if (layered) canvas.restore();
  canvas.restore();
}
