// 편집 화면 눈 확인: 묶음마다 한 장 + 필터·룩 고르기 (전체 시험에 안 들어감).
//   FACES_JSON=/path/faces_all.json PHOTO=studio_profile flutter test test_shots/editor_test.dart --update-goldens
// 결과: test_shots/out/ed_*.png (저장소에 안 넣음). 얼굴 점은 MediaPipe 로 미리 잰 것 (여긴 ML Kit 이 안 돈다).
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/live/face_locator.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import '../test/support/test_app.dart';

class _Faces implements FaceLocator {
  const new(this.faces);

  final List<FaceGeometry> faces;

  @override
  Future<List<FaceGeometry>> locate(ui.Image upright) async => faces;
}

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

Future<void> _font(String family, List<String> files) async {
  final loader = FontLoader(family);
  for (final f in files) {
    loader.addFont(Future.syncValue(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await loader.load();
}

const AppThemeMode _theme = bool.fromEnvironment('SHOT_DARK')
    ? AppThemeMode.dark
    : AppThemeMode.light;

void main() {
  final path = Platform.environment['FACES_JSON'];
  final photo = Platform.environment['PHOTO'] ?? 'studio_profile';
  setUpAll(() async {
    final cache =
        '${Platform.environment['FLUTTER_ROOT'] ?? '/opt/flutter'}/bin/cache/artifacts/material_fonts';
    await _font('MaterialIcons', ['$cache/MaterialIcons-Regular.otf']);
    await _font('Pretendard', [
      for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) 'assets/fonts/Pretendard-$w.otf',
    ]);
  });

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
      img.encodePng(img.decodeWebP(File('assets/ai_covers/$photo.webp').readAsBytesSync())!),
    );
    final shot = (jsonDecode(File(path!).readAsStringSync()) as List)
        .cast<Map<String, dynamic>>()
        .firstWhere((s) => (s['file'] as String).contains(photo));
    final t = DateTime(2026, 12, 24);
    final app = TestApp(
      settings: const AppSettings(onboardingDone: true, birthYear: 1998, themeMode: _theme),
      fullEngine: false,
      faceLocator: _Faces([
        for (final f in shot['faces'] as List) _geom((f as Map)['geom'] as Map<String, dynamic>),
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
  });
}
