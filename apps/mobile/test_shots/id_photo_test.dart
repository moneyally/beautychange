// 증명사진 눈 확인 (전체 시험에 안 들어감) — 앱의 만들기 길 그대로 (얼굴 점·사람 지도만 밖에서 뽑은 것).
//   FACES_JSON=… MASKS_JSON=… flutter test test_shots/id_photo_test.dart --update-goldens → test_shots/out/id_<사진>_<규격>_<배경>.jpg
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:beauty_engine/testing.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/storage/app_dirs.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/face_locator.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/id_photo/id_photo_maker.dart';
import 'package:beautychange/features/id_photo/person_mask.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test/support/fake_ai_api.dart';
import '../test/support/test_app.dart';

FaceGeometry _geom(Map<String, dynamic> g) {
  List<Offset> p(String k) => [
    for (final v in (g[k] as List? ?? const [])) Offset((v as List)[0] as double, v[1] as double),
  ];
  return FaceGeometry(
    oval: p('oval'),
    leftEye: p('leftEye'),
    rightEye: p('rightEye'),
    mouth: p('mouth'),
    upperLip: p('upperLip'),
    leftBrow: p('leftBrow'),
    rightBrow: p('rightBrow'),
    noseBottom: p('noseBottom'),
    leftCheek: p('leftCheek'),
    rightCheek: p('rightCheek'),
    innerUpperLip: p('innerUpperLip'),
    innerLowerLip: p('innerLowerLip'),
    leftBrowBottom: p('leftBrowBottom'),
    rightBrowBottom: p('rightBrowBottom'),
  );
}

class _Faces implements FaceLocator {
  new(this.faces);
  final List<FaceGeometry> faces;
  @override
  Future<List<FaceGeometry>> locate(ui.Image upright) async => faces;
}

class _Mask implements PersonSegmenter {
  new(this.mask);
  final PersonMask mask;
  @override
  Future<PersonMask?> segment(ui.Image upright) async => mask;
}

void main() {
  final facesJson = Platform.environment['FACES_JSON'];
  final masksJson = Platform.environment['MASKS_JSON'];
  testWidgets('증명사진', skip: facesJson == null || masksJson == null, (tester) async {
    await tester.runAsync(() async {
      final shots = (jsonDecode(File(facesJson!).readAsStringSync()) as List)
          .cast<Map<String, dynamic>>();
      final masks = jsonDecode(File(masksJson!).readAsStringSync()) as Map<String, dynamic>;
      final root = Directory.systemTemp.createTempSync('idp');
      final outDir = Directory('test_shots/out')..createSync(recursive: true);
      for (final MapEntry(key: file, value: values) in masks.entries) {
        final shot = shots.firstWhere((s) => s['file'] == file);
        final faces = FaceStore(
          _Faces([
            for (final f in shot['faces'] as List)
              _geom((f as Map)['geom'] as Map<String, dynamic>),
          ]),
        );
        final maker = IdPhotoMaker(
          faces: faces,
          segmenter: _Mask(PersonMask(256, 256, Uint8List.fromList((values as List).cast<int>()))),
          export: DartExporter(faces: faces).export,
          media: FakeMediaLibrary(),
          dirs: () async => AppDirs(root),
        );
        final s = (await maker.open(file))!;
        final name = file.split('/').last.replaceAll('.webp', '');
        for (final (spec, back, retouch, sheet) in [
          ('resume_3x4', IdBackdrop.white, 0, false),
          ('resume_3x4', IdBackdrop.sky, 30, false),
          ('passport', IdBackdrop.white, 60, false),
          ('resume_3x4', IdBackdrop.gray, 0, true),
        ]) {
          final def = builtInIdPhotos.firstWhere((d) => d.id == spec);
          final crop = s.autoCrop(def, back);
          final watch = Stopwatch()..start();
          final r = await maker.save(
            s,
            def,
            crop,
            backdrop: back,
            dpi: 300,
            maxKb: 0,
            retouch: retouch,
            sheet: sheet,
            toLibrary: false,
            album: '',
          );
          final bg = await maker.background(s, crop);
          // 눈 확인용 출력.
          // ignore: avoid_print
          print(
            '$name $spec ${back.name} ${watch.elapsedMilliseconds}ms 머리 '
            '${crop.headMm(s.head, def).toStringAsFixed(1)}mm 고개 ${s.turn.toStringAsFixed(0)}° '
            '배경 ${bg?.mean.toStringAsFixed(0)}±${bg?.spread.toStringAsFixed(0)} '
            '${checkIdPhoto(def, crop: crop, head: s.head, dpi: 300, background: bg, yaw: s.turn)}',
          );
          File((r as IdSaved).path)
              .copySync('${outDir.path}/id_${name}_${spec}_${sheet ? 'sheet' : back.name}.jpg');
        }
      }
    });
  });

  for (final (spec, make) in [('resume_3x4', false), ('passport', false), ('resume_3x4', true)]) {
    testWidgets(
      '맞추기 화면 $spec${make ? ' → AI' : ''}',
      skip: facesJson == null || masksJson == null,
      (tester) async {
        Future<void> font(String family, List<String> files) async {
          final loader = FontLoader(family);
          for (final f in files) {
            loader.addFont(Future.syncValue(ByteData.sublistView(File(f).readAsBytesSync())));
          }
          await loader.load();
        }

        await font('MaterialIcons', [
          '/opt/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
        ]);
        await font('Pretendard', [
          for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold'])
            'assets/fonts/Pretendard-$w.otf',
        ]);
        final shots = (jsonDecode(File(facesJson!).readAsStringSync()) as List)
            .cast<Map<String, dynamic>>();
        final masks = jsonDecode(File(masksJson!).readAsStringSync()) as Map<String, dynamic>;
        final file = masks.keys.firstWhere((k) => k.contains('yearbook'));
        final shot = shots.firstWhere((s) => s['file'] == file);
        tester.view.devicePixelRatio = 2;
        addTearDown(tester.view.resetDevicePixelRatio);
        final app = TestApp(
          settings: const AppSettings(
            onboardingDone: true,
            birthYear: 1998,
            language: 'ko',
            themeMode: AppThemeMode.light,
          ),
          faceLocator: _Faces([
            for (final f in shot['faces'] as List)
              _geom((f as Map)['geom'] as Map<String, dynamic>),
          ]),
          aiApi: FakeAiApi(),
          extraOverrides: [
            personSegmenterProvider.overrideWithValue(
              _Mask(PersonMask(256, 256, Uint8List.fromList((masks[file] as List).cast<int>()))),
            ),
          ],
        );
        await app.pump(tester);
        await tester.binding.setSurfaceSize(const Size(390, 1100));
        app.router.go(Routes.idPhotoWith(spec: spec, source: file));
        for (var i = 0; i < 60; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
          await tester.pump(const Duration(milliseconds: 50));
        }
        if (make) {
          await tester.binding.setSurfaceSize(const Size(390, 844));
          await tester.pump();
          await tester.ensureVisible(find.byKey(const ValueKey('idPhoto.aiMake')));
          await tester.pump();
          await tester.tap(find.byKey(const ValueKey('idPhoto.aiMake')));
          for (var i = 0; i < 20; i++) {
            await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
            await tester.pump(const Duration(milliseconds: 50));
          }
        }
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('out/14_id_${make ? 'ai' : 'edit'}_$spec.png'),
        );
      },
    );
  }
}
