import 'dart:math' as math;

import 'package:beautychange/features/editor/live/face_locator.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:edit_core/edit_core.dart';

/// 자동 보정(adjust.auto) 분석: 사진을 긴 변 [longEdge] 로 풀어 `AutoTone.analyze` 에 넣는다 (ADR 0033).
/// 얼굴을 찾았으면 가장 큰 얼굴 칸의 밝기를 맞춘다. 사진마다 한 번만 하고 기억한다.
class AutoToneSampler {
  new(this.faces);

  final FaceStore faces;
  final _found = <String, Future<({Map<String, int>? tone, PhotoLook? look})>>{};

  /// 분석용 그림 긴 변 (조사 docs/research/engine_color_overlay_2026-12-23.md 3절).
  static const longEdge = 256;

  /// 못 풀거나 너무 작으면 null (그러면 자동 보정 도구를 숨긴다).
  Future<Map<String, int>?> analyze(String path) async => (await _of(path)).tone;

  /// 같은 작은 그림으로 잰 밝기 숫자 (사진 보고 제안, EDIT_PLUS_PLAN.md 3장). 못 재면 null.
  Future<PhotoLook?> look(String path) async => (await _of(path)).look;

  Future<({Map<String, int>? tone, PhotoLook? look})> _of(String path) =>
      _found.putIfAbsent(path, () async {
        try {
          final image = await decodePhoto(path, maxLongEdge: longEdge);
          try {
            final data = await image.toByteData();
            if (data == null) return (tone: null, look: null);
            final px = data.buffer.asUint8List();
            final focus = _largestFace(await faces.facesFor(path));
            return (
              tone: AutoTone.analyze(px, image.width, image.height, focus: focus),
              look: PhotoLook.of(px, image.width, image.height, focus: focus),
            );
          } finally {
            image.dispose();
          }
        } on Object {
          return (tone: null, look: null);
        }
      });

  static ({double x, double y, double w, double h})? _largestFace(List<FaceGeometry> faces) {
    ({double x, double y, double w, double h})? best;
    for (final f in faces) {
      if (!f.usable) continue;
      var x0 = 1.0;
      var y0 = 1.0;
      var x1 = 0.0;
      var y1 = 0.0;
      for (final p in f.oval) {
        x0 = math.min(x0, p.dx);
        y0 = math.min(y0, p.dy);
        x1 = math.max(x1, p.dx);
        y1 = math.max(y1, p.dy);
      }
      // 테두리 안쪽(이마·볼)만 — 머리카락·배경이 섞이지 않게 가운데 60%.
      final w = (x1 - x0) * 0.6;
      final h = (y1 - y0) * 0.6;
      if (w <= 0 || h <= 0) continue;
      if (best != null && best.w * best.h >= w * h) continue;
      best = (x: x0 + (x1 - x0) * 0.2, y: y0 + (y1 - y0) * 0.2, w: w, h: h);
    }
    return best;
  }
}
