import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beautychange/features/camera/live/camera_frame.dart';
import 'package:beautychange/features/camera/live/frame_faces.dart';
import 'package:beautychange/features/camera/live/live_report.dart';
import 'package:beautychange/features/camera/live/mesh_net.dart';
import 'package:beautychange/features/editor/live/face_patch.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:flutter/services.dart';

/// 얼굴 표면 점 478개를 카메라 프레임에서 찾는다 (기기 안에서만 — ADR 0062). 이 폰에서 못 켜면 [fallback] 으로 바꾼다
/// (윤곽에 기준 얼굴을 맞춰 같은 효과를 그린다). 떨림은 쓰는 쪽(1€ 필터)이 거른다.
class MeshFrameFaceFinder implements FrameFaceFinder {
  new({required this.fallback, this.open = _start});

  final FrameFaceFinder fallback;

  /// 모델을 여는 길 (시험이 '못 켜는 폰'을 흉내 낸다).
  final Future<MeshWorker> Function() open;

  static const finderAsset = 'assets/models/face_find.tflite';
  static const meshAsset = 'assets/models/face_mesh.tflite';

  Future<MeshWorker>? _worker;
  bool _broken = false;

  static Future<Uint8List> _bytes(String asset) async {
    final d = await rootBundle.load(asset);
    return d.buffer.asUint8List(d.offsetInBytes, d.lengthInBytes);
  }

  static Future<MeshWorker> _start() async =>
      await MeshWorker.start(await _bytes(finderAsset), await _bytes(meshAsset));

  @override
  Future<List<FaceGeometry>> find(CameraFrame frame) async =>
      await _run(frame) ?? await fallback.find(frame);

  @override
  Future<List<FaceGeometry>> still(ui.Image upright) async {
    if (_broken) return await fallback.still(upright);
    final data = await upright.toByteData();
    if (data == null) return const [];
    // 카메라 프레임과 같은 길로 (빨강·파랑 자리만 바꾼다).
    final px = data.buffer.asUint8List();
    for (var i = 0; i < px.length; i += 4) {
      final r = px[i];
      px[i] = px[i + 2];
      px[i + 2] = r;
    }
    final frame = CameraFrame(
      width: upright.width,
      height: upright.height,
      format: FrameFormat.bgra8888,
      planes: [FramePlane(px, bytesPerRow: upright.width * 4, bytesPerPixel: 4)],
    );
    return await _run(frame, fresh: true) ?? await fallback.still(upright);
  }

  /// 못 켜는 폰이면 null (그 뒤로는 계속 다른 찾기로).
  Future<List<FaceGeometry>?> _run(CameraFrame frame, {bool fresh = false}) async {
    if (_broken) return null;
    final opening = _worker ??= open();
    try {
      final found = await (await opening).find(frame, fresh: fresh);
      return [for (final (m, patch) in found) geometryOfMesh(m, patch: patch)];
    } on Object catch (e) {
      if (!identical(_worker, opening)) return const []; // 카메라를 닫는 중에 온 답.
      _broken = true;
      liveReport.meshTrouble = '$e';
      return null;
    }
  }

  @override
  Future<void> close() async {
    final opening = _worker;
    _worker = null;
    await opening?.then((w) => w.close(), onError: (Object _) {});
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
