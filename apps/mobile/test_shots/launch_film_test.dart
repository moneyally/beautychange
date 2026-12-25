// 출시 기념 창 눈 확인 (전체 시험에 안 들어감).
//   flutter test test_shots/launch_film_test.dart --update-goldens   → test_shots/out/lf_*.png (저장소에 안 넣음)
import 'dart:io';

import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/features/editor/live/live_effects.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import '../test/support/test_app.dart';
import 'shot_kit.dart';

void main() {
  setUpAll(shotFonts);
  // 화면 찍기도 시험이다 (test/ 밖이라 분석기가 모른다).
  // ignore: invalid_use_of_visible_for_testing_member
  setUp(resetGrainTiles);

  for (final dark in [false, true]) {
    testWidgets('출시 기념 창 ${dark ? '어둡게' : '밝게'}', (tester) async {
      tester.platformDispatcher.localesTestValue = const [Locale('ko', 'KR')];
      tester.platformDispatcher.localeTestValue = const Locale('ko', 'KR');
      addTearDown(tester.platformDispatcher.clearLocalesTestValue);
      addTearDown(tester.platformDispatcher.clearLocaleTestValue);
      tester.view
        ..devicePixelRatio = 2
        ..physicalSize = const Size(780, 1688);
      addTearDown(tester.view.reset);
      final dir = Directory('test_shots/out')..createSync(recursive: true);
      final src = '${dir.absolute.path}/lf_src.png';
      File(src).writeAsBytesSync(
        img.encodePng(img.decodeWebP(File('assets/ai_covers/cafe_snap.webp').readAsBytesSync())!),
      );
      final t = DateTime(2026, 12, 25);
      final app = TestApp(
        launchFilm: true,
        settings: AppSettings(
          onboardingDone: true,
          birthYear: 2008,
          themeMode: dark ? AppThemeMode.dark : AppThemeMode.light,
        ),
        projects: [
          Project(id: 'p1', sourcePath: src, stack: EditStack.empty, createdAt: t, updatedAt: t),
        ],
      );
      await app.pump(tester);
      Future<void> settle([int n = 20]) async {
        for (var i = 0; i < n; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
          await tester.pump(const Duration(milliseconds: 60));
        }
      }

      final name = dark ? 'dark' : 'light';
      Future<void> snap(String step) =>
          expectLater(find.byType(MaterialApp), matchesGoldenFile('out/lf_${name}_$step.png'));
      await settle(40);
      await snap('0');
      final film = find.byKey(const ValueKey('launch.film'));
      final g = await tester.startGesture(tester.getCenter(film));
      for (var i = 0; i < 14; i++) {
        await g.moveBy(const Offset(18, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await snap('1');
      await g.up();
      await settle(40);
      await snap('2');
      await tester.tap(find.byKey(const ValueKey('launch.canister')));
      await settle(50);
      await snap('3');
    });
  }
}
