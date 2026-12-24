import 'dart:io';
import 'dart:math' show Point;
import 'dart:ui' as ui;

import 'package:beautychange/features/editor/live/face_locator.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:material_ui/material_ui.dart';

/// ML Kit 얼굴 윤곽 (기기 안에서 돈다, 사진을 밖으로 보내지 않음). ADR 0018.
///
/// 바로 세운 그림을 회전 정보 없는 PNG 로 잠깐 써서 넘긴다 — 원본 파일을 넘기면 플랫폼마다 EXIF 회전을
/// 다르게 다룰 수 있어 좌표가 미리보기와 어긋날 수 있다. 점은 넘긴 그림의 픽셀 좌표로 온다
/// (플러그인 Android `getContour().points`, iOS `contour.points` 그대로) → 그림 크기로 나눠 0~1.
/// 윤곽은 가장 눈에 띄는 얼굴 하나만 온다 (ML Kit 문서 setContourMode).
class MlKitFaceLocator implements FaceLocator {
  const new();

  @override
  Future<List<FaceGeometry>> locate(ui.Image upright) async {
    final png = await upright.toByteData(format: ui.ImageByteFormat.png);
    if (png == null) return const [];
    final dir = await Directory.systemTemp.createTemp('bc_face');
    final file = File('${dir.path}/face.png');
    final detector = FaceDetector(
      options: FaceDetectorOptions(
        enableContours: true,
        performanceMode: FaceDetectorMode.accurate,
      ),
    );
    try {
      await file.writeAsBytes(png.buffer.asUint8List(), flush: true);
      final faces = await detector.processImage(InputImage.fromFilePath(file.path));
      final w = upright.width.toDouble();
      final h = upright.height.toDouble();
      List<Offset> norm(FaceContour? c) => [
        for (final p in c?.points ?? const <Point<int>>[]) Offset(p.x / w, p.y / h),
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
    } finally {
      await detector.close();
      await dir.delete(recursive: true).catchError((Object _) => dir);
    }
  }
}
