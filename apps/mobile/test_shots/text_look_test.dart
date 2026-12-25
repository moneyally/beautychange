// 글자 느낌 눈 확인: 쓰기 화면 + 느낌마다 사진에 놓인 모습 (전체 시험에 안 들어감).
//   flutter test test_shots/text_look_test.dart --update-goldens   → test_shots/out/tl_*.png (저장소에 안 넣음)
import 'dart:io';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import '../test/support/test_app.dart';
import 'shot_kit.dart';

void main() {
  setUpAll(shotFonts);

  testWidgets('글자 느낌', (tester) async {
    tester.platformDispatcher.localesTestValue = const [Locale('ko', 'KR')];
    tester.platformDispatcher.localeTestValue = const Locale('ko', 'KR');
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    tester.view
      ..devicePixelRatio = 2
      ..physicalSize = const Size(780, 1688);
    addTearDown(tester.view.reset);
    final dir = Directory('test_shots/out')..createSync(recursive: true);
    final src = '${dir.absolute.path}/tl_src.png';
    File(src).writeAsBytesSync(
      img.encodePng(img.decodeWebP(File('assets/brand/first_photo.webp').readAsBytesSync())!),
    );
    final t = DateTime(2026, 12, 25);
    final app = TestApp(
      fullEngine: false,
      projects: [
        Project(id: 'p1', sourcePath: src, stack: EditStack.empty, createdAt: t, updatedAt: t),
      ],
    );
    await app.pump(
      tester,
      location: Routes.editorWith(project: 'p1', category: ToolCategory.decor),
    );
    const args = EditorArgs(projectId: 'p1', category: ToolCategory.decor);
    Future<void> settle([int n = 10]) async {
      for (var i = 0; i < n; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    Future<void> snap(String name) =>
        expectLater(find.byType(MaterialApp), matchesGoldenFile('out/tl_$name.png'));
    await settle(30);
    final c = app.container.read(editorControllerProvider(args).notifier);
    await tester.runAsync(() => c.switchTool(ToolRegistry.builtIn['overlay.text']!));
    await settle();
    await tester.tap(find.byKey(const ValueKey('decor.text.add')));
    await settle();
    await tester.enterText(find.byKey(const ValueKey('decor.input')), '꽃 들고 산책');
    await settle(4);
    await snap('input');
    await tester.tap(find.byKey(const ValueKey('decor.input.look.bubble')));
    await settle(4);
    await snap('input_bubble');
    await tester.tap(find.byKey(const ValueKey('decor.input.cancel')));
    await settle();
    for (final look in builtInTextLooks) {
      c.addText(
        look.id == 'memo' || look.id == 'typed' ? '12월의 런던\n꽃 들고 산책' : '꽃 들고 산책',
        look: look,
      );
      await settle(4);
      await snap(look.id);
      c.deleteLayer();
    }
  });
}
