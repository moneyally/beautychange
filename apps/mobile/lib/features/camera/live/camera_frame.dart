import 'dart:typed_data';

/// 카메라 프레임 한 장 (camera 플러그인 CameraImage 를 플러그인 없이 다루는 모양 — 시험이 가짜를 만든다).
///
/// 플러그인 소스(flutter/packages, 2026-12 확인, ADR 0023):
/// - Android(CameraX): ImageFormatGroup.nv21 이면 NV21 한 덩어리(plane 1개, bytesPerRow = width). yuv420 이면 plane 3개.
///   바이트는 돌리지도 뒤집지도 않는다 → [CameraFrame.rotation] 만큼 돌리고, 전면이면 거울로 뒤집어야 화면과 같다.
/// - iOS(AVFoundation): bgra8888, 이미 기기 방향대로 돌아 있고 전면은 거울. bytesPerRow 에 줄 끝 여백이 있을 수 있다.
enum FrameFormat { nv21, yuv420, bgra8888 }

class FramePlane {
  const new(this.bytes, {required this.bytesPerRow, this.bytesPerPixel = 1});

  final Uint8List bytes;
  final int bytesPerRow;
  final int bytesPerPixel;
}

class CameraFrame {
  const new({
    required this.width,
    required this.height,
    required this.format,
    required this.planes,
    this.rotation = 0,
    this.mirror = false,
  });

  /// 센서 기준 크기 (돌리기 전).
  final int width;
  final int height;
  final FrameFormat format;
  final List<FramePlane> planes;

  /// 바로 세우려면 시계 방향으로 돌릴 각도 (0·90·180·270).
  final int rotation;

  /// 바로 세운 뒤 좌우로 뒤집는가 (Android 전면 — 화면에 보이는 거울과 맞춘다).
  final bool mirror;

  /// 같은 프레임을 거울만 바꿔서 (전면을 거울 없이 저장할 때).
  CameraFrame withMirror(bool value) => CameraFrame(
    width: width,
    height: height,
    format: format,
    planes: planes,
    rotation: rotation,
    mirror: value,
  );

  bool get swaps => rotation == 90 || rotation == 270;
  int get uprightWidth => swaps ? height : width;
  int get uprightHeight => swaps ? width : height;

  /// 바로 세운 자리 (ux, uy) → 센서 자리 (sx, sy).
  (int, int) sensorAt(int ux, int uy) {
    final x = mirror ? uprightWidth - 1 - ux : ux;
    return switch (rotation) {
      90 => (uy, height - 1 - x),
      180 => (width - 1 - x, height - 1 - uy),
      270 => (width - 1 - uy, x),
      _ => (x, uy),
    };
  }

  /// 센서 자리의 밝기 0~255.
  int lumaAt(int sx, int sy) {
    switch (format) {
      case FrameFormat.nv21:
      case FrameFormat.yuv420:
        final y = planes[0];
        return y.bytes[sy * y.bytesPerRow + sx * y.bytesPerPixel];
      case FrameFormat.bgra8888:
        final p = planes[0];
        final i = sy * p.bytesPerRow + sx * 4;
        final b = p.bytes[i];
        final g = p.bytes[i + 1];
        final r = p.bytes[i + 2];
        return (0.2126 * r + 0.7152 * g + 0.0722 * b).round();
    }
  }

  /// 센서 자리의 색 (r, g, b) 0~255. YUV 는 BT.601 전범위 (카메라 프레임의 보통 값).
  (int, int, int) rgbAt(int sx, int sy) {
    switch (format) {
      case FrameFormat.bgra8888:
        final p = planes[0];
        final i = sy * p.bytesPerRow + sx * 4;
        return (p.bytes[i + 2], p.bytes[i + 1], p.bytes[i]);
      case FrameFormat.nv21:
        final p = planes[0];
        final y = p.bytes[sy * p.bytesPerRow + sx];
        // NV21: Y 다음에 V·U 가 번갈아 (가로·세로 반 크기).
        final c = width * height + (sy >> 1) * width + (sx & ~1);
        return _yuv(y, p.bytes[c + 1], p.bytes[c]);
      case FrameFormat.yuv420:
        final yp = planes[0];
        final up = planes[1];
        final vp = planes[2];
        final y = yp.bytes[sy * yp.bytesPerRow + sx * yp.bytesPerPixel];
        final ci = (sy >> 1) * up.bytesPerRow + (sx >> 1) * up.bytesPerPixel;
        final vi = (sy >> 1) * vp.bytesPerRow + (sx >> 1) * vp.bytesPerPixel;
        return _yuv(y, up.bytes[ci], vp.bytes[vi]);
    }
  }

  static (int, int, int) _yuv(int y, int u, int v) {
    final d = u - 128;
    final e = v - 128;
    int c(double x) => x.round().clamp(0, 255);
    return (c(y + 1.402 * e), c(y - 0.344136 * d - 0.714136 * e), c(y + 1.772 * d));
  }
}

/// 바로 세운 작은 밝기 그림 (긴 변 [maxEdge]) — 반짝이 자리 찾기용. 프레임마다 부르니 가볍게(가장 가까운 점).
(Uint8List, int, int) uprightLuma(CameraFrame f, {int maxEdge = 160}) {
  final uw = f.uprightWidth;
  final uh = f.uprightHeight;
  final long = uw > uh ? uw : uh;
  final k = long <= maxEdge ? 1.0 : long / maxEdge;
  final w = (uw / k).floor().clamp(1, uw);
  final h = (uh / k).floor().clamp(1, uh);
  final out = Uint8List(w * h);
  for (var y = 0; y < h; y++) {
    final uy = ((y + 0.5) * k).floor().clamp(0, uh - 1);
    for (var x = 0; x < w; x++) {
      final ux = ((x + 0.5) * k).floor().clamp(0, uw - 1);
      final (sx, sy) = f.sensorAt(ux, uy);
      out[y * w + x] = f.lumaAt(sx, sy);
    }
  }
  return (out, w, h);
}

/// 바로 세운 가운데 정사각형을 [side]×[side] RGBA 로 (필터 띠 동그라미용 — 화면과 같은 방향·거울). 가장 가까운 점이라 가볍다.
Uint8List uprightSquareRgba(CameraFrame f, {required int side}) {
  final uw = f.uprightWidth;
  final uh = f.uprightHeight;
  final s = uw < uh ? uw : uh;
  final x0 = (uw - s) / 2;
  final y0 = (uh - s) / 2;
  final k = s / side;
  final out = Uint8List(side * side * 4);
  for (var y = 0; y < side; y++) {
    final uy = (y0 + (y + 0.5) * k).floor().clamp(0, uh - 1);
    for (var x = 0; x < side; x++) {
      final ux = (x0 + (x + 0.5) * k).floor().clamp(0, uw - 1);
      final (sx, sy) = f.sensorAt(ux, uy);
      final (r, g, b) = f.rgbAt(sx, sy);
      final i = (y * side + x) * 4;
      out[i] = r;
      out[i + 1] = g;
      out[i + 2] = b;
      out[i + 3] = 255;
    }
  }
  return out;
}

/// [aspect](가로÷세로)에 맞춰 가운데를 자른 바로 세운 칸 (화면 미리보기의 '꽉 채우기'와 같은 자리).
({int x, int y, int w, int h}) centerCrop(int w, int h, double? aspect) {
  if (aspect == null || aspect <= 0) return (x: 0, y: 0, w: w, h: h);
  if (w / h > aspect) {
    final cw = (h * aspect).round().clamp(1, w);
    return (x: (w - cw) ~/ 2, y: 0, w: cw, h: h);
  }
  final ch = (w / aspect).round().clamp(1, h);
  return (x: 0, y: (h - ch) ~/ 2, w: w, h: ch);
}

/// 바로 세운 RGBA (찍기용 — 조용한 촬영은 이 프레임을 저장한다). [aspect] 를 주면 가운데를 그 비율로 자른다.
/// 큰 프레임은 오래 걸리니 Isolate 에서 부른다.
({Uint8List rgba, int w, int h}) uprightRgba(CameraFrame f, {double? aspect}) {
  final crop = centerCrop(f.uprightWidth, f.uprightHeight, aspect);
  final w = crop.w;
  final h = crop.h;
  final out = Uint8List(w * h * 4);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final (sx, sy) = f.sensorAt(x + crop.x, y + crop.y);
      final (r, g, b) = f.rgbAt(sx, sy);
      final i = (y * w + x) * 4;
      out[i] = r;
      out[i + 1] = g;
      out[i + 2] = b;
      out[i + 3] = 255;
    }
  }
  return (rgba: out, w: w, h: h);
}
