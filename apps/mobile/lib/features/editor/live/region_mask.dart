import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beautychange/features/editor/live/live_tint.dart';

/// 부분 보정의 지도 한 장 (ADR 0079): 빨강 = 사람(사람 지도 그대로) · 초록 = 머리 · 파랑 = 옷.
///
/// 한 그림에 담으면 얼굴형·손으로 밀기·다리 늘리기로 사람 지도를 휘는 길을 머리·옷 지도도 그대로 탄다
/// (미리보기·저장이 같은 길). 빨강 칸은 원래 사람 지도와 같아서 배경 흐림은 바뀌지 않는다.
/// 머리·옷 지도([parts])는 사진 전체 기준이고 사람 지도와 크기가 달라도 된다.
Future<ui.Image> regionMaskOf(ui.Image person, FaceParts parts) async {
  final data = await person.toByteData();
  final px = data!.buffer.asUint8List();
  final (w, h) = (person.width, person.height);
  final hair = parts.hair;
  final clothes = parts.clothes;
  final out = await Isolate.run(
    () => regionMaskPixels(
      px,
      w,
      h,
      hair: hair == null ? null : (hair.alpha, hair.width, hair.height, hair.view),
      clothes: clothes == null ? null : (clothes.values, clothes.width, clothes.height, null),
    ),
  );
  final done = Completer<ui.Image>();
  ui.decodeImageFromPixels(out, w, h, ui.PixelFormat.rgba8888, done.complete);
  return await done.future;
}

/// 지도 한 장: 값 · 가로 · 세로 · 사진의 어디인가 (null = 전체).
typedef MaskSource = (Uint8List values, int width, int height, ui.Rect? view);

/// [regionMaskOf] 의 픽셀 일 (따로 시험한다).
Uint8List regionMaskPixels(Uint8List rgba, int w, int h, {MaskSource? hair, MaskSource? clothes}) {
  final out = Uint8List(w * h * 4);
  int sample(MaskSource? m, double u, double v) {
    if (m == null) return 0;
    final (values, mw, mh, view) = m;
    final uu = view == null ? u : (u - view.left) / view.width;
    final vv = view == null ? v : (v - view.top) / view.height;
    if (uu < 0 || vv < 0 || uu > 1 || vv > 1) return 0;
    final x = (uu * mw - 0.5).clamp(0.0, mw - 1.0);
    final y = (vv * mh - 0.5).clamp(0.0, mh - 1.0);
    final (x0, y0) = (x.floor(), y.floor());
    final (x1, y1) = (math.min(x0 + 1, mw - 1), math.min(y0 + 1, mh - 1));
    final (fx, fy) = (x - x0, y - y0);
    final a = values[y0 * mw + x0] * (1 - fx) + values[y0 * mw + x1] * fx;
    final b = values[y1 * mw + x0] * (1 - fx) + values[y1 * mw + x1] * fx;
    return (a * (1 - fy) + b * fy).round().clamp(0, 255);
  }

  for (var y = 0; y < h; y++) {
    final v = (y + 0.5) / h;
    for (var x = 0; x < w; x++) {
      final i = (y * w + x) * 4;
      final u = (x + 0.5) / w;
      out[i] = rgba[i];
      out[i + 1] = sample(hair, u, v);
      // 옷은 사람 안에서만 (모델이 배경의 천·소파를 옷으로 볼 때가 있다).
      out[i + 2] = (sample(clothes, u, v) * rgba[i] / 255).round();
      out[i + 3] = 255;
    }
  }
  return out;
}
