import 'dart:io';
import 'dart:math' show Point;
import 'dart:ui' as ui;

import 'package:beautychange/features/editor/live/face_locator.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:material_ui/material_ui.dart';

/// 사진 하나에서 다루는 얼굴 수 상한 (큰 얼굴부터). 얼굴마다 윤곽을 한 번씩 더 재니 시간·발열을 막으려고.
const maxFaces = 8;

/// 얼굴 하나를 다시 잴 때 자르는 칸 (그림 픽셀, 그림 안쪽). 턱·이마가 잘리지 않게 둘레를 넉넉히 둔다.
Rect faceCropRect(Rect box, Size image) => Rect.fromCenter(
  center: box.center,
  width: box.width * 1.5,
  height: box.height * 1.5,
).intersect(Offset.zero & image);

/// 잘라서 다시 잴 때 그림 긴 변. 윤곽은 얼굴이 200×200 픽셀 이상이어야 잡힌다 (ML Kit 안내
/// 'Input image guidelines') → 작은 얼굴은 키우고, 큰 얼굴은 줄여 시간을 아낀다.
const faceCropLongEdge = 640.0;

/// 큰 얼굴부터 [maxFaces] 개.
List<Rect> biggestFaces(List<Rect> boxes) => ([
  ...boxes,
]..sort((a, b) => (b.width * b.height).compareTo(a.width * a.height))).take(maxFaces).toList();

/// ML Kit 얼굴 윤곽 (기기 안에서 돈다, 사진을 밖으로 보내지 않음). ADR 0018.
///
/// 바로 세운 그림을 회전 정보 없는 PNG 로 잠깐 써서 넘긴다 — 원본 파일을 넘기면 플랫폼마다 EXIF 회전을
/// 다르게 다룰 수 있어 좌표가 미리보기와 어긋날 수 있다. 점은 넘긴 그림의 픽셀 좌표로 온다
/// (플러그인 Android `getContour().points`, iOS `contour.points` 그대로) → 그림 크기로 나눠 0~1.
///
/// 윤곽은 가장 눈에 띄는 얼굴 하나만 온다 (ML Kit 문서 setContourMode). 그래서 여러 명이면 (ADR 0037)
/// 먼저 얼굴 칸을 모두 찾고, 얼굴마다 잘라 윤곽을 따로 잰다. 한 명이면 예전처럼 사진 전체에서 한 번.
class MlKitFaceLocator implements FaceLocator {
  const new();

  @override
  Future<List<FaceGeometry>> locate(ui.Image upright) async {
    final dir = await Directory.systemTemp.createTemp('bc_face');
    final finder = FaceDetector(
      // 단체 사진의 작은 얼굴까지: 머리 폭이 사진 폭의 5% 이상 (기본 10%).
      options: FaceDetectorOptions(minFaceSize: 0.05, performanceMode: FaceDetectorMode.accurate),
    );
    final tracer = FaceDetector(
      options: FaceDetectorOptions(
        enableContours: true,
        performanceMode: FaceDetectorMode.accurate,
      ),
    );
    try {
      final whole = await _write(upright, '${dir.path}/face.png');
      if (whole == null) return const [];
      final size = Size(upright.width.toDouble(), upright.height.toDouble());
      final boxes = biggestFaces([
        for (final f in await finder.processImage(InputImage.fromFilePath(whole))) f.boundingBox,
      ]);
      if (boxes.length <= 1) {
        return [
          for (final f in await tracer.processImage(InputImage.fromFilePath(whole)))
            _geometry(f, Offset.zero & size, size, size),
        ];
      }
      final out = <FaceGeometry>[];
      for (final (i, box) in boxes.indexed) {
        final area = faceCropRect(box, size);
        if (area.width < 8 || area.height < 8) continue;
        final k = faceCropLongEdge / area.longestSide;
        final cut = await _cut(upright, area, (area.width * k).round(), (area.height * k).round());
        try {
          final path = await _write(cut, '${dir.path}/face$i.png');
          if (path == null) continue;
          final cutSize = Size(cut.width.toDouble(), cut.height.toDouble());
          // 옆 사람이 같이 잘려 들어와도 이 칸의 얼굴만: 가운데가 원래 찾은 칸 안에 있는 것.
          for (final f in await tracer.processImage(InputImage.fromFilePath(path))) {
            final g = _geometry(f, area, cutSize, size);
            if (!g.usable) continue;
            final c = g.center;
            if (!box.contains(Offset(c.dx * size.width, c.dy * size.height))) continue;
            out.add(g);
            break;
          }
        } finally {
          cut.dispose();
        }
      }
      return out;
    } finally {
      await finder.close();
      await tracer.close();
      await dir.delete(recursive: true).catchError((Object _) => dir);
    }
  }

  static Future<String?> _write(ui.Image image, String path) async {
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    if (png == null) return null;
    await File(path).writeAsBytes(png.buffer.asUint8List(), flush: true);
    return path;
  }

  static Future<ui.Image> _cut(ui.Image image, Rect area, int w, int h) async {
    final rec = ui.PictureRecorder();
    Canvas(rec).drawImageRect(
      image,
      area,
      Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      Paint()..filterQuality = FilterQuality.medium,
    );
    final pic = rec.endRecording();
    final out = await pic.toImage(w, h);
    pic.dispose();
    return out;
  }

  /// [area](사진 픽셀)를 [cut] 크기로 잘라 잰 점 → 사진 전체([whole]) 0~1.
  static FaceGeometry _geometry(Face f, Rect area, Size cut, Size whole) {
    List<Offset> norm(FaceContourType type) => [
      for (final p in f.contours[type]?.points ?? const <Point<int>>[])
        cropToWhole(Offset(p.x.toDouble(), p.y.toDouble()), area, cut, whole),
    ];
    return FaceGeometry(
      oval: norm(FaceContourType.face),
      leftEye: norm(FaceContourType.leftEye),
      rightEye: norm(FaceContourType.rightEye),
      mouth: norm(FaceContourType.lowerLipBottom),
      upperLip: norm(FaceContourType.upperLipTop),
      leftBrow: norm(FaceContourType.leftEyebrowTop),
      rightBrow: norm(FaceContourType.rightEyebrowTop),
      noseBottom: norm(FaceContourType.noseBottom),
      leftCheek: norm(FaceContourType.leftCheek),
      rightCheek: norm(FaceContourType.rightCheek),
      innerUpperLip: norm(FaceContourType.upperLipBottom),
      innerLowerLip: norm(FaceContourType.lowerLipTop),
      leftBrowBottom: norm(FaceContourType.leftEyebrowBottom),
      rightBrowBottom: norm(FaceContourType.rightEyebrowBottom),
    );
  }
}

/// 잘라 낸 그림의 점 → 사진 전체 0~1.
Offset cropToWhole(Offset p, Rect area, Size cut, Size whole) => Offset(
  (area.left + p.dx * area.width / cut.width) / whole.width,
  (area.top + p.dy * area.height / cut.height) / whole.height,
);
