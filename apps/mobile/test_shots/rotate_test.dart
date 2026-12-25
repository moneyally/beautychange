// 회전 판·자동 수평 눈 확인 (전체 시험에 안 들어감).
//   OUT=<폴더> PHOTO=<사진> flutter test --no-pub test_shots/rotate_test.dart --update-goldens
import 'dart:io';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test/support/test_app.dart';
import 'shot_kit.dart';

void main() {
  final out = Platform.environment['OUT'];
  final photo = Platform.environment['PHOTO'];
  testWidgets('화면', skip: out == null || photo == null, (tester) async {
    await shotFonts();
    tester.view
      ..devicePixelRatio = 2
      ..physicalSize = const Size(390, 844) * 2;
    addTearDown(tester.view.reset);
    final t = DateTime(2026, 12, 25);
    final app = TestApp(
      fullEngine: false,
      settings: const AppSettings(onboardingDone: true, birthYear: 2008, language: 'ko'),
      projects: [
        Project(id: 'p1', sourcePath: photo!, stack: EditStack.empty, createdAt: t, updatedAt: t),
      ],
    );
    Future<void> bake([int n = 12]) async {
      for (var i = 0; i < n; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pump(const Duration(milliseconds: 60));
      }
    }

    Future<void> shot(String n) =>
        expectLater(find.byType(MaterialApp), matchesGoldenFile('$out/rotate_$n.png'));
    await app.pump(tester);
    await tester.binding.setSurfaceSize(const Size(390, 844));
    app.router.go(Routes.editorWith(project: 'p1'));
    await bake(20);
    app.container
        .read(editorControllerProvider(const EditorArgs(projectId: 'p1')).notifier)
        .openTool(ToolRegistry.builtIn[rotateTool]!);
    await bake();
    await shot('1_open');
    await tester.tap(find.byKey(const ValueKey('rotate.auto')));
    await bake(20);
    await shot('2_auto');
    await tester.tap(find.byKey(const ValueKey('rotate.right')));
    await bake();
    await shot('3_right');
  });
}
