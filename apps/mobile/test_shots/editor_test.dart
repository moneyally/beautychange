// 편집 화면 눈 확인: 묶음마다 한 장 + 필터·룩 고르기 (전체 시험에 안 들어감).
//   FACES_JSON=/path/faces_all.json PHOTO=studio_profile [PHOTO_FILE=…] [PERSON_MASK=/path/mask.png] [PARTS_PY=…] flutter test test_shots/editor_test.dart --update-goldens
// 결과: test_shots/out/ed_*.png (저장소에 안 넣음). 얼굴 점은 MediaPipe 로 미리 잰 것 (여긴 ML Kit 이 안 돈다).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/face_parts.dart';
import 'package:beautychange/features/editor/live/live_person.dart';
import 'package:beautychange/features/id_photo/person_mask.dart';
import 'package:beautychange/features/presets/preset_store.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import '../test/support/test_app.dart';
import 'shot_kit.dart';

const AppThemeMode _theme = bool.fromEnvironment('SHOT_DARK')
    ? AppThemeMode.dark
    : AppThemeMode.light;

void main() {
  final path = Platform.environment['FACES_JSON'];
  final photo = Platform.environment['PHOTO'] ?? 'studio_profile';
  setUpAll(shotFonts);

  Future<TestApp> open(WidgetTester tester) async {
    tester.platformDispatcher.localesTestValue = const [Locale('ko', 'KR')];
    tester.platformDispatcher.localeTestValue = const Locale('ko', 'KR');
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    tester.view
      ..devicePixelRatio = 2
      ..physicalSize = const Size(780, 1688);
    addTearDown(tester.view.reset);
    final dir = Directory('test_shots/out')..createSync(recursive: true);
    final src = '${dir.absolute.path}/ed_src.png';
    File(src).writeAsBytesSync(
      // PHOTO_FILE = 같은 사진을 손본 판 (얼굴 점은 PHOTO 것을 쓴다, 예: 역광으로 어둡게 한 것).
      img.encodePng(
        img.decodeImage(
          File(Platform.environment['PHOTO_FILE'] ?? 'assets/ai_covers/$photo.webp')
              .readAsBytesSync(),
        )!,
      ),
    );
    final shot = (jsonDecode(File(path!).readAsStringSync()) as List)
        .cast<Map<String, dynamic>>()
        .firstWhere((s) => (s['file'] as String).contains(photo));
    final t = DateTime(2026, 12, 24);
    final app = TestApp(
      settings: const AppSettings(onboardingDone: true, birthYear: 1998, themeMode: _theme),
      fullEngine: false,
      facePartsFinder: switch (Platform.environment['PARTS_PY']) {
        final String py => _PyParts(py),
        null => const NoFaceParts(),
      },
      extraOverrides: [
        if (Platform.environment['PERSON_MASK'] case final m?)
          personSegmenterProvider.overrideWithValue(_MaskFile(m)),
      ],
      faceLocator: ShotFaces([
        for (final f in shot['faces'] as List) shotGeom((f as Map)['geom'] as Map<String, dynamic>),
      ]),
      projects: [
        Project(id: 'p1', sourcePath: src, stack: EditStack.empty, createdAt: t, updatedAt: t),
      ],
    );
    await app.pump(
      tester,
      location: Routes.editorWith(project: 'p1', category: ToolCategory.beauty),
    );
    return app;
  }

  testWidgets('편집 화면', skip: path == null, (tester) async {
    final app = await open(tester);
    const args = EditorArgs(projectId: 'p1', category: ToolCategory.beauty);
    Future<void> settle([int n = 12]) async {
      for (var i = 0; i < n; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    Future<void> snap(String name) =>
        expectLater(find.byType(MaterialApp), matchesGoldenFile('out/ed_$name.png'));

    await settle(40);
    final c = app.container.read(editorControllerProvider(args).notifier);
    await snap('0_first');
    // 사진 보고 제안 (EDIT_PLUS_PLAN.md 3장): 첫 칩을 눌러 보고 다시 눌러 뺀다.
    if (c.showSuggestions) {
      final first = c.suggestionChips.first;
      await c.toggleSuggestion(first);
      await settle();
      await snap('0b_suggest_${first.name}');
      await c.toggleSuggestion(first);
      await settle();
    }
    ToolDef tool(String id) => ToolRegistry.builtIn[id]!;
    c.openTool(tool('beauty.auto'));
    await settle();
    await snap('1_beauty');
    await tester.runAsync(() => c.switchCategory(ToolCategory.reshape));
    await settle();
    c.setParam('amount', 40);
    await settle();
    await snap('2_reshape');
    await tester.runAsync(() => c.switchTool(tool('face.midface.length')));
    c.setParam('amount', -35);
    await settle();
    await snap('2b_midface');
    await tester.runAsync(() => c.switchPart(ToolPart.nose));
    c.setParam('amount', -30);
    await settle();
    await snap('2c_nose');
    await tester.runAsync(() => c.switchCategory(ToolCategory.makeup));
    await settle(20);
    c.setParam('look', 'coral');
    await settle();
    await snap('3_look');
    await tester.runAsync(() => c.switchTool(tool('makeup.lip')));
    await settle();
    await snap('4_lip');
    await tester.runAsync(() => c.switchCategory(ToolCategory.filter));
    await settle(60);
    c.setParam('filter', 'film_gray');
    await settle(20);
    await snap('5_filter');
    await tester.tap(find.byKey(const ValueKey('editor.filter.tab.film')));
    await settle(60);
    await snap('6_film');
    await tester.runAsync(() => c.switchCategory(ToolCategory.adjust));
    await settle();
    c.openTool(tool('adjust.basic'));
    await settle();
    c.setParam('brightness', 12);
    await settle();
    await snap('7_adjust');
    // 또렷하게·안개 걷기 (docs/design/EDIT_PLUS_PLAN.md 1장): 아이콘 줄을 밀어 그 칸을 누른다.
    await tester.drag(find.text('대비'), const Offset(-520, 0));
    await settle();
    for (final (param, label, value) in [('sharpen', '또렷하게', 60), ('dehaze', '안개 걷기', 30)]) {
      await tester.tap(find.text(label));
      c.setParam(param, value);
      await settle();
      await snap('8_$param');
    }
    // 부분 보정 (EDIT_PLUS_PLAN.md 2장): 사람 지도가 있을 때만.
    if (c.regions.isNotEmpty) {
      c.openTool(tool(regionTool));
      await settle();
      c.setParam('personBrightness', 15);
      await settle();
      await snap('9_region_person');
      await tester.tap(find.byKey(const ValueKey('region.background')));
      await settle();
      c
        ..setParam('backgroundSaturation', -50)
        ..setParam('backgroundTemperature', -30);
      await settle();
      await snap('9_region_background');
      if (c.regions.contains(Region.clothes)) {
        c
          ..setParam('backgroundSaturation', 0)
          ..setParam('backgroundTemperature', 0)
          ..setParam('personBrightness', 0);
        await tester.tap(find.byKey(const ValueKey('region.clothes')));
        await settle();
        for (final hue in [-30, 25]) {
          c.setParam('clothesHue', hue);
          await settle();
          await snap('9_region_clothes$hue');
        }
      }
    }
  });

  testWidgets('내 보정', skip: path == null, (tester) async {
    final app = await open(tester);
    const args = EditorArgs(projectId: 'p1', category: ToolCategory.beauty);
    Future<void> settle([int n = 12]) async {
      for (var i = 0; i < n; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    Future<void> snap(String name) =>
        expectLater(find.byType(MaterialApp), matchesGoldenFile('out/ed_$name.png'));
    await settle(40);
    final c = app.container.read(editorControllerProvider(args).notifier);
    BeautyPreset p(String id, String name, Map<String, Map<String, Object?>> v) =>
        BeautyPreset(id: id, name: name, values: v);
    await tester.runAsync(() async {
      final n = app.container.read(presetsProvider.notifier);
      await n.add(
        p('a', '증사용', {
          'skin.smooth': {'amount': 20},
        }),
      );
      await n.add(
        p('b', '셀카 데일리', {
          'skin.smooth': {'amount': 45},
          'face.midface.length': {'amount': -25},
          'face.eyes.aegyo': {'amount': 50},
          'filter.lut': {'filter': 'film_gray', 'amount': 60},
        }),
      );
      c
        ..openTool(ToolRegistry.builtIn['makeup.blush']!)
        ..setParam('amount', 40);
      await c.applyTool();
    });
    await settle();
    await snap('p1_bar');
    await tester.tap(find.byKey(const ValueKey('preset.save')));
    await settle();
    await snap('p2_save');
    await tester.tapAt(const Offset(20, 60));
    await settle();
    await tester.tap(find.byKey(const ValueKey('preset.b')));
    await settle(20);
    await snap('p3_worn');
    await tester.tap(find.byKey(const ValueKey('preset.manage')));
    await settle();
    await snap('p4_manage');
  });

  testWidgets('손으로 다듬기', skip: path == null, (tester) async {
    final app = await open(tester);
    const args = EditorArgs(projectId: 'p1', category: ToolCategory.beauty);
    Future<void> settle([int n = 12]) async {
      for (var i = 0; i < n; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    Future<void> snap(String name) =>
        expectLater(find.byType(MaterialApp), matchesGoldenFile('out/ed_$name.png'));
    await settle(40);
    final c = app.container.read(editorControllerProvider(args).notifier)
      ..openTool(ToolRegistry.builtIn['makeup.lip']!)
      ..setParam('color', '#B0233F');
    await tester.runAsync(() => c.switchCategory(ToolCategory.reshape));
    await tester.runAsync(() => c.switchPart(ToolPart.hand));
    await settle();
    await snap('h0_open');
    final box = tester.getRect(find.byKey(const ValueKey('editor.live.push')));
    Offset at(double x, double y) => box.topLeft + Offset(box.width * x, box.height * y);
    // 어깨를 안으로, 머리를 위로, 입꼬리를 위로.
    for (final (a, b) in [
      (at(0.03, 0.62), at(0.12, 0.64)),
      (at(0.04, 0.70), at(0.13, 0.71)),
      (at(0.55, 0.06), at(0.55, 0)),
      (at(0.62, 0.52), at(0.63, 0.49)),
    ]) {
      final g = await tester.startGesture(a);
      for (var i = 1; i <= 12; i++) {
        await g.moveTo(Offset.lerp(a, b, i / 12)!);
        await tester.pump(const Duration(milliseconds: 16));
      }
      if (a == at(0.04, 0.70)) await snap('h1_drag');
      await g.up();
      await settle(3);
    }
    await settle();
    await snap('h2_done');
  });
}

/// 미리 만든 사람 지도 (회색 PNG, 경로 = PERSON_MASK). 여긴 ML Kit 이 안 돈다.
class _MaskFile implements PersonSegmenter {
  const new(this.path);

  final String path;

  @override
  Future<PersonMask?> segment(ui.Image upright) async {
    final m = img.decodePng(File(path).readAsBytesSync())!;
    return PersonMask(m.width, m.height, Uint8List.fromList([for (final p in m) p.r.toInt()]));
  }
}

/// 부위 모델을 파이썬으로 돌린다 (PARTS_PY = 스크립트 경로, 여긴 LiteRT 플러그인이 안 돈다). 입력은 앱과 같은 그림.
class _PyParts implements FacePartsFinder {
  const new(this.script);

  final String script;

  @override
  Future<PartsGrid?> find(ui.Image upright, Rect box) async {
    final input = await LiteRtParts.squareInput(upright, box);
    final dir = Directory.systemTemp.createTempSync('parts');
    try {
      File('${dir.path}/in.raw').writeAsBytesSync(input);
      final r = await Process.run('python3', [
        script,
        LiteRtParts.asset,
        '${dir.path}/in.raw',
        '${dir.path}/out.raw',
      ]);
      if (r.exitCode != 0) throw StateError('${r.stderr}');
      final raw = File('${dir.path}/out.raw').readAsBytesSync();
      return PartsGrid(LiteRtParts.side, softmax(Float32List.fromList(raw.buffer.asFloat32List())));
    } finally {
      dir.deleteSync(recursive: true);
    }
  }
}
