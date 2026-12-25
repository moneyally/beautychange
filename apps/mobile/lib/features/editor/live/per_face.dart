import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/foundation.dart' show immutable, mapEquals;
import 'package:material_ui/material_ui.dart';

/// 얼굴 하나를 고르는 도구들 (ADR 0037): 여러 명 사진에서 고른 사람에게만 건다.
/// 붓(skin.blemish.manual)은 자리를 직접 찍으니 빼고, 색·필터 도구는 사진 전체라 뺀다.
bool isPerFaceTool(String toolId) => perFaceTools.contains(toolId);

const Set<String> perFaceTools = {
  ...reshapeTools,
  'face.eyes.aegyo',
  'beauty.auto',
  'skin.smooth',
  'skin.tone',
  'skin.shine',
  'skin.redness',
  'skin.detail',
  'skin.blemish.auto',
  'skin.wrinkle',
  'skin.darkcircle',
  'skin.teeth',
  'makeup.look',
  'makeup.lip',
  'makeup.blush',
  'makeup.contour',
  'makeup.eyeshadow',
  'makeup.eyeliner',
  'makeup.lashes',
  'makeup.lens',
  'makeup.glitter',
  'makeup.brow',
};

/// 얼굴 테두리 칸 (원본 0~1).
Rect faceBox(FaceGeometry f) {
  var l = double.infinity;
  var t = double.infinity;
  var r = -double.infinity;
  var b = -double.infinity;
  for (final p in f.oval) {
    if (p.dx < l) l = p.dx;
    if (p.dx > r) r = p.dx;
    if (p.dy < t) t = p.dy;
    if (p.dy > b) b = p.dy;
  }
  return Rect.fromLTRB(l, t, r, b);
}

/// 저장에 쓰는 얼굴 번호 = 얼굴 가운데 자리 (가로·세로 0~999). 찾은 순서로 매기면 얼굴 하나가 빠지거나
/// 순서가 바뀔 때 다른 사람에게 걸린다 — 자리는 같은 사진이면 그대로다.
int faceIdOf(FaceGeometry f) {
  final c = faceBox(f).center;
  int cell(double v) => (v * 999).round().clamp(0, 999);
  return cell(c.dx) * 1000 + cell(c.dy);
}

Offset _placeOf(int id) => Offset((id ~/ 1000) / 999, (id % 1000) / 999);

/// 번호 [id] 가 가리키는 얼굴. 똑같은 번호가 먼저, 없으면(얼굴 찾기가 조금 달라졌을 때) 얼굴 안에서 가장 가까운 것.
/// 아무 얼굴에도 안 들어가면 null — 엉뚱한 사람에게 걸지 않는다.
FaceGeometry? faceById(int id, List<FaceGeometry> faces) {
  FaceGeometry? best;
  var bestD = double.infinity;
  final at = _placeOf(id);
  for (final f in faces) {
    if (!f.usable) continue;
    if (faceIdOf(f) == id) return f;
    final box = faceBox(f);
    final dx = (at.dx - box.center.dx) / box.width;
    final dy = (at.dy - box.center.dy) / box.height;
    final d = dx * dx + dy * dy;
    // 가운데에서 얼굴 크기의 1/3 안쪽만 같은 얼굴로 본다.
    if (d < 1 / 9 && d < bestD) {
      bestD = d;
      best = f;
    }
  }
  return best;
}

/// 사진을 누른 자리 [p] (원본 0~1) 의 얼굴. 테두리보다 조금 넉넉하게 본다. 겹치면 가운데가 가까운 쪽.
FaceGeometry? faceAt(Offset p, List<FaceGeometry> faces) {
  FaceGeometry? best;
  var bestD = double.infinity;
  for (final f in faces) {
    if (!f.usable) continue;
    final box = faceBox(f);
    if (!box.inflate(box.width * 0.15).contains(p)) continue;
    final d = (p - box.center).distance / box.width;
    if (d < bestD) {
      bestD = d;
      best = f;
    }
  }
  return best;
}

/// 고를 수 있는 얼굴들, 왼쪽부터 (화면 줄 순서 = 사진 속 순서).
List<FaceGeometry> pickableFaces(List<FaceGeometry>? faces) => [
  for (final f in faces ?? const <FaceGeometry>[])
    if (f.usable) f,
]..sort((a, b) => faceBox(a).center.dx.compareTo(faceBox(b).center.dx));

/// 얼굴마다 따로 정한 값 (번호 → 값). 따로 정하지 않은 얼굴은 모두에게 건 값을 쓴다.
@immutable
class Own<T> {
  const new([this.by = const {}]);

  /// 계획에서 얼굴마다 읽은 값 중 모두([all])와 다른 것만 남긴다.
  factory read(RenderPlan plan, T all, T Function(int faceId) of) {
    final out = <int, T>{};
    for (final id in plan.faceIds) {
      final v = of(id);
      if (v != all) out[id] = v;
    }
    return out.isEmpty ? Own<T>() : Own(out);
  }

  final Map<int, T> by;

  bool get isEmpty => by.isEmpty;

  /// 얼굴 [f] 에 쓸 값.
  T of(FaceGeometry f, T all) {
    if (by.isEmpty || !f.usable) return all;
    final id = faceIdOf(f);
    if (by.containsKey(id)) return by[id] as T;
    for (final e in by.entries) {
      if (identical(faceById(e.key, [f]), f)) return e.value;
    }
    return all;
  }

  @override
  bool operator ==(Object other) => other is Own<T> && mapEquals(other.by, by);

  @override
  int get hashCode =>
      Object.hashAllUnordered([for (final e in by.entries) Object.hash(e.key, e.value)]);
}
