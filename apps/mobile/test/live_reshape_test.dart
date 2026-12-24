import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/face_locator.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:beautychange/features/editor/live/push_field.dart';
import 'package:beautychange/features/home/home_page.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import 'support/test_app.dart';

/// 얼굴형 (오너 2026-12-21 '얼굴 작게·눈 크게'): 기기 안 얼굴 윤곽 → 국소 휘기. ADR 0018.
FaceGeometry testFace() => FaceGeometry(
  oval: [
    for (var i = 0; i < 36; i++)
      Offset(0.5 + 0.25 * math.sin(i * math.pi / 18), 0.5 + 0.3 * math.cos(i * math.pi / 18)),
  ],
  leftEye: const [Offset(0.38, 0.42), Offset(0.42, 0.41), Offset(0.46, 0.42), Offset(0.42, 0.43)],
  rightEye: const [Offset(0.54, 0.42), Offset(0.58, 0.41), Offset(0.62, 0.42), Offset(0.58, 0.43)],
);

class FakeFaces implements FaceLocator {
  new(this.faces);

  final List<FaceGeometry> faces;
  int calls = 0;

  @override
  Future<List<FaceGeometry>> locate(ui.Image upright) async {
    calls++;
    return faces;
  }
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('live_reshape'));
  tearDown(() => dir.deleteSync(recursive: true));

  RenderPlan plan(List<(String, Map<String, Object?>)> ops) {
    var stack = EditStack.empty;
    for (final (i, (type, params)) in ops.indexed) {
      stack = stack.apply(
        EditOp(id: 'o$i', type: type, params: params, createdAt: DateTime(2026, 12, 21)),
      );
    }
    return RenderPlan.build(stack);
  }

  // 픽셀 색에 자기 좌표를 넣은 사진 (r = x, g = y): 결과 색 = 가져온 원본 자리.
  String coordPhoto() {
    final im = img.Image(width: 256, height: 256);
    for (final p in im) {
      p
        ..r = p.x
        ..g = p.y
        ..b = 0;
    }
    final path = '${dir.path}/coord.png';
    File(path).writeAsBytesSync(img.encodePng(im));
    return path;
  }

  final allTools = plan([
    ('face.shape.slim', {'amount': 100}),
    ('face.chin.length', {'amount': 40}),
    ('face.eyes.size', {'amount': 100}),
  ]);

  Future<img.Image> export(
    WidgetTester tester,
    String path,
    RenderPlan p,
    FaceLocator faces,
  ) async {
    final out = '${dir.path}/out.png';
    await tester.runAsync(
      () => DartExporter(faces: FaceStore(faces))
          .export(ExportRequest(sourcePath: path, plan: p, outPath: out, format: ImageFormat.png)),
    );
    return img.decodePng(File(out).readAsBytesSync())!;
  }

  testWidgets('저장: 얼굴형 값대로 Dart 식과 같은 자리에서 가져온다', (tester) async {
    final path = coordPhoto();
    final o = await export(tester, path, allTools, FakeFaces([testFace()]));
    final ws = orderedWarps(faceWarps(testFace(), reshapeOf(allTools), const Size(256, 256)));
    var moved = 0;
    for (var y = 10; y < 246; y += 7) {
      for (var x = 10; x < 246; x += 7) {
        final want = warpSource(Offset(x + 0.5, y + 0.5), ws);
        final px = o.getPixel(x, y);
        final got = Offset(px.r + 0.5, px.g + 0.5);
        expect((got - want).distance, lessThan(1.6), reason: '($x, $y)');
        if ((want - Offset(x + 0.5, y + 0.5)).distance > 2) moved++;
      }
    }
    expect(moved, greaterThan(30));
  });

  testWidgets('저장: 얼굴을 못 찾은 사진은 얼굴형 값이 있어도 그대로', (tester) async {
    final path = coordPhoto();
    final o = await export(tester, path, allTools, FakeFaces(const []));
    for (final (x, y) in [(128, 200), (100, 140), (60, 60)]) {
      final px = o.getPixel(x, y);
      expect((px.r.toInt(), px.g.toInt()), (x, y));
    }
  });

  testWidgets('얼굴은 사진마다 한 번만 찾는다 (미리보기·저장이 같은 결과)', (tester) async {
    final path = coordPhoto();
    final f = FakeFaces([testFace()]);
    final store = FaceStore(f);
    await tester.runAsync(() async {
      final a = await store.facesFor(path);
      final b = await store.facesFor(path);
      expect(identical(a, b), isTrue);
    });
    expect(f.calls, 1);
    expect(store.cached(path), isNotNull);
  });

  testWidgets('미리보기와 저장이 같은 그림이다', (tester) async {
    final path = coordPhoto();
    final faces = [testFace()];
    final key = GlobalKey();
    late ui.Image shot;
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(
              key: key,
              child: SizedBox(
                width: 256,
                height: 256,
                child: LivePhoto(sourcePath: path, plan: allTools, luts: LutCache(), faces: faces),
              ),
            ),
          ),
        ),
      );
      for (var i = 0; i < 10; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await tester.pump();
      }
      final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      shot = await boundary.toImage();
    });
    final bytes = (await tester.runAsync(() => shot.toByteData()))!.buffer.asUint8List();
    final saved = await export(tester, path, allTools, FakeFaces(faces));
    for (final (x, y) in [(128, 210), (90, 150), (170, 150), (107, 107), (148, 107), (128, 60)]) {
      final i = (y * shot.width + x) * 4;
      final s = saved.getPixel(x, y);
      expect((bytes[i] - s.r).abs(), lessThanOrEqualTo(3), reason: '($x, $y) r');
      expect((bytes[i + 1] - s.g).abs(), lessThanOrEqualTo(3), reason: '($x, $y) g');
    }
  });

  // 얼굴 찾기는 파일 읽기(진짜 시간)와 화면 쪽 시간을 오간다 → 둘을 번갈아 돌리며 끝날 때까지.
  Future<void> settleFaces(WidgetTester tester, TestApp app) async {
    const args = EditorArgs(projectId: 'p1', category: ToolCategory.reshape);
    for (var i = 0; i < 40; i++) {
      if (app.container.read(editorControllerProvider(args)).faces != null) return;
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
    fail('얼굴 찾기가 끝나지 않았다');
  }

  testWidgets('얼굴형 막대를 움직이는 동안은 작은 그림으로 휘고, 멈추면 선명한 그림으로', (tester) async {
    final path = '${dir.path}/big.png';
    File(path).writeAsBytesSync(
      img.encodePng(img.Image(width: 1000, height: 1000)..clear(img.ColorRgb8(200, 160, 140))),
    );
    RenderPlan slim(int a) => plan([
      ('face.shape.slim', {'amount': a}),
    ]);
    Future<void> show(RenderPlan p, {int waitMs = 1000}) => tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: 300,
            height: 300,
            child: LivePhoto(sourcePath: path, plan: p, luts: LutCache(), faces: [testFace()]),
          ),
        ),
      );
      for (var i = 0; i < waitMs ~/ 100; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await tester.pump();
      }
    });
    // 비공개 그리기 객체가 받은 그림 폭만 본다.
    int width() =>
        ((tester.widget<CustomPaint>(find.byKey(const ValueKey('editor.live'))).painter! as dynamic)
                        .base
                    as dynamic)
                .width
            as int;

    await show(slim(30));
    await tester.pump();
    expect(width(), 1000, reason: '처음엔 선명한 그림');
    await show(slim(40), waitMs: 0);
    await tester.pump();
    expect(width(), LivePhoto.quickLongEdge, reason: '움직이는 동안은 작은 그림');
    await tester.runAsync(() => Future<void>.delayed(LivePhoto.toneSettle * 2));
    await tester.pump();
    expect(width(), 1000, reason: '손을 떼면 선명한 그림');
  });

  group('편집기 (엔진 없는 빌드)', () {
    final t = DateTime(2026, 12, 21);
    // 얼굴 찾기는 실제 사진 파일을 풀어서 넘긴다 → 진짜 파일.
    List<Project> projects() => [
      Project(
        id: 'p1',
        sourcePath: coordPhoto(),
        stack: EditStack.empty,
        createdAt: t,
        updatedAt: t,
      ),
    ];
    const args = EditorArgs(projectId: 'p1', category: ToolCategory.reshape);

    testWidgets('얼굴을 찾은 사진엔 얼굴형 묶음과 도구가 보인다', (tester) async {
      final app = TestApp(
        fullEngine: false,
        faceLocator: FakeFaces([testFace()]),
        projects: projects(),
      );
      await app.pump(
        tester,
        location: Routes.editorWith(project: 'p1', category: ToolCategory.reshape),
      );
      await settleFaces(tester, app);
      await tester.pumpAndSettle();
      final c = app.container.read(editorControllerProvider(args).notifier);
      expect(c.hasFace, isTrue);
      expect(c.categories, contains(ToolCategory.reshape));
      expect(c.toolsIn(ToolCategory.reshape).map((t) => t.id).toSet(), {
        ...reshapeTools,
        'face.eyes.aegyo',
        pushTool,
      });
      expect(find.text(en.editorNoFaceToast), findsNothing);
    });

    testWidgets('부위 탭: 고른 부위 도구만 보이고, 앞 부위에서 바꾼 값은 남는다', (tester) async {
      final app = TestApp(
        fullEngine: false,
        faceLocator: FakeFaces([testFace()]),
        projects: projects(),
      );
      await app.pump(
        tester,
        location: Routes.editorWith(project: 'p1', category: ToolCategory.reshape),
      );
      await settleFaces(tester, app);
      await tester.pumpAndSettle();
      final c = app.container.read(editorControllerProvider(args).notifier);
      EditorState st() => app.container.read(editorControllerProvider(args));
      expect(c.partsIn(ToolCategory.reshape), ToolPart.values);
      expect(c.partsIn(ToolCategory.beauty), isEmpty, reason: '피부는 안 나눈다');
      expect(
        {
          for (final p in c.partsIn(ToolCategory.reshape))
            for (final t in c.toolsIn(ToolCategory.reshape))
              if (t.part == p) t.id,
        },
        c.toolsIn(ToolCategory.reshape).map((t) => t.id).toSet(),
        reason: '탭 어디에도 없는 도구가 없다',
      );

      c
        ..openTool(ToolRegistry.builtIn['face.midface.length']!)
        ..setParam('amount', -30);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('deck.tool.face.nose.wing')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('deck.part.nose')));
      await tester.pumpAndSettle();
      expect(st().draft!.tool.id, 'face.nose.size', reason: '그 부위 첫 도구가 열린다');
      expect(st().stack.active.single.type, 'face.midface.length', reason: '앞 부위 값은 남는다');
      expect(find.byKey(const ValueKey('deck.tool.face.nose.wing')), findsOneWidget);
      expect(find.byKey(const ValueKey('deck.tool.face.midface.length')), findsNothing);

      // 아무것도 안 바꾸고 둘러보면 기록이 안 는다. 같은 탭을 다시 눌러도 그대로.
      await tester.tap(find.byKey(const ValueKey('deck.part.brows')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('deck.part.brows')));
      await tester.pumpAndSettle();
      expect(st().draft!.tool.part, ToolPart.brows);
      expect(st().stack.active, hasLength(1));
    });

    testWidgets('얼굴을 못 찾으면 얼굴 도구는 숨기고 한 번 알린다 (손으로 밀기는 남는다)', (tester) async {
      final app = TestApp(
        fullEngine: false,
        faceLocator: FakeFaces(const []),
        projects: projects(),
      );
      await app.pump(
        tester,
        location: Routes.editorWith(project: 'p1', category: ToolCategory.reshape),
      );
      await settleFaces(tester, app);
      await tester.pump();
      final c = app.container.read(editorControllerProvider(args).notifier);
      expect(c.toolsIn(ToolCategory.reshape).map((t) => t.id), [pushTool]);
      expect(find.text(en.editorNoFaceToast), findsOneWidget);
    });

    test('홈은 얼굴형 칸을 보인다 (사진을 고른 뒤 얼굴을 찾는다)', () {
      expect(
        HomePage.shownCategories(ToolRegistry.builtIn, full: false),
        contains(ToolCategory.reshape),
      );
    });
  });
}
