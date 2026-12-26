// 얼굴 표면 점 478개를 이 기기가 진짜로 찾나 (ADR 0062). device_test 와 mesh_probe_main 이 같이 쓴다.
import 'dart:typed_data';
import 'dart:ui';

import 'package:beautychange/features/camera/fx/face_model.dart';
import 'package:beautychange/features/camera/live/camera_frame.dart';
import 'package:beautychange/features/camera/live/frame_faces.dart';
import 'package:beautychange/features/camera/live/mesh_faces.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';

Future<void> checkMesh(FacePhoto model, void Function(String) say) async {
  final finder = MeshFrameFaceFinder(fallback: _NoFallback());
  double off(FaceGeometry g) {
    final (a, b) = (g.mesh!, model.face.mesh!);
    var sum = 0.0;
    for (var i = 0; i < 468; i++) {
      sum += (Offset(a[i * 3], a[i * 3 + 1]) - Offset(b[i * 3], b[i * 3 + 1])).distance;
    }
    return sum / 468;
  }

  final rgba = (await model.image.toByteData())!.buffer.asUint8List();
  final first = Stopwatch()..start();
  final photo = await finder.still(model.image);
  say('MEASURE: 얼굴 점 첫 찾기 ${first.elapsedMilliseconds}ms · 어긋남 ${off(photo.single)}');
  _need(off(photo.single) < 0.012, '찍은 사진에서 얼굴 점이 어긋남');
  for (final (name, frame) in [
    ('아이폰 프레임', bgraFrame(rgba, model.image.width)),
    ('안드로이드 앞 카메라 프레임', nv21Frame(rgba, model.image.width)),
  ]) {
    final took = <int>[];
    late FaceGeometry g;
    for (var i = 0; i < 20; i++) {
      final w = Stopwatch()..start();
      g = (await finder.find(frame)).single;
      took.add(w.elapsedMicroseconds);
    }
    took.sort();
    say(
      'MEASURE: 얼굴 점 $name 가운데 ${(took[10] / 1000).toStringAsFixed(1)}ms · 어긋남 ${off(g).toStringAsFixed(4)}',
    );
    _need(off(g) < 0.015, '$name 에서 얼굴 점이 어긋남');
  }
  await finder.close();
}

/// `expect` 는 시험 틀 밖(mesh_probe_main)에서 부르면 그 자체로 터진다.
void _need(bool ok, String why) => ok ? null : throw StateError(why);

/// 얼굴 점 부품이 정말 도는지 보려고, 다른 찾기로 새면 바로 실패한다.
class _NoFallback implements FrameFaceFinder {
  @override
  Future<List<FaceGeometry>> find(CameraFrame frame) => throw StateError('얼굴 점 부품이 안 켜짐');

  @override
  Future<List<FaceGeometry>> still(Image upright) => throw StateError('얼굴 점 부품이 안 켜짐');

  @override
  Future<void> close() async {}
}

CameraFrame bgraFrame(Uint8List rgba, int side) {
  final px = Uint8List(rgba.length);
  for (var i = 0; i < px.length; i += 4) {
    px[i] = rgba[i + 2];
    px[i + 1] = rgba[i + 1];
    px[i + 2] = rgba[i];
    px[i + 3] = 255;
  }
  return CameraFrame(
    format: FrameFormat.bgra8888,
    width: side,
    height: side,
    planes: [FramePlane(px, bytesPerRow: side * 4, bytesPerPixel: 4)],
  );
}

/// 안드로이드 앞 카메라가 주는 모양: 옆으로 누운 NV21 + 거울.
CameraFrame nv21Frame(Uint8List rgba, int side) {
  final px = Uint8List(side * side * 3 ~/ 2);
  final frame = CameraFrame(
    format: FrameFormat.nv21,
    width: side,
    height: side,
    rotation: 270,
    mirror: true,
    planes: [FramePlane(px, bytesPerRow: side)],
  );
  int byte(double v) => v.round().clamp(0, 255);
  for (var y = 0; y < side; y++) {
    for (var x = 0; x < side; x++) {
      final i = (y * side + x) * 4;
      final (r, g, b) = (rgba[i], rgba[i + 1], rgba[i + 2]);
      final luma = 0.299 * r + 0.587 * g + 0.114 * b;
      final (sx, sy) = frame.sensorAt(x, y);
      px[sy * side + sx] = byte(luma);
      if (sx.isEven && sy.isEven) {
        final c = side * side + (sy ~/ 2) * side + sx;
        px[c] = byte(128 + 0.713 * (r - luma));
        px[c + 1] = byte(128 + 0.564 * (b - luma));
      }
    }
  }
  return frame;
}
