// 화면 캡처 (디자인 점검용). 평소 `flutter test` 에는 안 들어간다 (test/ 밖).
//   flutter test test_shots/screens_test.dart --update-goldens --dart-define=SHOT_FONT=<글꼴 폴더>
// 결과: test_shots/out/<이름>.png (저장소에 안 넣음).
import 'dart:io';

import 'package:beauty_engine/testing.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/features/ai/ai_erase_page.dart';
import 'package:beautychange/features/ai/ai_thread.dart';
import 'package:beautychange/features/camera/fx/face_model.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:beautychange/features/templates/filter_thumbs.dart';
import 'package:beautychange/features/templates/template_shelf.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import '../test/support/fake_ai_api.dart';
import '../test/support/test_app.dart';

const _fontDir = String.fromEnvironment('SHOT_FONT');

/// 다른 기기 크기로 찍기: --dart-define=SHOT_SIZE=1032x1376 (논리 점). 결과 이름 끝에 크기가 붙는다.
const _shotSize = String.fromEnvironment('SHOT_SIZE');

/// 어두운 화면으로 찍기: --dart-define=SHOT_DARK=true (결과 이름 끝에 _dark).
const _dark = bool.fromEnvironment('SHOT_DARK');

Future<void> _load(String family, List<String> files) async {
  final loader = FontLoader(family);
  for (final f in files) {
    final bytes = File(f).readAsBytesSync();
    loader.addFont(Future.syncValue(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

final _shots = <(String, String, bool)>[
  ('01_home', Routes.home, false),
  ('02_templates', Routes.templates, false),
  ('03_projects', Routes.projects, false),
  ('04_my', Routes.my, false),
  ('05_settings', Routes.settings, false),
  ('06_camera', Routes.camera, false),
  ('06b_camera_filter', Routes.camera, false),
  ('07_paywall', Routes.paywall, false),
  ('08_ai_template', Routes.aiTemplateWith('film_couple'), false),
  ('08b_ai_template_one', Routes.aiTemplateWith('studio_profile'), false),
  ('09_ai_job', Routes.aiJobWith('j-run'), false),
  ('10_ai_history', Routes.aiHistory, false),
  ('11_onboarding', Routes.onboarding, true),
  ('11b_age', Routes.onboarding, true),
  ('12_ai_erase', Routes.aiEraseWith('/fake/sample.jpg'), false),
  ('13_id_photo', Routes.idPhoto, false),
  ('14_ai_tab', Routes.ai, false),
  ('14b_ai_drawer', Routes.ai, false),
  ('14c_ai_making', Routes.ai, false),
  ('15_login', Routes.emailLogin, false),
  ('16_ai_result', Routes.aiResultWith('j-done'), false),
];

void main() {
  setUpAll(() async {
    final cache =
        '${Platform.environment['FLUTTER_ROOT'] ?? '/opt/flutter'}/bin/cache/artifacts/material_fonts';
    await _load('MaterialIcons', ['$cache/MaterialIcons-Regular.otf']);
    // 앱에 넣은 글꼴 그대로 (assets/fonts, design_tokens.json font).
    await _load('Pretendard', [
      for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) 'assets/fonts/Pretendard-$w.otf',
    ]);
    // 큰 제목 명조 (design_tokens.json font.heading).
    await _load('GowunBatang', ['assets/fonts/decor/GowunBatang.ttf']);
    if (_fontDir.isNotEmpty) await _load('Roboto', ['$_fontDir/Pretendard-Regular.otf']);
  });

  for (final (name, location, onboarding) in _shots) {
    testWidgets(name, (tester) async {
      tester.platformDispatcher.localesTestValue = const [Locale('ko', 'KR')];
      tester.platformDispatcher.localeTestValue = const Locale('ko', 'KR');
      addTearDown(tester.platformDispatcher.clearLocalesTestValue);
      addTearDown(tester.platformDispatcher.clearLocaleTestValue);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.resetDevicePixelRatio);
      final t = DateTime(2026, 12, 20);
      // 카드 그림은 화면을 띄우기 전에 진짜 시간으로 다 구워 둔다 (화면 안에서 시작한 굽기는 시험 시계에 묶여 안 끝난다).
      final thumbs = FilterThumbs(luts: LutCache());
      FacePhoto? model;
      await tester.runAsync(() async {
        await thumbs.sample();
        if (name == '02_templates' || name.startsWith('06')) {
          for (final f in builtInFilters.take(24)) {
            await thumbs.of(f);
          }
        }
        if (name == '01_home') {
          for (final c in builtInCameras) {
            await thumbs.ofCamera(c, sample: c.sample);
          }
        }
        if (name == '07_paywall') {
          // 견본 얼굴 (PRO 얼굴 효과를 그릴 사진).
          model = await ProviderContainer().read(faceModelProvider.future);
        }
      });
      final app = TestApp(
        settings: AppSettings(
          onboardingDone: !onboarding,
          birthYear: 1998,
          themeMode: _dark ? AppThemeMode.dark : AppThemeMode.light,
        ),
        projects: [
          for (var i = 0; i < 5; i++)
            Project(
              id: 'p$i',
              sourcePath:
                  '${Directory.current.path}/assets/samples/${const ['path_back', 'cup_scarf', 'cat_nap', 'tulips', 'beach_dusk'][i]}.webp',
              stack: EditStack.empty,
              createdAt: t,
              updatedAt: t.subtract(Duration(days: i)),
            ),
        ],
        aiApi: FakeAiApi(),
        gallery: FakePhotoGallery(count: 12),
        extraPrefs: {'ai.consent.v1': true},
        // 지우기 화면엔 견본 사진(가상 인물)을 띄운다.
        extraOverrides: [
          filterThumbsProvider.overrideWithValue(thumbs),
          if (model case final m?) faceModelProvider.overrideWith((_) => m),
          aiErasePhotoLoaderProvider.overrideWithValue(
            (_) async => img.encodePng(
              img.decodeWebP(File('assets/brand/filter_sample.webp').readAsBytesSync())!,
            ),
          ),
        ],
      );
      await app.pump(tester);
      // 템플릿 탭은 아래까지 길게 찍는다 (묶음 줄 전부 보이게).
      final tall = name == '02_templates' || name == '01_home';
      final custom = _shotSize.split('x').map(double.tryParse).toList();
      final size = custom.length == 2 && custom.every((v) => v != null)
          ? Size(custom[0]!, custom[1]!)
          : Size(390, tall ? 2000 : 844);
      await tester.binding.setSurfaceSize(size);
      if (!onboarding) app.router.go(location);
      if (onboarding) {
        // 사진 풀기 → 카메라 입히기가 진짜 시간과 화면 시간을 오가며 돈다.
        for (var i = 0; i < 40; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
          await tester.pump(const Duration(milliseconds: 20));
        }
      }
      for (var i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      // 표지 사진(에셋)은 진짜 시간에 풀린다. 다 풀린 뒤 한 번 더 그린다.
      await tester.runAsync(() async {
        for (final e in find.byType(Image).evaluate()) {
          final image = (e.widget as Image).image;
          final asset = image is ResizeImage ? image.imageProvider : image;
          if (asset is! AssetImage) continue;
          await precacheImage(image, e).timeout(const Duration(seconds: 10));
        }
      });
      if (name == '11b_age') {
        await tester.tap(find.byType(FilledButton));
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }
      if (name == '12_ai_erase') {
        // 한 번 칠한 모습까지.
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
        await tester.pump();
        await tester.dragFrom(
          tester.getCenter(find.byKey(const ValueKey('ai.erase.canvas'))) - const Offset(60, 0),
          const Offset(120, 30),
        );
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }
      if (name == '14c_ai_making') {
        // 템플릿에서 보낸 작업을 대화가 이어받아 그리는 중 + 진행 줄을 펼친 모습.
        final c = ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
        c
            .read(aiThreadProvider.notifier)
            .adopt(
              jobId: 'j-run',
              template: 'studio_profile',
              photo: '${Directory.current.path}/assets/samples/cup_scarf.webp',
              prompt: '스튜디오 프로필',
              sentAt: DateTime.now().subtract(const Duration(seconds: 14)),
            );
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        final run = find.byKey(ValueKey('ai.run.${c.read(aiThreadProvider).single.id}'));
        await tester.tap(run);
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }
      if (name == '14b_ai_drawer') {
        // 별 하나 + 서랍 연 모습.
        final c = ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
        for (final id in ['studio_profile', 'film_couple']) {
          c.read(templateShelfProvider.notifier).toggleFavorite('ai:$id');
        }
        await tester.tap(find.byKey(const ValueKey('ai.tab.drawer')));
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tester.runAsync(() async {
          for (final e in find.byType(Image).evaluate()) {
            await precacheImage((e.widget as Image).image, e).timeout(const Duration(seconds: 10));
          }
        });
        await tester.pump();
      }
      if (name == '06b_camera_filter') {
        // 필터를 하나 고른 모습 (가운데 고리 안 = 그 필터, 아래 알약 = ☆ 이름 ⓧ).
        await tester.drag(find.byKey(const ValueKey('camera.filterStrip')), const Offset(-128, 0));
        for (var i = 0; i < 15; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }
      await tester.pump();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile(
          'out/$name${_shotSize.isEmpty ? '' : '_$_shotSize'}${_dark ? '_dark' : ''}.png',
        ),
      );
    });
  }
}
