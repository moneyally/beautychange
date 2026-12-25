// 내 사진 스티커 화면 눈 확인 (전체 시험에 안 들어감).
//   OUT=<폴더> PHOTO=<사진> MASK=<256×256 회색 값 파일> flutter test --no-pub test_shots/sticker_shot_test.dart --update-goldens
import 'dart:io';
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/testing.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/live/live_decor.dart';
import 'package:beautychange/features/id_photo/person_mask.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test/support/test_app.dart';
import 'shot_kit.dart';

class _Segmenter implements PersonSegmenter {
  const new(this.path);

  final String path;

  @override
  Future<PersonMask?> segment(ui.Image upright) async =>
      PersonMask(256, 256, File(path).readAsBytesSync());
}

void main() {
  final out = Platform.environment['OUT'];
  final photo = Platform.environment['PHOTO'];
  final back = Platform.environment['BACK'] ?? photo;
  final mask = Platform.environment['MASK'];
  testWidgets('화면', skip: out == null || photo == null || mask == null, (tester) async {
    await shotFonts();
    tester.view
      ..devicePixelRatio = 2
      ..physicalSize = const Size(390, 844) * 2;
    addTearDown(tester.view.reset);
    final t = DateTime(2026, 12, 25);
    final app = TestApp(
      fullEngine: false,
      settings: const AppSettings(onboardingDone: true, birthYear: 2008, language: 'ko'),
      permissions: FakePermissionGateway(
        states: {PermissionKind.photosFull: PermissionState.permanentlyDenied},
      ),
      extraOverrides: [personSegmenterProvider.overrideWithValue(_Segmenter(mask!))],
      projects: [
        Project(id: 'p1', sourcePath: back!, stack: EditStack.empty, createdAt: t, updatedAt: t),
      ],
    )..systemPickResult = photo;
    Future<void> bake([int n = 12]) async {
      for (var i = 0; i < n; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pump(const Duration(milliseconds: 60));
      }
    }

    Future<void> shot(String n) =>
        expectLater(find.byType(MaterialApp), matchesGoldenFile('$out/sticker_$n.png'));
    await app.pump(tester);
    await tester.binding.setSurfaceSize(const Size(390, 844));
    app.router.go(Routes.editorWith(project: 'p1', category: ToolCategory.decor));
    await bake(15);
    const args = EditorArgs(projectId: 'p1', category: ToolCategory.decor);
    app.container
        .read(editorControllerProvider(args).notifier)
        .openTool(ToolRegistry.builtIn[stickerTool]!);
    await bake(8);
    await tester.tap(find.byKey(const ValueKey('decor.group.mine')));
    await bake(5);
    await shot('1_mine');
    await tester.tap(find.byKey(const ValueKey('decor.mine.new')));
    await bake(45);
    await shot('2_made');
    await tester.tap(find.byKey(const ValueKey('sticker.touch')));
    await bake(8);
    await shot('3_touch');
    await tester.tap(find.byKey(const ValueKey('sticker.cut')));
    await bake(40);
    await tester.tap(find.byKey(const ValueKey('sticker.use')));
    await bake(25);
    await shot('4_on_photo');
  });
}
