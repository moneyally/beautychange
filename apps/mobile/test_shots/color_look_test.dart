// 이 사진 색감 따라하기 눈 확인 (전체 시험에 안 들어감).
//   OUT=<폴더> PHOTO=<내 사진> LIKE=<따라 할 사진> flutter test --no-pub test_shots/color_look_test.dart --update-goldens
import 'dart:io';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/testing.dart';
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
  final like = Platform.environment['LIKE'];
  testWidgets('화면', skip: out == null || photo == null || like == null, (tester) async {
    await shotFonts();
    tester.view
      ..devicePixelRatio = 2
      ..physicalSize = const Size(390, 844) * 2;
    addTearDown(tester.view.reset);
    final t = DateTime(2026, 12, 25);
    final app = TestApp(
      fullEngine: false,
      permissions: FakePermissionGateway(
        states: {PermissionKind.photosFull: PermissionState.permanentlyDenied},
      ),
      settings: const AppSettings(onboardingDone: true, birthYear: 2008, language: 'ko'),
      projects: [
        Project(id: 'p1', sourcePath: photo!, stack: EditStack.empty, createdAt: t, updatedAt: t),
      ],
    )..systemPickResult = like;
    Future<void> bake([int n = 12]) async {
      for (var i = 0; i < n; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pump(const Duration(milliseconds: 60));
      }
    }

    Future<void> shot(String n) =>
        expectLater(find.byType(MaterialApp), matchesGoldenFile('$out/look_$n.png'));
    await app.pump(tester);
    await tester.binding.setSurfaceSize(const Size(390, 844));
    app.router.go(Routes.editorWith(project: 'p1', category: ToolCategory.filter));
    await bake(20);
    const args = EditorArgs(projectId: 'p1', category: ToolCategory.filter);
    app.container
        .read(editorControllerProvider(args).notifier)
        .openTool(ToolRegistry.builtIn['filter.lut']!);
    await bake(20);
    await shot('1_open');
    await tester.tap(find.byKey(const ValueKey('editor.filter.follow')));
    await bake(25);
    await shot('2_followed');
  });
}
