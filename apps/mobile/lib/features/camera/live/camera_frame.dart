import 'dart:math' as math;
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

/// 바로 세운 그림에서 가운데 ([cx], [cy]), 한 변 [side] 픽셀, [turn] 만큼 기운 정사각형을 [n]×[n] RGB 0~1 로 (이중 선형).
/// 그림 밖은 가장 가까운 가장자리.
///
/// 얼굴 점 모델에 넣을 그림이라 얼굴 하나에 26만 점을 읽는다. 점마다 색으로 바꿔(rgbAt) 섞으면 모델보다 오래 걸려서,
/// 카메라 바이트(밝기·색차)를 그대로 섞고 색으로는 한 번만 바꾼다. 식이 일차라 답은 같다 (넘치는 색을 자르는 자리만 조금 다르다).
Float32List tiltedSquare(
  CameraFrame f, {
  required double cx,
  required double cy,
  required double side,
  required double turn,
  required int n,
}) {
  final out = Float32List(n * n * 3);
  final cell = side / n;
  final (c, s) = (math.cos(turn) * cell, math.sin(turn) * cell);
  final (mx, my) = (f.uprightWidth - 1, f.uprightHeight - 1);
  final at = _Stride(f);
  final (ox, oy, ax, ay, bx, by) = (at.ox, at.oy, at.ax, at.ay, at.bx, at.by);
  final px = f.planes[0].bytes;
  final row = f.planes[0].bytesPerRow;
  final (w, colors) = (f.width, f.width * f.height);
  var i = 0;
  for (var y = 0; y < n; y++) {
    final v = y + 0.5 - n / 2;
    var sx = cx + (0.5 - n / 2) * c - v * s - 0.5;
    var sy = cy + (0.5 - n / 2) * s + v * c - 0.5;
    for (var x = 0; x < n; x++, sx += c, sy += s) {
      var x0 = sx.toInt();
      var y0 = sy.toInt();
      if (sx < x0) x0--;
      if (sy < y0) y0--;
      final fx = sx - x0;
      final fy = sy - y0;
      var x1 = x0 + 1;
      var y1 = y0 + 1;
      x0 = x0 < 0 ? 0 : (x0 > mx ? mx : x0);
      x1 = x1 < 0 ? 0 : (x1 > mx ? mx : x1);
      y0 = y0 < 0 ? 0 : (y0 > my ? my : y0);
      y1 = y1 < 0 ? 0 : (y1 > my ? my : y1);
      final wa = (1 - fx) * (1 - fy);
      final wb = fx * (1 - fy);
      final wd = (1 - fx) * fy;
      final we = fx * fy;
      // 네 점의 센서 자리.
      final (a1, a2) = (ox + ax * x0 + bx * y0, oy + ay * x0 + by * y0);
      final (b1, b2) = (ox + ax * x1 + bx * y0, oy + ay * x1 + by * y0);
      final (d1, d2) = (ox + ax * x0 + bx * y1, oy + ay * x0 + by * y1);
      final (e1, e2) = (ox + ax * x1 + bx * y1, oy + ay * x1 + by * y1);
      switch (f.format) {
        case FrameFormat.nv21:
          final a = colors + (a2 >> 1) * w + (a1 & ~1);
          final b = colors + (b2 >> 1) * w + (b1 & ~1);
          final d = colors + (d2 >> 1) * w + (d1 & ~1);
          final e = colors + (e2 >> 1) * w + (e1 & ~1);
          final l =
              px[a2 * row + a1] * wa +
              px[b2 * row + b1] * wb +
              px[d2 * row + d1] * wd +
              px[e2 * row + e1] * we;
          final cr = px[a] * wa + px[b] * wb + px[d] * wd + px[e] * we - 128;
          final cb = px[a + 1] * wa + px[b + 1] * wb + px[d + 1] * wd + px[e + 1] * we - 128;
          out[i++] = _unit(l + 1.402 * cr);
          out[i++] = _unit(l - 0.344136 * cb - 0.714136 * cr);
          out[i++] = _unit(l + 1.772 * cb);
        case FrameFormat.bgra8888:
          final a = a2 * row + a1 * 4;
          final b = b2 * row + b1 * 4;
          final d = d2 * row + d1 * 4;
          final e = e2 * row + e1 * 4;
          for (var k = 2; k >= 0; k--) {
            out[i++] = (px[a + k] * wa + px[b + k] * wb + px[d + k] * wd + px[e + k] * we) / 255;
          }
        case FrameFormat.yuv420:
          // 우리는 이 모양으로 열지 않는다 (camera_source.dart). 느려도 맞게만.
          final a = f.rgbAt(a1, a2);
          final b = f.rgbAt(b1, b2);
          final d = f.rgbAt(d1, d2);
          final e = f.rgbAt(e1, e2);
          out[i++] = (a.$1 * wa + b.$1 * wb + d.$1 * wd + e.$1 * we) / 255;
          out[i++] = (a.$2 * wa + b.$2 * wb + d.$2 * wd + e.$2 * we) / 255;
          out[i++] = (a.$3 * wa + b.$3 * wb + d.$3 * wd + e.$3 * we) / 255;
      }
    }
  }
  return out;
}

double _unit(double v) => v <= 0 ? 0 : (v >= 255 ? 1 : v / 255);

/// 바로 세운 그림 전체를 비율을 지키며 가운데 담은 [n]×[n] RGB −1~1 (남는 데는 검정). 크게 줄이는 것이라 칸 안 네 곳을
/// 고르게 본다 (한 점만 보면 자글거린다).
Float32List letterboxed(CameraFrame f, {required int n}) {
  final (w, h) = (f.uprightWidth, f.uprightHeight);
  final side = math.max(w, h).toDouble();
  final left = (side - w) / 2;
  final top = (side - h) / 2;
  final cell = side / n;
  final at = _Stride(f);
  final px = f.planes[0].bytes;
  final row = f.planes[0].bytesPerRow;
  final (fw, colors) = (f.width, f.width * f.height);
  // 칸 안 두 자리(0.25·0.75)가 그림 어디인지 미리 (밖이면 −1).
  Int32List spots(double shift, int most) {
    final out = Int32List(n * 2);
    for (var k = 0; k < out.length; k++) {
      final p = ((k + 0.5) / 2 * cell - shift).floor();
      out[k] = p < 0 || p >= most ? -1 : p;
    }
    return out;
  }

  final xs = spots(left, w);
  final ys = spots(top, h);
  final out = Float32List(n * n * 3);
  var i = 0;
  for (var y = 0; y < n; y++) {
    for (var x = 0; x < n; x++) {
      var (r, g, b) = (0.0, 0.0, 0.0);
      for (var q = 0; q < 4; q++) {
        final ux = xs[x * 2 + (q & 1)];
        final uy = ys[y * 2 + (q >> 1)];
        if (ux < 0 || uy < 0) continue;
        final sx = at.ox + at.ax * ux + at.bx * uy;
        final sy = at.oy + at.ay * ux + at.by * uy;
        switch (f.format) {
          case FrameFormat.nv21:
            final k = colors + (sy >> 1) * fw + (sx & ~1);
            final l = px[sy * row + sx];
            final cr = px[k] - 128;
            final cb = px[k + 1] - 128;
            r += _unit(l + 1.402 * cr);
            g += _unit(l - 0.344136 * cb - 0.714136 * cr);
            b += _unit(l + 1.772 * cb);
          case FrameFormat.bgra8888:
            final k = sy * row + sx * 4;
            r += px[k + 2] / 255;
            g += px[k + 1] / 255;
            b += px[k] / 255;
          case FrameFormat.yuv420:
            final c = f.rgbAt(sx, sy);
            r += c.$1 / 255;
            g += c.$2 / 255;
            b += c.$3 / 255;
        }
      }
      out[i++] = r / 2 - 1;
      out[i++] = g / 2 - 1;
      out[i++] = b / 2 - 1;
    }
  }
  return out;
}

/// 바로 선 자리에서 오른쪽·아래로 한 칸 가면 센서에서 얼마나 가나 (점마다 [CameraFrame.sensorAt] 을 부르면 느리다).
class _Stride {
  factory(CameraFrame f) {
    final (x0, y0) = f.sensorAt(0, 0);
    final (xr, yr) = f.sensorAt(1, 0);
    final (xd, yd) = f.sensorAt(0, 1);
    return _Stride._(x0, y0, xr - x0, yr - y0, xd - x0, yd - y0);
  }
  const new _(this.ox, this.oy, this.ax, this.ay, this.bx, this.by);

  final int ox;
  final int oy;
  final int ax;
  final int ay;
  final int bx;
  final int by;
}
