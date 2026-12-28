// 사진 보고 제안 칩 눈 확인 (전체 시험에 안 들어감).
//   SHOT_PHOTOS=/a.png,/b.jpg flutter test test_shots/suggest_shot_test.dart --update-goldens
// 결과: test_shots/out/sg_<순번>.png. 얼굴은 안 찾는다 (여긴 ML Kit 이 안 돈다) — 밝게·안개 걷기·수평만 본다.
import 'dart:io';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/live/horizon_finder.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import '../test/support/test_app.dart';
import 'shot_kit.dart';

void main() {
  final photos = (Platform.environment['SHOT_PHOTOS'] ?? '').split(',').where((p) => p.isNotEmpty);
  setUpAll(shotFonts);

  for (final (n, path) in photos.indexed) {
    testWidgets('제안 칩 $n', (tester) async {
      tester.platformDispatcher.localesTestValue = const [Locale('ko', 'KR')];
      tester.platformDispatcher.localeTestValue = const Locale('ko', 'KR');
      addTearDown(tester.platformDispatcher.clearLocalesTestValue);
      addTearDown(tester.platformDispatcher.clearLocaleTestValue);
      tester.view
        ..devicePixelRatio = 2
        ..physicalSize = const Size(780, 1688);
      addTearDown(tester.view.reset);
      final dir = Directory('test_shots/out')..createSync(recursive: true);
      final src = '${dir.absolute.path}/sg_src$n.png';
      File(src).writeAsBytesSync(img.encodePng(img.decodeImage(File(path).readAsBytesSync())!));
      final t = DateTime(2026, 12, 28);
      final app = TestApp(
        settings: const AppSettings(birthYear: 1998),
        fullEngine: false,
        projects: [
          Project(id: 'p1', sourcePath: src, stack: EditStack.empty, createdAt: t, updatedAt: t),
        ],
      );
      await app.pump(
        tester,
        location: Routes.editorWith(project: 'p1', category: ToolCategory.adjust),
      );
      for (var i = 0; i < 30; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      final c = app.container.read(
        editorControllerProvider(const EditorArgs(projectId: 'p1', category: ToolCategory.adjust))
            .notifier,
      );
      final tilt = await tester.runAsync(() => HorizonFinder().tiltOf(src));
      // 눈 확인 도구라 고른 칩을 터미널에 적는다.
      // ignore: avoid_print
      print('제안 $n: ${c.suggestionChips} (기울기 $tilt)');
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/sg_$n.png'));
      if (c.suggestionChips.isNotEmpty) {
        await c.toggleSuggestion(c.suggestionChips.first);
        for (var i = 0; i < 10; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
          await tester.pump(const Duration(milliseconds: 50));
        }
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/sg_${n}_on.png'));
      }
    });
  }
}
