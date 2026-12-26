import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/foundation.dart' show immutable, listEquals;
import 'package:material_ui/material_ui.dart';

/// 손으로 다듬기 (ADR 0041): 손가락이 지나간 자리를 밀고·키우고·줄이고·되살린다.
/// 사진 위에 촘촘한 그물을 깔고 그물 점마다 '어디서 가져오나'를 적어 둔다. 획을 더할 때마다 붓 안의 점만 고친다.
/// 그물이라 획이 수백 개여도 사진은 원본에서 딱 한 번만 다시 읽는다 (획마다 다시 읽으면 점점 흐려진다).

/// 이 렌더러가 그리는 도구 id.
const pushTool = 'body.liquify';

enum PushMode {
  push,
  bloat,
  pinch,
  restore;

  static PushMode of(Object? v) =>
      PushMode.values.firstWhere((m) => m.name == v, orElse: () => PushMode.push);
}

/// 한 획. 자리는 얼굴형까지 끝난 사진 기준 0~1 (돌리기·자르기 전) — 나중에 자르거나 돌려도 같은 자리다.
@immutable
class PushStroke {
  const new({required this.mode, required this.r, required this.k, required this.points});

  final PushMode mode;

  /// 붓 반지름 (사진 긴 변 대비).
  final double r;

  /// 세기 0~1.
  final double k;
  final List<Offset> points;

  /// 그림을 바꾸는 획인가 (밀기는 두 점부터).
  bool get draws => points.length >= (mode == PushMode.push ? 2 : 1);

  PushStroke add(Offset p) => PushStroke(mode: mode, r: r, k: k, points: [...points, p]);

  /// 저장하는 자릿수로 자르기: 소수 넷째 자리 (4096 픽셀에서 0.4 픽셀).
  /// 긋는 동안에도 이 값을 써야 손을 뗀 뒤 기록에서 읽은 획과 같아 그물을 이어서 쓴다 ([PushFieldCache]).
  static double cut(double v) => (v.clamp(0.0, 1.0) * 10000).round() / 10000;

  /// 붓 반지름 범위.
  static double radius(double r) => r.clamp(0.005, 0.4);

  /// 저장 값.
  Map<String, Object?> toJson() {
    return {
      'm': mode.name,
      'r': cut(r),
      'k': cut(k),
      'p': [
        for (final p in points) ...[cut(p.dx), cut(p.dy)],
      ],
    };
  }

  /// 틀린 값이면 null.
  static PushStroke? parse(Object? v) {
    if (v is! Map) return null;
    final p = v['p'];
    final r = v['r'];
    final k = v['k'];
    if (p is! List || r is! num || k is! num || r <= 0) return null;
    final points = <Offset>[];
    for (var i = 0; i + 1 < p.length && points.length < maxPushPoints; i += 2) {
      final x = p[i];
      final y = p[i + 1];
      if (x is! num || y is! num) return null;
      points.add(Offset(x.toDouble(), y.toDouble()));
    }
    return PushStroke(
      mode: PushMode.of(v['m']),
      r: radius(r.toDouble()),
      k: k.toDouble().clamp(0.0, 1.0),
      points: points,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(other, this) ||
      other is PushStroke &&
          other.mode == mode &&
          other.r == r &&
          other.k == k &&
          listEquals(other.points, points);

  @override
  int get hashCode => Object.hash(mode, r, k, points.length, points.firstOrNull);
}

/// 한 획의 점 상한, 한 번에 저장하는 획 상한 (저장 크기).
const maxPushPoints = 600;
const maxPushStrokes = 300;

/// 계획에 든 획 전부 (적용한 순서대로 — 쌓이는 도구라 op 여러 개).
List<PushStroke> pushStrokesOf(RenderPlan plan) => [
  for (final s in plan.steps)
    if (s.tool.id == pushTool)
      for (final v in (s.params['strokes'] as List? ?? const []).take(maxPushStrokes))
        if (PushStroke.parse(v) case final p? when p.draws) p,
];

/// 그물. 좌표 단위 = 사진 긴 변을 1 로 본 것 (가로·세로 같은 길이라 붓이 동그랗다).
class PushField {
  new(this.width, this.height)
    : long = math.max(width, height),
      cols = math.max(1, (width / math.max(width, height) * cells).round()),
      rows = math.max(1, (height / math.max(width, height) * cells).round()) {
    _d = Float32List((cols + 1) * (rows + 1) * 2);
  }

  /// 긴 변 칸 수. 점 수가 16비트 번호(65,536)를 넘지 않는다 (정사각 161² = 25,921).
  static const cells = 160;

  /// 끌어올 수 있는 거리 상한 (긴 변 대비).
  static const maxShift = 0.35;

  final int width;
  final int height;
  final int long;
  final int cols;
  final int rows;

  /// 점마다 (dx, dy): 결과의 이 점은 원본의 점 + d 에서 가져온다.
  late final Float32List _d;

  /// 획을 더할 때마다 커진다 (그린 그림을 다시 써도 되는지 보려고).
  int version = 0;

  double get _w => width / long;
  double get _h => height / long;

  bool get isEmpty => _d.every((v) => v == 0);

  /// 자리 (x, y) 에서의 d. 칸 안은 곧게 잇는다 (그리는 쪽 삼각형과 거의 같다).
  Offset _at(Float32List d, double x, double y) {
    final gx = (x / _w * cols).clamp(0.0, cols.toDouble());
    final gy = (y / _h * rows).clamp(0.0, rows.toDouble());
    final i = math.min(gx.floor(), cols - 1);
    final j = math.min(gy.floor(), rows - 1);
    final fx = gx - i;
    final fy = gy - j;
    final a = (j * (cols + 1) + i) * 2;
    final b = a + (cols + 1) * 2;
    double mix(int o) =>
        (d[a + o] * (1 - fx) + d[a + 2 + o] * fx) * (1 - fy) +
        (d[b + o] * (1 - fx) + d[b + 2 + o] * fx) * fy;
    return Offset(mix(0), mix(1));
  }

  /// 결과 자리 [p] 가 가져올 원본 자리. [w]×[h] = 자리를 재는 그림 크기 (기본은 그물을 만든 크기) — 모양은 크기와 상관없이 같다.
  Offset source(Offset p, {double? w, double? h}) {
    final iw = w ?? width.toDouble();
    final ih = h ?? height.toDouble();
    final d = _at(_d, p.dx / iw * _w, p.dy / ih * _h);
    return Offset((p.dx + d.dx / _w * iw).clamp(0.0, iw), (p.dy + d.dy / _h * ih).clamp(0.0, ih));
  }

  /// 획 [s] 의 [from] 번째 점부터 그물에 더한다 (끄는 동안 새 점만).
  void add(PushStroke s, {int from = 0}) {
    Offset unit(Offset p) => Offset(p.dx * _w, p.dy * _h);
    // 세기 0 이어도 조금은 움직인다 (눌러도 아무 일 없는 붓이 없게). 100 이면 손가락을 그대로 따라온다.
    final gain = 0.3 + 0.7 * s.k;
    for (var i = from; i < s.points.length; i++) {
      final c = unit(s.points[i]);
      if (s.mode != PushMode.push) {
        _dab(s.mode, c, Offset.zero, s.r, gain);
        continue;
      }
      if (i == 0) continue;
      final a = unit(s.points[i - 1]);
      final way = c - a;
      // 한 번에 붓의 1/5 넘게 옮기면 그물이 접힌다 → 잘게 나눈다.
      final n = math.max(1, (way.distance / (0.2 * s.r)).ceil());
      for (var j = 0; j < n; j++) {
        _dab(s.mode, a + way * (j / n), way * (gain / n), s.r, gain);
      }
    }
    version++;
  }

  /// 붓 한 번: 가운데 [c], 반지름 [r]. 새 그물 = 옛 그물을 '이번에 휜 자리'에서 읽은 것.
  void _dab(PushMode mode, Offset c, Offset move, double r, double gain) {
    final i0 = ((c.dx - r) / _w * cols).floor().clamp(0, cols);
    final i1 = ((c.dx + r) / _w * cols).ceil().clamp(0, cols);
    final j0 = ((c.dy - r) / _h * rows).floor().clamp(0, rows);
    final j1 = ((c.dy + r) / _h * rows).ceil().clamp(0, rows);
    final wide = i1 - i0 + 1;
    final next = Float32List(wide * (j1 - j0 + 1) * 2);
    for (var j = j0; j <= j1; j++) {
      for (var i = i0; i <= i1; i++) {
        final x = i / cols * _w;
        final y = j / rows * _h;
        final vx = x - c.dx;
        final vy = y - c.dy;
        final q = (vx * vx + vy * vy) / (r * r);
        final at = (j * (cols + 1) + i) * 2;
        var dx = _d[at];
        var dy = _d[at + 1];
        if (q < 1) {
          final w = (1 - q) * (1 - q);
          if (mode == PushMode.restore) {
            dx *= 1 - 0.3 * gain * w;
            dy *= 1 - 0.3 * gain * w;
            if (dx * dx + dy * dy < 1e-9) dx = dy = 0;
          } else {
            final (sx, sy) = switch (mode) {
              PushMode.push => (-move.dx * w, -move.dy * w),
              PushMode.bloat => (-vx * 0.06 * gain * w, -vy * 0.06 * gain * w),
              _ => (vx * 0.06 * gain * w, vy * 0.06 * gain * w),
            };
            final old = _at(_d, x + sx, y + sy);
            dx = old.dx + sx;
            dy = old.dy + sy;
            final far = math.sqrt(dx * dx + dy * dy);
            if (far > maxShift) {
              dx *= maxShift / far;
              dy *= maxShift / far;
            }
          }
        }
        final to = ((j - j0) * wide + i - i0) * 2;
        next[to] = dx;
        next[to + 1] = dy;
      }
    }
    if (mode != PushMode.restore && _folds(next, i0, i1, j0, j1)) return;
    for (var j = j0; j <= j1; j++) {
      final row = (j - j0) * wide * 2;
      _d.setRange((j * (cols + 1) + i0) * 2, (j * (cols + 1) + i1 + 1) * 2, next, row);
    }
  }

  /// 접히기 직전이면 그 붓질은 건너뛴다 (한 자리를 끝없이 밀고 키워도 그림이 겹치지 않고 거기서 멈춘다).
  /// 칸을 이루는 두 삼각형의 넓이 비율이 [minArea] 밑으로 내려가며 더 나빠지면 접히는 것으로 본다.
  static const minArea = 0.06;

  bool _folds(Float32List next, int i0, int i1, int j0, int j1) {
    final wide = i1 - i0 + 1;
    final cw = _w / cols;
    final ch = _h / rows;
    double area(double ax, double ay, double bx, double by, double cx, double cy) =>
        ((bx - ax) * (cy - ay) - (by - ay) * (cx - ax)) / (cw * ch);
    for (var j = j0; j < j1; j++) {
      for (var i = i0; i < i1; i++) {
        double now(int di, int dj, int o) => next[((j - j0 + dj) * wide + i - i0 + di) * 2 + o];
        double old(int di, int dj, int o) => _d[((j + dj) * (cols + 1) + i + di) * 2 + o];
        (double, double) two(double Function(int, int, int) d) => (
          area(d(0, 0, 0), d(0, 0, 1), cw + d(1, 0, 0), d(1, 0, 1), d(0, 1, 0), ch + d(0, 1, 1)),
          area(
            cw + d(1, 1, 0),
            ch + d(1, 1, 1),
            d(0, 1, 0),
            ch + d(0, 1, 1),
            cw + d(1, 0, 0),
            d(1, 0, 1),
          ),
        );
        final (a, b) = two(now);
        if (a >= minArea && b >= minArea) continue;
        final (oa, ob) = two(old);
        if (a < minArea && a < oa || b < minArea && b < ob) return true;
      }
    }
    return false;
  }

  /// 움직인 칸만 삼각형으로. 안 움직인 칸은 원본을 그대로 둔다 (다시 읽지 않아 선명하다). 없으면 null.
  ui.Vertices? mesh({int? w, int? h}) {
    final iw = w ?? width;
    final ih = h ?? height;
    final n = (cols + 1) * (rows + 1);
    final used = Uint8List(n);
    for (var v = 0; v < n; v++) {
      if (_d[v * 2] != 0 || _d[v * 2 + 1] != 0) used[v] = 1;
    }
    final index = <int>[];
    for (var j = 0; j < rows; j++) {
      for (var i = 0; i < cols; i++) {
        final a = j * (cols + 1) + i;
        final b = a + cols + 1;
        if (used[a] + used[a + 1] + used[b] + used[b + 1] == 0) continue;
        index.addAll([a, a + 1, b, a + 1, b + 1, b]);
      }
    }
    if (index.isEmpty) return null;
    final at = Float32List(n * 2);
    final tex = Float32List(n * 2);
    for (var j = 0; j <= rows; j++) {
      for (var i = 0; i <= cols; i++) {
        final v = (j * (cols + 1) + i) * 2;
        final x = i / cols * iw;
        final y = j / rows * ih;
        at[v] = x;
        at[v + 1] = y;
        // 사진 밖을 가리키면 가장자리 픽셀 (빈 칸 대신).
        tex[v] = (x + _d[v] / _w * iw).clamp(0.5, iw - 0.5);
        tex[v + 1] = (y + _d[v + 1] / _h * ih).clamp(0.5, ih - 0.5);
      }
    }
    return ui.Vertices.raw(
      VertexMode.triangles,
      at,
      textureCoordinates: tex,
      indices: Uint16List.fromList(index),
    );
  }
}

/// 획들 → 그물. 앞의 획이 그대로고 뒤에 더해진 것뿐이면 더해진 만큼만 계산한다 (끄는 동안 매 프레임 처음부터 하지 않게).
class PushFieldCache {
  PushField? _field;
  List<PushStroke> _done = const [];

  PushField? of(List<PushStroke> strokes, int width, int height) {
    if (strokes.isEmpty) {
      _field = null;
      _done = const [];
      return null;
    }
    var field = _field;
    if (field == null || field.width != width || field.height != height || !_grows(strokes)) {
      field = PushField(width, height);
      _done = const [];
    }
    for (var i = math.max(0, _done.length - 1); i < strokes.length; i++) {
      final had = i < _done.length ? _done[i].points.length : 0;
      if (strokes[i].points.length > had) field.add(strokes[i], from: had);
    }
    _done = List.of(strokes);
    return _field = field;
  }

  bool _grows(List<PushStroke> next) {
    if (_done.length > next.length) return false;
    for (var i = 0; i < _done.length; i++) {
      final a = _done[i];
      final b = next[i];
      if (a == b) continue;
      // 마지막 획만 점이 늘 수 있다.
      if (i != _done.length - 1 ||
          a.mode != b.mode ||
          a.r != b.r ||
          a.k != b.k ||
          a.points.length > b.points.length ||
          !listEquals(a.points, b.points.sublist(0, a.points.length))) {
        return false;
      }
    }
    return true;
  }
}

/// 그물을 얼굴형 휘기들 뒤에 잇는 부품 (화장·얼굴 테두리·누른 자리가 민 자리를 따라가게).
final class FieldWarp extends LocalWarp {
  const new(this.field, this.size);

  final PushField field;

  /// 자리를 재는 그림 크기.
  final Size size;

  @override
  Offset source(Offset x) => field.source(x, w: size.width, h: size.height);
}

ui.Picture _picture(ui.Image image, ui.Vertices mesh) {
  final rec = ui.PictureRecorder();
  Canvas(rec)
    ..drawImage(image, Offset.zero, Paint())
    ..drawVertices(
      mesh,
      BlendMode.srcOver,
      Paint()
        ..shader = ui.ImageShader(
          image,
          TileMode.clamp,
          TileMode.clamp,
          Matrix4.identity().storage,
          filterQuality: FilterQuality.low,
        ),
    );
  mesh.dispose();
  return rec.endRecording();
}

/// 미리보기용 (바로). 움직인 게 없으면 같은 그림.
ui.Image pushImageSync(ui.Image image, PushField field) {
  final mesh = field.mesh(w: image.width, h: image.height);
  if (mesh == null) return image;
  final pic = _picture(image, mesh);
  final out = pic.toImageSync(image.width, image.height);
  pic.dispose();
  return out;
}

/// 저장용 (다 그려질 때까지 기다린다).
Future<ui.Image> pushImage(ui.Image image, PushField field) async {
  final mesh = field.mesh(w: image.width, h: image.height);
  if (mesh == null) return image;
  final pic = _picture(image, mesh);
  final out = await pic.toImage(image.width, image.height);
  pic.dispose();
  return out;
}
