import 'dart:io';
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/core/storage/app_dirs.dart';
import 'package:beautychange/features/collage/collage_maker.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/face_locator.dart';
import 'package:edit_core/edit_core.dart';
import 'package:material_ui/material_ui.dart';

/// 그림을 바로 돌려주는 가짜 만들기 (화면 시험용). 진짜 그리기는 collage_test '저장' 묶음.
class FakeMaker extends CollageMaker {
  new()
    : super(
        exporter: DartExporter(),
        faces: FaceStore(const NoFaceLocator()),
        dirs: () async => AppDirs(Directory.systemTemp),
      );

  final List<Collage> rendered = [];
  final Map<String, ({double x, double y})> focusAt = {};
  final Set<String> broken = {};
  int pictures = 0;
  bool fail = false;

  @override
  Future<ui.Image> picture(CollagePhoto p, {int longEdge = 0}) async {
    pictures++;
    if (broken.contains(p.path)) throw const EngineException(EngineErrorCode.decode, 'x');
    final rec = ui.PictureRecorder();
    ui.Canvas(rec).drawColor(const Color(0xFF3366AA), BlendMode.src);
    return rec.endRecording().toImageSync(60, 80);
  }

  @override
  Future<({double x, double y})?> focus(String path) async => focusAt[path];

  @override
  Future<String> render(
    Collage c, {
    required int longEdge,
    bool watermark = false,
    bool retouchedLabel = false,
  }) async {
    if (fail) throw StateError('x');
    rendered.add(c);
    return '/fake/collage.jpg';
  }
}
