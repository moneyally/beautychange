import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:google_mlkit_selfie_segmentation/google_mlkit_selfie_segmentation.dart';

/// 사람일 가능성 지도 (0~255). 그림보다 작을 수 있다 (모델 크기 그대로).
class PersonMask {
  const new(this.width, this.height, this.values);

  final int width;
  final int height;
  final Uint8List values;

  /// 0~1 자리의 값 (0~1), 사이는 부드럽게.
  double at(double u, double v) {
    if (u < 0 || v < 0 || u > 1 || v > 1) return 0;
    final x = (u * width - 0.5).clamp(0.0, width - 1.0);
    final y = (v * height - 0.5).clamp(0.0, height - 1.0);
    final (x0, y0) = (x.floor(), y.floor());
    final (x1, y1) = (x0 + 1 < width ? x0 + 1 : x0, y0 + 1 < height ? y0 + 1 : y0);
    final (fx, fy) = (x - x0, y - y0);
    final a = values[y0 * width + x0] * (1 - fx) + values[y0 * width + x1] * fx;
    final b = values[y1 * width + x0] * (1 - fx) + values[y1 * width + x1] * fx;
    return (a * (1 - fy) + b * fy) / 255;
  }

  /// [centerU] 근처 세로줄에서 사람이 시작하는 높이 (0~1). 없으면 null.
  double? topNear(double centerU, double halfWidth) {
    for (var y = 0; y < height; y++) {
      final v = (y + 0.5) / height;
      for (var i = -2; i <= 2; i++) {
        if (at(centerU + halfWidth * i / 2, v) >= 0.5) return v;
      }
    }
    return null;
  }
}

/// 바로 세운 그림에서 사람과 배경을 가른다. 기기 안에서만 — 사진을 밖으로 보내지 않는다 (CLAUDE.md 9장).
abstract interface class PersonSegmenter {
  Future<PersonMask?> segment(ui.Image upright);
}

/// 못 가르는 플랫폼: 배경 바꾸기가 숨는다.
class NoPersonSegmenter implements PersonSegmenter {
  const new();

  @override
  Future<PersonMask?> segment(ui.Image upright) async => null;
}

/// ML Kit 셀피 분리 (google_mlkit_selfie_segmentation 1.0.3, MIT). 얼굴 찾기와 같은 까닭으로 회전 없는 PNG 로 넘긴다.
class MlKitPersonSegmenter implements PersonSegmenter {
  const new();

  @override
  Future<PersonMask?> segment(ui.Image upright) async {
    final png = await upright.toByteData(format: ui.ImageByteFormat.png);
    if (png == null) return null;
    final dir = await Directory.systemTemp.createTemp('bc_person');
    final file = File('${dir.path}/person.png');
    // 모델 크기 그대로 받는다: 큰 그림에서 값 수백만 개를 목록으로 옮기면 메모리가 튄다. 키우기는 우리가 한다.
    final segmenter = SelfieSegmenter(mode: SegmenterMode.single, enableRawSizeMask: true);
    try {
      await file.writeAsBytes(png.buffer.asUint8List(), flush: true);
      final m = await segmenter.processImage(InputImage.fromFilePath(file.path));
      if (m == null || m.confidences.length < m.width * m.height) return null;
      return PersonMask(
        m.width,
        m.height,
        Uint8List.fromList([for (final c in m.confidences) (c * 255).round().clamp(0, 255)]),
      );
    } on Object {
      return null;
    } finally {
      await segmenter.close();
      await dir.delete(recursive: true).catchError((Object _) => dir);
    }
  }
}
