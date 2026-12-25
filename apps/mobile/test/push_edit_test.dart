import 'dart:io';
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/face_locator.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:beautychange/features/editor/live/push_field.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import 'support/face_fixture.dart';
import 'support/test_app.dart';

class _Faces implements FaceLocator {
  const new(this.faces);

  final List<FaceGeometry> faces;

  @override
  Future<List<FaceGeometry>> locate(ui.Image upright) async => faces;
}

/// 손으로 다듬기를 편집기에서 (ADR 0041): 손가락 → 획 → 미리보기·저장, 확대, 되돌리기.
void main() {
  final t = DateTime(2026, 12, 25);
  const args = EditorArgs(projectId: 'p1', category: ToolCategory.reshape);
  Finder key(String k) => find.byKey(ValueKey(k));
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('push'));
  tearDown(() => dir.deleteSync(recursive: true));

  /// 픽셀 색에 자기 좌표를 넣은 256×256 그림: r = x, g = y.
  String photo() {
    final im = img.Image(width: 256, height: 256);
    for (final p in im) {
      p
        ..r = p.x
        ..g = p.y
        ..b = 0;
    }
    final path = '${dir.path}/p.png';
    File(path).writeAsBytesSync(img.encodePng(im));
    return path;
  }

  Future<(TestApp, EditorController)> open(
    WidgetTester tester, {
    List<FaceGeometry> faces = const [],
    int birthYear = 1998,
  }) async {
    final app = TestApp(
      fullEngine: false,
      faceLocator: _Faces(faces),
      settings: AppSettings(onboardingDone: true, birthYear: birthYear),
      projects: [
        Project(id: 'p1', sourcePath: photo(), stack: EditStack.empty, createdAt: t, updatedAt: t),
      ],
    );
    await app.pump(
      tester,
      location: Routes.editorWith(project: 'p1', category: ToolCategory.reshape),
    );
    for (var i = 0; i < 60; i++) {
      final ready =
          app.container.read(editorControllerProvider(args)).faces != null &&
          key('editor.live').evaluate().isNotEmpty;
      if (ready) break;
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    return (app, app.container.read(editorControllerProvider(args).notifier));
  }

  EditorState st(TestApp app) => app.container.read(editorControllerProvider(args));
  List<Object?> strokes(TestApp app) => (st(app).draft?.params['strokes'] as List?) ?? const [];

  Future<void> startBrush(WidgetTester tester, EditorController c) async {
    c.openTool(ToolRegistry.builtIn[pushTool]!);
    await tester.pumpAndSettle();
  }

  // 화면 시험보다 먼저: 셰이더는 앱에서 한 번만 읽는데, 화면 시험의 가짜 시계 안에서 읽기 시작하면 끝나지 않는다.
  testWidgets('저장한 사진 = 계산한 자리, 얼굴형 다음에 민다', (tester) async {
    final stroke = PushStroke(
      mode: PushMode.push,
      r: 0.12,
      k: 1,
      points: [for (var i = 0; i <= 8; i++) Offset(0.4 + 0.012 * i, 0.6)],
    );
    final plan = RenderPlan.build(
      EditStack.empty
          .apply(
            EditOp(
              id: 'b',
              type: pushTool,
              params: {
                'strokes': [stroke.toJson()],
              },
              createdAt: t,
            ),
          )
          .apply(
            EditOp(
              id: 'a',
              type: 'face.midface.length',
              params: const {'amount': -50},
              createdAt: t,
            ),
          ),
    );
    final out = '${dir.path}/out.png';
    await tester.runAsync(
      () => DartExporter(faces: FaceStore(_Faces([testFace()]))).export(
        ExportRequest(sourcePath: photo(), plan: plan, outPath: out, format: ImageFormat.png),
      ),
    );
    final o = img.decodePng(File(out).readAsBytesSync())!;
    const size = ui.Size(256, 256);
    final field = PushField(256, 256)..add(PushStroke.parse(stroke.toJson())!);
    final warps = orderedWarps(
      faceWarps(testFace(), const Reshape({'face.midface.length': -1}), size),
    );
    var moved = 0;
    for (var y = 10; y < 246; y += 6) {
      for (var x = 10; x < 246; x += 6) {
        final at = Offset(x + 0.5, y + 0.5);
        final want = warpSource(field.source(at), warps);
        final p = o.getPixel(x, y);
        expect((Offset(p.r + 0.5, p.g + 0.5) - want).distance, lessThan(2), reason: '($x, $y)');
        if ((field.source(at) - at).distance > 2) moved++;
      }
    }
    expect(moved, greaterThan(10));
  });

  testWidgets('손가락 하나로 밀면 획이 남고, 한 획씩 되돌리고, ✓ 하면 한 줄로 저장된다', (tester) async {
    final (app, c) = await open(tester, faces: [testFace()]);
    await startBrush(tester, c);
    final box = tester.getRect(key('editor.live.push'));
    await tester.dragFrom(box.center, const Offset(40, 0));
    await tester.pumpAndSettle();
    await tester.dragFrom(box.center + const Offset(0, 60), const Offset(-30, 10));
    await tester.pumpAndSettle();
    expect(strokes(app), hasLength(2));
    final first = PushStroke.parse(strokes(app).first)!;
    expect(first.points.first.dx, closeTo(0.5, 0.01), reason: '원본 0~1 자리');
    expect(first.points.last.dx, closeTo(0.5 + 40 / box.width, 0.03));

    await tester.tap(key('push.undo'));
    await tester.pumpAndSettle();
    expect(strokes(app), hasLength(1));
    await tester.tap(key('editor.tool.done'));
    await tester.pumpAndSettle();
    final op = st(app).stack.active.single;
    expect(op.type, pushTool);
    expect(op.params['strokes'], hasLength(1));
    expect((await app.repo.find('p1'))!.stack.active, hasLength(1));
  });

  testWidgets('톡 누르기만 한 밀기·크기만 바꾼 붓은 기록이 안 남는다', (tester) async {
    final (app, c) = await open(tester);
    await startBrush(tester, c);
    await tester.tapAt(tester.getCenter(key('editor.live.push')));
    await tester.pumpAndSettle();
    expect(strokes(app), isEmpty);
    c.setParam('size', 80);
    await c.applyTool();
    await tester.pumpAndSettle();
    expect(st(app).stack.active, isEmpty);
  });

  testWidgets('긋는 중에 다른 도구로 바꾸면 그 획은 기록에도 화면에도 안 남는다', (tester) async {
    final (app, c) = await open(tester, faces: [testFace()]);
    await startBrush(tester, c);
    // 화면에 그려지는 사진 그림. 민 게 없으면 원본 그대로 같은 그림이다.
    ui.Image drawn() =>
        (tester.widget<CustomPaint>(key('editor.live')).painter! as dynamic).base as ui.Image;
    final plain = drawn();
    final g = await tester.startGesture(tester.getCenter(key('editor.live.push')));
    for (var i = 0; i < 5; i++) {
      await g.moveBy(const Offset(10, 0));
      await tester.pump();
    }
    expect(identical(drawn(), plain), isFalse, reason: '긋는 동안 바로 보인다');
    c.openTool(ToolRegistry.builtIn['face.midface.length']!);
    await tester.pump();
    expect(identical(drawn(), plain), isTrue);
    await tester.pumpAndSettle();
    await g.moveBy(const Offset(10, 0));
    await g.up();
    await tester.pumpAndSettle();
    expect(st(app).stack.active, isEmpty);
  });

  testWidgets('키우기는 누르고 있는 동안 계속 커지고, 손을 떼면 멈춘다', (tester) async {
    final (app, c) = await open(tester);
    await startBrush(tester, c);
    await tester.tap(key('push.mode.bloat'));
    await tester.pumpAndSettle();
    final g = await tester.startGesture(tester.getCenter(key('editor.live.push')));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
    await g.up();
    await tester.pumpAndSettle();
    final s = PushStroke.parse(strokes(app).single)!;
    expect(s.mode, PushMode.bloat);
    expect(s.points.length, inInclusiveRange(9, 12));
    expect(st(app).comparing, isFalse, reason: '길게 눌러도 원본 비교로 안 바뀐다');
    await tester.pump(const Duration(seconds: 1));
    expect(PushStroke.parse(strokes(app).single)!.points.length, s.points.length);
  });

  testWidgets('두 손가락은 확대: 긋던 획은 버리고, 확대하면 붓이 만지는 자리도 작아진다', (tester) async {
    final (app, c) = await open(tester);
    await startBrush(tester, c);
    final center = tester.getCenter(key('editor.live.push'));
    final before = tester.getSize(key('editor.live.push')).width;
    Rect shown() => tester.getRect(key('editor.live.push'));
    await tester.dragFrom(center, const Offset(40, 0));
    await tester.pumpAndSettle();
    final wide = PushStroke.parse(strokes(app).single)!.r;

    final a = await tester.startGesture(center - const Offset(30, 0));
    await a.moveBy(const Offset(-6, 0));
    final b = await tester.startGesture(center + const Offset(30, 0), pointer: 901);
    for (var i = 0; i < 10; i++) {
      await a.moveBy(const Offset(-6, 0));
      await b.moveBy(const Offset(6, 0));
      await tester.pump();
    }
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
    expect(strokes(app), hasLength(1), reason: '확대하려던 손가락이 사진을 밀지 않는다');
    expect(shown().width, greaterThan(before * 1.8));

    await tester.dragFrom(center, const Offset(40, 0));
    await tester.pumpAndSettle();
    expect(PushStroke.parse(strokes(app).last)!.r, lessThan(wide * 0.6));

    // 오므리면 1배로 돌아온다 (더 작아지지 않는다).
    final d = await tester.startGesture(center - const Offset(120, 0));
    final e = await tester.startGesture(center + const Offset(120, 0), pointer: 902);
    for (var i = 0; i < 11; i++) {
      await d.moveBy(const Offset(10, 0));
      await e.moveBy(const Offset(-10, 0));
      await tester.pump();
    }
    await d.up();
    await e.up();
    await tester.pumpAndSettle();
    expect(shown().width, closeTo(before, 0.5));
  });

  test('누른 자리·화장·얼굴 테두리가 민 자리를 따라간다', () {
    final field = PushField(512, 512)
      ..add(
        PushStroke(
          mode: PushMode.push,
          r: 0.15,
          k: 1,
          points: [for (var i = 0; i <= 10; i++) Offset(0.4 + 0.01 * i, 0.45)],
        ),
      );
    const r = LiveRecipe();
    const size = ui.Size(512, 512);
    // 원본 (0.4, 0.45) 의 왼눈은 (0.5, 0.45) 쪽으로 옮겨 가 보인다 → 거기를 누르면 원본 왼눈 자리다.
    final b = tapToBase(r, const [], 512, 512, size, const Offset(256, 230), push: field);
    expect(b.dx, closeTo(0.4, 0.03));
    final f = testFace();
    final plain = facePath(r, f, 512, 512, size).getBounds();
    final side = PushField(512, 512)
      ..add(
        PushStroke(
          mode: PushMode.push,
          r: 0.2,
          k: 1,
          points: [for (var i = 0; i <= 10; i++) Offset(0.72 + 0.01 * i, 0.53)],
        ),
      );
    expect(
      facePath(r, f, 512, 512, size, push: side).getBounds().right,
      greaterThan(plain.right + 25),
    );
  });

  testWidgets('얼굴이 없는 사진에서도 되고, 만 14세 미만에게는 안 보인다', (tester) async {
    final (_, adult) = await open(tester);
    expect(adult.toolsIn(ToolCategory.reshape).map((t) => t.id), [pushTool, legsTool]);
    expect(adult.partsIn(ToolCategory.reshape), isNot(contains('eyes')), reason: '얼굴 부위 탭은 없다');
    await tester.pumpWidget(const SizedBox());
    final (_, kid) = await open(tester, birthYear: DateTime.now().year - 10);
    expect(kid.toolsIn(ToolCategory.reshape), isEmpty);
  });
}
