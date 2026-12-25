import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/storage/app_dirs.dart';
import 'package:beautychange/core/storage/library_saver.dart';
import 'package:beautychange/features/batch/batch_maker.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// 재기·작은 그림만 바로 돌려주는 가짜 (화면 시험용). 저장 길은 진짜(가짜 엔진·가짜 보관함).
class FakeBatchMaker extends BatchMaker {
  new(Ref ref, this.script)
    : super(
        exporter: ref.watch(dartExporterProvider),
        engine: ref.watch(renderEngineProvider),
        faces: ref.watch(faceStoreProvider),
        tone: ref.watch(autoToneProvider),
        saver: ref.watch(librarySaverProvider),
        dirs: () => ref.read(appDirsProvider.future),
        heat: () async => script.heat,
      );

  final BatchScript script;

  @override
  Future<({List<FaceGeometry> faces, Map<String, int>? tone})> measure(String path) async =>
      (faces: script.faces[path] ?? const <FaceGeometry>[], tone: script.tone);

  @override
  Future<ui.Image> thumb(String path, RenderPlan plan) async {
    script.thumbs++;
    if (script.broken.contains(path)) throw const EngineException(EngineErrorCode.decode, 'x');
    final rec = ui.PictureRecorder();
    ui.Canvas(rec).drawColor(const Color(0xFF3366AA), BlendMode.src);
    return rec.endRecording().toImageSync(40, 60);
  }

  @override
  Future<void> rest() async {
    script.rests++;
    await script.onRest?.call();
  }
}

class BatchScript {
  final Map<String, List<FaceGeometry>> faces = {};
  final Set<String> broken = {};
  Map<String, int>? tone = const {'exposure': 20, 'contrast': 10};
  int heat = 0;
  int thumbs = 0;
  int rests = 0;
  Future<void> Function()? onRest;
}
