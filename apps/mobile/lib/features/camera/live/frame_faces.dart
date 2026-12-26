import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beautychange/features/camera/fx/face_smooth.dart';
import 'package:beautychange/features/camera/live/camera_frame.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:flutter/painting.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';

/// 카메라 프레임에서 얼굴 윤곽 찾기 (반짝이 '얼굴 둘레'·'눈가'와 얼굴 효과 안내용). 시험은 가짜.
abstract interface class FrameFaceFinder {
  /// 바로 세운 프레임 0~1 좌표의 얼굴들 (화면에 보이는 거울과 같게).
  Future<List<FaceGeometry>> find(CameraFrame frame);

  /// 찍은 사진(바로 세운 것)에서. 못 하는 찾기면 빈 목록.
  Future<List<FaceGeometry>> still(ui.Image upright);

  Future<void> close();
}

/// 가장 큰 얼굴을 [f] 의 가운데 정사각형 그림([uprightSquareRgba]) 자리로. 없으면 null.
FaceGeometry? squareFaceOf(List<FaceGeometry> faces, CameraFrame f) {
  double tall(FaceGeometry g) {
    final ys = [for (final p in g.oval) p.dy];
    return ys.isEmpty ? 0 : ys.reduce(math.max) - ys.reduce(math.min);
  }

  if (faces.isEmpty) return null;
  final w = f.uprightWidth;
  final h = f.uprightHeight;
  final s = math.min(w, h);
  final big = faces.reduce((a, b) => tall(a) >= tall(b) ? a : b);
  return mapFace(big, (p) => Offset((p.dx * w - (w - s) / 2) / s, (p.dy * h - (h - s) / 2) / s));
}

/// ML Kit 얼굴 찾기를 프레임 바이트로 (google_mlkit_commons InputImage.fromBytes, 기기 안에서만).
///
/// 플러그인 문서: Android 는 nv21·회전 각도를 주고 점은 돌린 그림 좌표로 온다. iOS 는 bgra8888 이고 회전 값을 쓰지 않는다
/// (프레임이 이미 바로 서 있다). Android 전면은 프레임이 거울이 아니라서 화면과 맞추려고 x 를 뒤집는다.
///
/// 카메라를 닫을 때마다 [close] 하고, 다시 열면 새로 만든다 (닫은 검출기는 다시 못 쓴다).
class MlKitFrameFaceFinder implements FrameFaceFinder {
  FaceDetector? _detector;

  @override
  Future<List<FaceGeometry>> find(CameraFrame frame) async {
    final input = _inputOf(frame);
    if (input == null) return const [];
    final detector = _detector ??= FaceDetector(options: FaceDetectorOptions(enableContours: true));
    final faces = await detector.processImage(input);
    final w = frame.uprightWidth.toDouble();
    final h = frame.uprightHeight.toDouble();
    List<Offset> norm(FaceContour? c) => [
      for (final p in c?.points ?? const <math.Point<int>>[])
        Offset(frame.mirror ? 1 - p.x / w : p.x / w, p.y / h),
    ];
    return [
      for (final f in faces)
        FaceGeometry(
          oval: norm(f.contours[FaceContourType.face]),
          leftEye: norm(f.contours[FaceContourType.leftEye]),
          rightEye: norm(f.contours[FaceContourType.rightEye]),
          mouth: norm(f.contours[FaceContourType.lowerLipBottom]),
          upperLip: norm(f.contours[FaceContourType.upperLipTop]),
          leftBrow: norm(f.contours[FaceContourType.leftEyebrowTop]),
          rightBrow: norm(f.contours[FaceContourType.rightEyebrowTop]),
          noseBottom: norm(f.contours[FaceContourType.noseBottom]),
          leftCheek: norm(f.contours[FaceContourType.leftCheek]),
          rightCheek: norm(f.contours[FaceContourType.rightCheek]),
          innerUpperLip: norm(f.contours[FaceContourType.upperLipBottom]),
          innerLowerLip: norm(f.contours[FaceContourType.lowerLipTop]),
          leftBrowBottom: norm(f.contours[FaceContourType.leftEyebrowBottom]),
          rightBrowBottom: norm(f.contours[FaceContourType.rightEyebrowBottom]),
        ),
    ];
  }

  /// 사진은 편집기의 얼굴 찾기(FaceStore)가 더 꼼꼼하다.
  @override
  Future<List<FaceGeometry>> still(ui.Image upright) async => const [];

  static InputImage? _inputOf(CameraFrame f) {
    final format = switch (f.format) {
      FrameFormat.nv21 => InputImageFormat.nv21,
      FrameFormat.bgra8888 => InputImageFormat.bgra8888,
      // 세 칸 YUV 는 공식 예제도 받지 않는다 (nv21 로 연다).
      FrameFormat.yuv420 => null,
    };
    if (format == null || f.planes.isEmpty) return null;
    final rotation = switch (f.rotation) {
      90 => InputImageRotation.rotation90deg,
      180 => InputImageRotation.rotation180deg,
      270 => InputImageRotation.rotation270deg,
      _ => InputImageRotation.rotation0deg,
    };
    final bytes = f.planes.length == 1
        ? f.planes.first.bytes
        : Uint8List.fromList([for (final p in f.planes) ...p.bytes]);
    return InputImage.fromBytes(
      bytes: bytes,
      metadata: InputImageMetadata(
        size: ui.Size(f.width.toDouble(), f.height.toDouble()),
        rotation: rotation,
        format: format,
        bytesPerRow: f.planes.first.bytesPerRow,
      ),
    );
  }

  @override
  Future<void> close() async {
    final d = _detector;
    _detector = null;
    await d?.close();
  }
}
