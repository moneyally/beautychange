import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/core/device/device_tier.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/storage/app_dirs.dart';
import 'package:beautychange/core/storage/library_saver.dart';
import 'package:beautychange/features/editor/live/auto_tone_sampler.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/face_locator.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 여러 장 보정이 사진 한 장에 하는 일: 재기 · 작은 그림 · 저장 (ADR 0052). 전부 기기 안에서, 늘 한 장씩.
class BatchMaker {
  new({
    required this.exporter,
    required this.engine,
    required this.faces,
    required this.tone,
    required this.saver,
    required this.dirs,
    required this.heat,
  });

  final DartExporter exporter;
  final RenderEngine engine;
  final FaceStore faces;
  final AutoToneSampler tone;
  final LibrarySaver saver;
  final Future<AppDirs> Function() dirs;

  /// 지금 발열 단계 0~3.
  final Future<int> Function() heat;

  static const thumbLongEdge = 320;

  /// 이 단계부터는 한 장 끝날 때마다 쉬었다 한다.
  static const hot = 2;
  static const cool = Duration(seconds: 3);

  Future<({List<FaceGeometry> faces, Map<String, int>? tone})> measure(String path) async {
    final found = await faces.facesFor(path);
    return (faces: found, tone: await tone.analyze(path));
  }

  Future<ui.Image> thumb(String path, RenderPlan plan) => exporter.image(
    ExportRequest(sourcePath: path, plan: plan, outPath: '', maxLongEdge: thumbLongEdge),
  );

  /// 한 장을 저장과 같은 그림으로 구워 보관함에. 못 넣으면 false.
  Future<bool> save(
    String path,
    RenderPlan plan, {
    required int? maxLongEdge,
    required bool watermark,
    required bool keepLocation,
    required bool withOriginal,
    required bool retouchedLabel,
    required String album,
  }) async {
    final d = await dirs();
    final out = '${(await d.exports).path}/batch_${DateTime.now().microsecondsSinceEpoch}.jpg';
    try {
      final made = await engine.export(
        ExportRequest(
          sourcePath: path,
          plan: plan,
          outPath: out,
          maxLongEdge: maxLongEdge ?? 0,
          watermark: watermark,
          keepLocation: keepLocation,
          retouchedLabel: retouchedLabel,
        ),
      );
      return await saver.save(
        made.path,
        album: album,
        keepLocation: keepLocation,
        original: withOriginal ? path : null,
      );
    } on Object {
      return false;
    } finally {
      // 보관함에 들어갔으니 앱 안에는 안 남긴다 (스무 장이면 금세 수십 MB).
      await d.discard(out);
    }
  }

  /// 폰이 뜨거우면 다음 장 전에 잠깐 쉰다.
  Future<void> rest() async {
    if (await heat() >= hot) await Future<void>.delayed(cool);
  }
}

final batchMakerProvider = Provider<BatchMaker>(
  (ref) => BatchMaker(
    exporter: ref.watch(dartExporterProvider),
    engine: ref.watch(renderEngineProvider),
    faces: ref.watch(faceStoreProvider),
    tone: ref.watch(autoToneProvider),
    saver: ref.watch(librarySaverProvider),
    dirs: () => ref.read(appDirsProvider.future),
    heat: () async => (await ref.read(deviceInfoSourceProvider).info()).thermalLevel,
  ),
);
