import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_heal.dart';
import 'package:beautychange/features/editor/live/live_makeup.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:beautychange/features/editor/live/live_red.dart';

/// 바로 세운 그림에서 얼굴 윤곽을 찾는다 (0~1 좌표). 기기 안에서만 — 사진을 밖으로 보내지 않는다 (CLAUDE.md 9장).
/// 실제 구현은 ML Kit (mlkit_face_locator.dart), 시험은 가짜.
abstract interface class FaceLocator {
  Future<List<FaceGeometry>> locate(ui.Image upright);
}

/// 얼굴을 못 찾는 빌드·플랫폼 (플러그인이 없으면): 얼굴형 도구가 숨는다.
class NoFaceLocator implements FaceLocator {
  const new();

  @override
  Future<List<FaceGeometry>> locate(ui.Image upright) async => const [];
}

/// 사진마다 얼굴을 한 번만 찾아 기억한다 — 미리보기·저장·도구 보이기가 같은 결과를 쓴다.
class FaceStore {
  new(this.locator);

  final FaceLocator locator;
  final _found = <String, Future<List<FaceGeometry>>>{};

  /// 얼굴 찾기용 그림 긴 변. ML Kit 윤곽은 얼굴이 200×200 픽셀 이상이어야 잡힌다
  /// (developers.google.com/ml-kit/vision/face-detection/android 'Input image guidelines').
  static const detectLongEdge = 1280;

  /// 이미 찾은 결과 (아직이면 null). 화면이 기다리지 않고 바로 그릴 때.
  List<FaceGeometry>? cached(String path) => _done[path];
  final _done = <String, List<FaceGeometry>>{};

  /// 못 찾거나 오류면 빈 목록 (오류 화면 없이 얼굴형 도구만 숨는다).
  Future<List<FaceGeometry>> facesFor(String path) => _found.putIfAbsent(path, () async {
    List<FaceGeometry> faces;
    try {
      // Flutter 는 풀 때 EXIF 회전을 반영한다 (엔진 image_descriptor.h, 시험 ExifDataIsRespectedOnDecode)
      // → 미리보기·저장과 같은 바로 세운 그림 기준 좌표.
      final image = await decodePhoto(path, maxLongEdge: detectLongEdge);
      try {
        faces = await locator.locate(image);
        if (faces.isNotEmpty) {
          // 입술이 가려졌는지 한 번 재 둔다 (립이 손 위에 칠해지지 않게, ADR 0035).
          final px = await image.toByteData();
          if (px != null) {
            final rgba = px.buffer.asUint8List();
            faces = [for (final f in faces) _marked(f, rgba, image.width, image.height)];
          }
        }
      } finally {
        image.dispose();
      }
    } on Object {
      faces = const [];
    }
    _done[path] = faces;
    return faces;
  });
}

/// 사진 색으로 재는 표시: 입술이 가려졌나, 이가 보이나, 잡티는 어디인가. 입술이 가려졌으면(손) 치아도 찾지 않는다 — 손이 이처럼 보인다.
FaceGeometry _marked(FaceGeometry f, Uint8List rgba, int w, int h) {
  final covered = lipsCoveredIn(rgba, w, h, f);
  return f.withMarks(
    lipsCovered: covered,
    teeth: covered ? null : teethMaskIn(rgba, w, h, f),
    blemishes: blemishesIn(rgba, w, h, f),
    red: redMapIn(rgba, w, h, f),
  );
}
