// 여러 명 중 한 사람만 고치기 눈 확인 (전체 시험에 안 들어감, ADR 0037).
//   FACES_JSON=/path/faces_all.json flutter test test_shots/per_face_test.dart --update-goldens
// 결과: test_shots/out/per_face_*.png (저장소에 안 넣음). 얼굴 점은 MediaPipe 로 미리 잰 것 (여긴 ML Kit 이 안 돈다).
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

void main() {
  final path = Platform.environment['FACES_JSON'];
  final photo = Platform.environment['PHOTO'] ?? 'film_couple';
  setUpAll(() async {
    final cache =
        '${Platform.environment['FLUTTER_ROOT'] ?? '/opt/flutter'}/bin/cache/artifacts/material_fonts';
    await _font('MaterialIcons', ['$cache/MaterialIcons-Regular.otf']);
    await _font('Pretendard', [
      for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) 'assets/fonts/Pretendard-$w.otf',
    ]);
  });

  testWidgets('한 사람만', skip: path == null, (tester) async {
    tester.platformDispatcher.localesTestValue = const [Locale('ko', 'KR')];
    tester.platformDispatcher.localeTestValue = const Locale('ko', 'KR');
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    tester.view
      ..devicePixelRatio = 2
      ..physicalSize = const Size(780, 1688);
    addTearDown(tester.view.reset);
    final dir = Directory('test_shots/out')..createSync(recursive: true);
    final src = '${dir.absolute.path}/per_face_src.png';
    File(src).writeAsBytesSync(
      img.encodePng(img.decodeWebP(File('assets/ai_covers/$photo.webp').readAsBytesSync())!),
    );
    final shot = (jsonDecode(File(path!).readAsStringSync()) as List)
        .cast<Map<String, dynamic>>()
        .firstWhere((s) => (s['file'] as String).contains(photo));
    final faces = [
      for (final f in shot['faces'] as List) _geom((f as Map)['geom'] as Map<String, dynamic>),
    ];
    final t = DateTime(2026, 12, 24);
    const args = EditorArgs(projectId: 'p1', category: ToolCategory.makeup);
    final app = TestApp(
      settings: const AppSettings(
        onboardingDone: true,
        birthYear: 1998,
        themeMode: AppThemeMode.light,
      ),
      fullEngine: false,
      faceLocator: _Faces(faces),
      projects: [
        Project(id: 'p1', sourcePath: src, stack: EditStack.empty, createdAt: t, updatedAt: t),
      ],
    );
    await app.pump(
      tester,
      location: Routes.editorWith(project: 'p1', category: ToolCategory.makeup),
    );
    Future<void> settle([int n = 12]) async {
      for (var i = 0; i < n; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    Future<void> snap(String name) =>
        expectLater(find.byType(MaterialApp), matchesGoldenFile('out/per_face_$name.png'));

    await settle(40);
    final c = app.container.read(editorControllerProvider(args).notifier)
      ..openTool(ToolRegistry.builtIn['makeup.look']!);
    await settle(20);
    await snap('1_all');
    final people = app.container.read(editorControllerProvider(args)).people;
    for (final (i, who) in people.indexed) {
      await tester.runAsync(() => c.pickFace(who));
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pump(const Duration(milliseconds: 60));
      await snap('2_ring_$i');
      c
        ..setParam('look', 'glam')
        ..setParam('amount', 100);
      await settle(20);
      await snap('3_glam_$i');
      c.setParam('amount', 0);
      await settle(4);
    }
  });
}
