import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'dart:ui' show Offset;

import 'package:beautychange/features/camera/live/camera_frame.dart';
import 'package:beautychange/features/camera/live/frame_faces.dart';
import 'package:beautychange/features/editor/live/face_patch.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:mediapipe_face_mesh/mediapipe_face_mesh.dart';

/// 얼굴 표면 점 478개를 카메라 프레임에서 찾는다 (MediaPipe Face Landmarker, 기기 안에서만 — ADR 0062).
///
/// 찾기는 딴 일꾼(isolate)에서 해서 화면이 안 끊긴다. 한 번 찾은 얼굴은 따라가기만 해서 싸다.
/// 떨림 거르개는 끈다 — 우리 것([FrameFaceFinder] 를 쓰는 쪽의 1€)과 두 번 걸리면 늦어진다.
/// 이 폰에서 못 켜면 [fallback] 으로 바꾼다 (입체 효과만 안 보인다).
class MeshFrameFaceFinder implements FrameFaceFinder {
  new({required this.fallback});

  final FrameFaceFinder fallback;

  /// 한 화면에서 효과를 입힐 사람 수.
  static const maxFaces = 3;

  FaceMeshIsolatePipeline? _pipe;
  Future<FaceMeshIsolatePipeline>? _opening;
  bool _broken = false;

  static Future<FaceMeshInferencePipeline> _create(int faces) async => FaceMeshInferencePipeline(
    detector: await FaceDetectorProcessor.create(maxResults: faces, threads: 2),
    mesh: await FaceMeshProcessor.create(threads: 2),
    landmarkSmoothing: null,
  );

  @override
  Future<List<FaceGeometry>> find(CameraFrame frame) async {
    final input = _broken ? null : _inputOf(frame);
    if (input == null) return await fallback.find(frame);
    final (w, h) = (frame.uprightWidth, frame.uprightHeight);
    final found = await _run(
      input,
      rotation: frame.rotation,
      mirror: frame.mirror,
      colorAt: (x, y) {
        final (sx, sy) = frame.sensorAt((x * w).floor(), (y * h).floor());
        return frame.rgbAt(sx, sy);
      },
    );
    return found ?? await fallback.find(frame);
  }

  @override
  Future<List<FaceGeometry>> still(ui.Image upright) async {
    if (_broken) return await fallback.still(upright);
    final data = await upright.toByteData();
    if (data == null) return const [];
    final px = data.buffer.asUint8List();
    final (w, h) = (upright.width, upright.height);
    final found = await _run(
      FaceMeshImage(pixels: px, width: w, height: h),
      colorAt: (x, y) {
        final i = ((y * h).floor() * w + (x * w).floor()) * 4;
        return (px[i], px[i + 1], px[i + 2]);
      },
    );
    return found ?? await fallback.still(upright);
  }

  /// 못 켜는 폰이면 null (그 뒤로는 계속 다른 찾기로).
  Future<List<FaceGeometry>?> _run(
    FaceMeshFrame input, {
    required (int, int, int) Function(double x, double y) colorAt,
    int rotation = 0,
    bool mirror = false,
  }) async {
    try {
      final pipe = _pipe ??= await (_opening ??= FaceMeshIsolatePipeline.spawn(_create, maxFaces));
      final found = await pipe.processMultiFace(
        input,
        maxMeshFaces: maxFaces,
        rotationDegrees: rotation,
        mirrorHorizontal: mirror,
      );
      return [
        for (final f in found.faces)
          if (Float32List.fromList([
                for (final p in f.mesh.landmarks) ...[p.x, p.y, p.z],
              ])
              case final m)
            geometryOfMesh(m, patch: FacePatch.of(m, colorAt)),
      ];
    } on Object {
      if (_pipe?.isClosed ?? false) return const []; // 카메라를 닫는 중에 온 답.
      _broken = true;
      return null;
    }
  }

  static FaceMeshFrame? _inputOf(CameraFrame f) => switch (f.format) {
    FrameFormat.nv21 => FaceMeshNv21Image.tryFromSinglePlane(
      bytes: f.planes.first.bytes,
      width: f.width,
      height: f.height,
      bytesPerRow: f.planes.first.bytesPerRow,
    ),
    FrameFormat.bgra8888 => FaceMeshImage(
      pixels: f.planes.first.bytes,
      width: f.width,
      height: f.height,
      pixelFormat: FaceMeshPixelFormat.bgra,
      bytesPerRow: f.planes.first.bytesPerRow,
    ),
    FrameFormat.yuv420 => null,
  };

  @override
  Future<void> close() async {
    final pipe =
        _pipe ?? await _opening?.then<FaceMeshIsolatePipeline?>((p) => p, onError: (_) => null);
    _pipe = null;
    _opening = null;
    await (pipe?.close() ?? Future<void>.value());
    await fallback.close();
  }
}

/// 표면 점 → 우리가 쓰는 윤곽 (눈·입술·눈썹·테두리…). 점 번호는 MediaPipe face mesh 의 부위 목록.
FaceGeometry geometryOfMesh(Float32List m, {FacePatch? patch}) {
  List<Offset> at(List<int> ids) => [for (final i in ids) Offset(m[i * 3], m[i * 3 + 1])];
  return FaceGeometry(
    oval: at(_oval),
    leftEye: at(_eyeL),
    rightEye: at(_eyeR),
    mouth: at(_lowerOut),
    upperLip: at(_upperOut),
    leftBrow: at(_browL),
    rightBrow: at(_browR),
    noseBottom: at(const [98, 2, 327]),
    leftCheek: at(const [50]),
    rightCheek: at(const [280]),
    innerUpperLip: at(_upperIn),
    innerLowerLip: at(_lowerIn),
    leftBrowBottom: at(_browLowL),
    rightBrowBottom: at(_browLowR),
    mesh: m,
    patch: patch,
  );
}

const _oval = [
  10, 338, 297, 332, 284, 251, 389, 356, 454, 323, 361, 288, 397, 365, 379, 378, 400, 377, //
  152, 148, 176, 149, 150, 136, 172, 58, 132, 93, 234, 127, 162, 21, 54, 103, 67, 109,
];
const _eyeL = [33, 246, 161, 160, 159, 158, 157, 173, 133, 155, 154, 153, 145, 144, 163, 7];
const _eyeR = [362, 398, 384, 385, 386, 387, 388, 466, 263, 249, 390, 373, 374, 380, 381, 382];
const _upperOut = [61, 185, 40, 39, 37, 0, 267, 269, 270, 409, 291];
const _lowerOut = [61, 146, 91, 181, 84, 17, 314, 405, 321, 375, 291];
const _upperIn = [78, 191, 80, 81, 82, 13, 312, 311, 310, 415, 308];
const _lowerIn = [78, 95, 88, 178, 87, 14, 317, 402, 318, 324, 308];
const _browL = [70, 63, 105, 66, 107];
const _browLowL = [46, 53, 52, 65, 55];
const _browR = [336, 296, 334, 293, 300];
const _browLowR = [285, 295, 282, 283, 276];
