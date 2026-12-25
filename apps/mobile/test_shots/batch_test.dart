// 여러 장 보정 눈 확인 (전체 시험에 안 들어감) — 진짜 그리기 길로 화면을 찍는다.
//   OUT=<폴더> FACES_JSON=<얼굴 점> flutter test --no-pub test_shots/batch_test.dart --update-goldens
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/features/editor/live/face_locator.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test/support/test_app.dart';
import 'shot_kit.dart';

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

/// 사진을 재는 순서대로 얼굴을 돌려준다 (화면이 한 장씩 차례로 잰다).
class _Faces implements FaceLocator {
  new(this.faces);

  final List<List<FaceGeometry>> faces;
  int _at = 0;

  @override
  Future<List<FaceGeometry>> locate(ui.Image upright) async =>
      _at < faces.length ? faces[_at++] : const [];
}

void main() {
  final out = Platform.environment['OUT'];
  final json = Platform.environment['FACES_JSON'];

  testWidgets('화면', skip: out == null || json == null, (tester) async {
    await shotFonts();
    tester.view
      ..devicePixelRatio = 2
      ..physicalSize = const Size(390, 844) * 2;
    addTearDown(tester.view.reset);
    final dark = Platform.environment['DARK'] == '1';
    final known = {
      for (final s
          in (jsonDecode(File(json!).readAsStringSync()) as List).cast<Map<String, dynamic>>())
        (s['file'] as String).split('/').last: [
          for (final f in s['faces'] as List) _geom((f as Map)['geom'] as Map<String, dynamic>),
        ],
    };
    const names = [
      'ai_covers/cherry_blossom',
      'ai_covers/vintage_cafe_selfie',
      'ai_covers/snow_day',
      'samples/bouquet_face',
      'ai_covers/studio_profile',
    ];
    final app = TestApp(
      fullEngine: false,
      faceLocator: _Faces([for (final n in names) known['${n.split('/').last}.webp'] ?? const []]),
      settings: AppSettings(
        onboardingDone: true,
        birthYear: 2008,
        language: 'ko',
        themeMode: dark ? AppThemeMode.dark : AppThemeMode.light,
      ),
    );
    Future<void> bake([int turns = 20]) async {
      for (var i = 0; i < turns; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pump(const Duration(milliseconds: 60));
      }
    }

    Future<void> shot(String name) => expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('$out/batch_${dark ? 'dark_' : ''}$name.png'),
    );
    Future<void> tap(String key) async {
      final f = find.byKey(ValueKey(key));
      await tester.ensureVisible(f);
      await tester.tap(f);
      await bake();
    }

    await app.pump(tester);
    await tester.binding.setSurfaceSize(const Size(390, 844));
    app.router.go(Routes.batchWith([for (final n in names) File('assets/$n.webp').absolute.path]));
    await bake(30);
    await shot('1_open');
    await tap('editor.filter.${builtInFilters[2].id}');
    await shot('2_filter');
    await tap('batch.tab.beauty');
    await tester.tap(find.byType(Slider));
    await bake();
    await tap('batch.item.4');
    await shot('3_beauty');
  });
}
