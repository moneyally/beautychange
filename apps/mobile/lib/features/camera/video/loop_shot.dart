import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:beautychange/features/camera/live/camera_frame.dart';
import 'package:beautychange/features/camera/video/video_shot.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_effects.dart';

/// 왔다갔다 찍기 (ADR 0063): 짧은 순간의 장면 몇 장을 앞으로 갔다가 되돌아오게 이어 붙인 소리 없는 영상.

/// 셔터를 누르고 있는 동안 모으고, 떼거나 이만큼 차면 끝난다 (오너 2026-12-26). 더 길면 돌아오는 데도 오래 걸려 지루하다.
const loopMost = Duration(seconds: 2);

/// 타이머를 켰거나 화면 읽기로 누르면 손 떼고 저절로 이만큼. 1.2초면 머리 넘기기·뛰기·브이 한 번이 들어간다.
const loopTake = Duration(milliseconds: 1200);

/// 장면을 모으는 간격.
const loopEvery = Duration(milliseconds: 50);

/// 이보다 적게 모이면 뚝뚝 끊겨서 영상이라고 할 수 없다. 일찍 떼도 이만큼은 채운다 (0.3초).
const loopLeast = 6;

/// 찍은 것보다 이만큼 빠르게 돈다 (통통 튀는 느낌).
const _faster = 1.5;

/// 보여 줄 차례: 0 1 2 3 2 1 | 0 1 2 3 2 1 … 양 끝을 두 번 보여 주지 않아서 멈칫하지 않는다.
List<int> loopOrder(int n, {int rounds = 3}) {
  if (n < 2) return [for (var i = 0; i < n; i++) i];
  final once = [for (var i = 0; i < n; i++) i, for (var i = n - 2; i > 0; i--) i];
  return [for (var r = 0; r < rounds; r++) ...once];
}

/// 1초에 몇 장으로 돌릴까: 실제로 모인 빠르기의 1.5배, 15~30장.
int loopFps(int n, Duration took) {
  final per = (n - 1) / math.max(took.inMicroseconds / 1e6, 1e-3);
  return (per * _faster).round().clamp(15, 30);
}

/// 장면마다 잰 얼굴·반짝이를 완성된 영상의 시각으로 옮긴다.
OverlayTrack loopTrack(
  List<int> order,
  int fps, {
  List<List<FaceGeometry>> faces = const [],
  List<List<SparklePoint>> sparkles = const [],
}) {
  final from = DateTime.utc(2026);
  DateTime at(int k) => from.add(Duration(microseconds: k * 1000000 ~/ fps));
  final track = OverlayTrack();
  for (final (k, i) in order.indexed) {
    if (i < faces.length) track.addFaces(at(k), faces[i]);
    if (i < sparkles.length) track.addSparkles(at(k), sparkles[i]);
  }
  return track..close(at(order.length));
}

/// 나가는 장면 크기: 화면 비율로 가운데를 자르고 16 의 배수로 (그것만 받는 영상 부품을 쓰는 폰이 있다). 자투리는 양쪽에서 똑같이 뺀다.
({int x, int y, int w, int h}) loopCrop(CameraFrame f, double aspect) {
  final c = centerCrop(f.uprightWidth, f.uprightHeight, aspect);
  final (w, h) = (c.w & ~15, c.h & ~15);
  return (x: c.x + (c.w - w) ~/ 2, y: c.y + (c.h - h) ~/ 2, w: w, h: h);
}

/// 카메라 장면 → 바로 세워 자른 NV12 (BT.709 좁은 범위, 동영상이 쓰는 색). 화면이 안 끊기게 딴 일꾼에서.
Future<Uint8List> loopFrame(CameraFrame f, double aspect) =>
    Isolate.run(() => nv12Of(f, loopCrop(f, aspect)));

Uint8List nv12Of(CameraFrame f, ({int x, int y, int w, int h}) c) {
  final (w, h) = (c.w, c.h);
  final out = Uint8List(w * h * 3 ~/ 2);
  // 바로 선 자리에서 한 칸 가면 센서에서 얼마나 가나 (점마다 함수를 부르면 느리다).
  final (x0, y0) = f.sensorAt(c.x, c.y);
  final (xr, yr) = f.sensorAt(c.x + 1, c.y);
  final (xd, yd) = f.sensorAt(c.x, c.y + 1);
  final (ax, ay, bx, by) = (xr - x0, yr - y0, xd - x0, yd - y0);
  var uv = w * h;
  int byte(int v) => v < 0 ? 0 : (v > 255 ? 255 : v);
  // 65536 배 정수로: 좁은 범위(219·224/255)까지 한 번에.
  const one = 65536;
  const half = one ~/ 2;
  if (f.format == FrameFormat.nv21) {
    final px = f.planes[0].bytes;
    final row = f.planes[0].bytesPerRow;
    final colors = f.width * f.height;
    // 카메라 색(BT.601 넓은 범위)에서 바로. 밝기 = Y − 0.118188U − 0.212685V.
    const s = 219 / 255 * one;
    const t = 224 / 255 * one;
    final kY = s.round();
    final kYu = (-0.118188 * s).round();
    final kYv = (-0.212685 * s).round();
    final kBu = (1.890188 / 1.8556 * t).round();
    final kBv = (0.212685 / 1.8556 * t).round();
    final kRv = (1.614685 / 1.5748 * t).round();
    final kRu = (0.118188 / 1.5748 * t).round();
    for (var y = 0; y < h; y++) {
      var sx = x0 + bx * y;
      var sy = y0 + by * y;
      final even = y.isEven;
      for (var x = 0; x < w; x++, sx += ax, sy += ay) {
        final i = colors + (sy >> 1) * f.width + (sx & ~1);
        final v = px[i] - 128;
        final u = px[i + 1] - 128;
        out[y * w + x] = byte(16 + ((px[sy * row + sx] * kY + u * kYu + v * kYv + half) >> 16));
        if (even && x.isEven) {
          out[uv++] = byte(128 + ((u * kBu + v * kBv + half) >> 16));
          out[uv++] = byte(128 + ((v * kRv + u * kRu + half) >> 16));
        }
      }
    }
    return out;
  }
  for (var y = 0; y < h; y++) {
    var sx = x0 + bx * y;
    var sy = y0 + by * y;
    final even = y.isEven;
    for (var x = 0; x < w; x++, sx += ax, sy += ay) {
      final (r, g, b) = f.rgbAt(sx, sy);
      out[y * w + x] = byte(16 + ((r * 11966 + g * 40254 + b * 4064 + half) >> 16));
      if (even && x.isEven) {
        out[uv++] = byte(128 + ((-r * 6596 - g * 22189 + b * 28785 + half) >> 16));
        out[uv++] = byte(128 + ((r * 28785 - g * 26145 - b * 2640 + half) >> 16));
      }
    }
  }
  return out;
}
