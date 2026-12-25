// 머리 염색 화면 눈 확인 (진짜 모델) (전체 시험에 안 들어감).
//   OUT=<폴더> PHOTO=<사진> OVAL=<얼굴 json> TFLITE_LIB_PATH=<flutter_litert 의 linux/lib/libtensorflowlite_c-linux.so> flutter test --no-pub test_shots/hair_shot_test.dart --update-goldens
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/face_parts.dart';
import 'package:beautychange/features/editor/live/face_locator.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_tint.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test/support/test_app.dart';
import 'shot_kit.dart';

class _Face implements FaceLocator {
  const new(this.face);

  final FaceGeometry face;

  @override
  Future<List<FaceGeometry>> locate(ui.Image upright) async => [face];
}

void main() {
  final out = Platform.environment['OUT'];
  final photo = Platform.environment['PHOTO'];
  final oval = Platform.environment['OVAL'];
  testWidgets('화면', skip: out == null || photo == null || oval == null, (tester) async {
    await shotFonts();
    tester.view
      ..devicePixelRatio = 2
      ..physicalSize = const Size(390, 844) * 2;
    addTearDown(tester.view.reset);
    final t = DateTime(2026, 12, 25);
    final j = jsonDecode(File(oval!).readAsStringSync()) as Map<String, Object?>;
    List<Offset> at(Object? v) => [
      for (final p in v! as List) Offset(((p as List)[0] as num) * 1.0, (p[1] as num) * 1.0),
    ];
    final face = FaceGeometry(
      oval: at(j['oval']),
      leftEye: at(j['left']),
      rightEye: at(j['right']),
    );
    final app = TestApp(
      fullEngine: false,
      settings: const AppSettings(onboardingDone: true, birthYear: 2008, language: 'ko'),
      faceLocator: _Face(face),
      facePartsFinder: LiteRtParts(),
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
        expectLater(find.byType(MaterialApp), matchesGoldenFile('$out/hair_$n.png'));
    await app.pump(tester);
    await tester.binding.setSurfaceSize(const Size(390, 844));
    app.router.go(Routes.editorWith(project: 'p1', category: ToolCategory.makeup));
    await bake(35);
    const args = EditorArgs(projectId: 'p1', category: ToolCategory.makeup);
    app.container
        .read(editorControllerProvider(args).notifier)
        .openTool(ToolRegistry.builtIn[hairTool]!);
    await bake(35);
    await shot('1_open');
    await tester.tap(find.byKey(const ValueKey('editor.look.hair_milk_tea')));
    await bake(20);
    await shot('2_milk');
    await tester.drag(find.byKey(const ValueKey('editor.looks')), const Offset(-330, 0));
    await bake(3);
    await tester.tap(find.byKey(const ValueKey('editor.look.hair_rose_pink')));
    await bake(20);
    await shot('3_rose');
  });
}
