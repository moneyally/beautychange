import 'dart:io';
import 'dart:math' as math;

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/live/horizon_finder.dart';
import 'package:beautychange/features/editor/live/live_bend.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import 'support/test_app.dart';

class _Finder extends HorizonFinder {
  double? off;
  Bend? asked;

  @override
  Future<double?> tiltOf(String path, {Bend bend = Bend.none}) async {
    asked = bend;
    return off;
  }
}

/// 회전 판: 90° 돌리기·뒤집기·각도 자·자동 수평 (ADR 0053).
void main() {
  final t = DateTime(2026, 12, 25);
  const args = EditorArgs(projectId: 'p1');

  Future<(TestApp, EditorController, _Finder)> open(WidgetTester tester) async {
    final finder = _Finder();
    final app = TestApp(
      fullEngine: false,
      extraOverrides: [horizonFinderProvider.overrideWithValue(finder)],
      projects: [
        Project(
          id: 'p1',
          sourcePath: '/fake/p1.jpg',
          stack: EditStack.empty,
          createdAt: t,
          updatedAt: t,
        ),
      ],
    );
    await app.pump(tester, location: Routes.editorWith(project: 'p1'));
    final c = app.container.read(editorControllerProvider(args).notifier)
      ..openTool(ToolRegistry.builtIn[rotateTool]!);
    await tester.pump(const Duration(milliseconds: 400));
    return (app, c, finder);
  }

  Map<String, Object?> now(TestApp app) =>
      app.container.read(editorControllerProvider(args)).draft!.params;
  Finder key(String k) => find.byKey(ValueKey(k));
  Future<void> tap(WidgetTester tester, String k) async {
    await tester.tap(key(k));
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('90° 돌리기는 기울여 둔 만큼을 지키고, 네 번이면 제자리', (tester) async {
    final (app, c, _) = await open(tester);
    c.setTilt(3.4);
    await tester.pump();
    await tap(tester, 'rotate.right');
    expect(now(app)['angle'], 93.4);
    await tap(tester, 'rotate.left');
    await tap(tester, 'rotate.left');
    expect(now(app)['angle'], 273.4);
    expect(find.text('3.4°'), findsOneWidget);
    for (var i = 0; i < 4; i++) {
      await tap(tester, 'rotate.right');
    }
    expect(now(app)['angle'], 273.4);
  });

  testWidgets('자를 밀면 1px = 0.1°, 끝에서 멈추고, 두 번 누르면 0', (tester) async {
    final (app, _, _) = await open(tester);
    final ruler = key('rotate.ruler');
    final g = await tester.startGesture(tester.getCenter(ruler));
    await g.moveBy(const Offset(-30, 0)); // 손짓이 시작될 만큼
    final before = splitAngle(now(app)['angle']! as num).tilt;
    await g.moveBy(const Offset(-12, 0));
    await tester.pump();
    expect(splitAngle(now(app)['angle']! as num).tilt, closeTo(before + 1.2, 0.11));
    for (var i = 0; i < 10; i++) {
      await g.moveBy(const Offset(-100, 0));
    }
    await g.up();
    await tester.pump(const Duration(milliseconds: 400));
    expect(splitAngle(now(app)['angle']! as num), (quarter: 0, tilt: maxTilt));
    await tester.tap(ruler);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(ruler);
    await tester.pump(const Duration(milliseconds: 400));
    expect(now(app)['angle'], 0);
  });

  testWidgets('뒤집기는 돌려 둔 사진에서도 보이는 방향으로', (tester) async {
    // 결과 화면의 자리 → 뒤집은 뒤 같은 점이 가 있어야 할 자리.
    const base = (w: 300, h: 200);
    for (final (angle, vertical) in [(0, false), (90, false), (93.4, true), (270, true)]) {
      LiveRecipe recipe(Map<String, Object?> p) => LiveRecipe.from(
        RenderPlan.build(
          EditStack.empty.apply(EditOp(id: 'r', type: rotateTool, params: p, createdAt: t)),
          registry: ToolRegistry.builtIn,
          sourceId: 'p1',
        ),
      );
      final (app, c, _) = await open(tester);
      c.setParam('angle', angle);
      await tester.pump();
      final was = recipe(now(app));
      await tap(tester, vertical ? 'rotate.flipV' : 'rotate.flipH');
      final is_ = recipe(now(app));
      final o = was.outputSize(base.w, base.h);
      expect(is_.outputSize(base.w, base.h), o);
      final size = Size(o.w.toDouble(), o.h.toDouble());
      for (final (x, y) in [(0.2, 0.3), (0.9, 0.6)]) {
        final a = was.baseToOut(base.w, base.h, size, x, y);
        final b = is_.baseToOut(base.w, base.h, size, x, y);
        final want = vertical ? Offset(a.dx, size.height - a.dy) : Offset(size.width - a.dx, a.dy);
        expect((b - want).distance, lessThan(0.01), reason: '$angle $vertical');
      }
      await tester.pumpWidget(const SizedBox());
    }
  });

  test('90° 돌린 뒤 조금 더 기울여도 세로 칸 그대로다', () {
    LiveRecipe r(num a) => LiveRecipe(angle: a);
    expect(r(90).outputSize(300, 200), (w: 200, h: 300));
    expect(r(93.4).outputSize(300, 200), (w: 200, h: 300));
    expect(r(86.6).outputSize(300, 200), (w: 200, h: 300));
    expect(r(176).outputSize(300, 200), (w: 300, h: 200));
    // 가운데는 가운데, 돌아오는 식도 맞는다.
    const out = Size(200, 300);
    final p = r(93.4).baseToOut(300, 200, out, 0.3, 0.7);
    final back = r(93.4).outToBase(300, 200, out, p);
    expect(back.dx, closeTo(0.3, 1e-9));
    expect(back.dy, closeTo(0.7, 1e-9));
  });

  testWidgets('[자동]: 기운 만큼 거꾸로 돌리고, 한 번 더 누르면 이미 반듯', (tester) async {
    final (app, _, finder) = await open(tester);
    finder.off = 2.4;
    await tap(tester, 'rotate.auto');
    expect(now(app)['angle'], 357.6);
    expect(find.text(en.levelTurned), findsOneWidget);
    await tap(tester, 'rotate.auto');
    expect(now(app)['angle'], 357.6);
    expect(find.text(en.levelAlready), findsOneWidget);
    // 좌우를 뒤집으면 기운 쪽도 반대 → 이미 반듯한 그대로.
    await tap(tester, 'rotate.flipH');
    expect(now(app)['angle'], 2.4);
    await tap(tester, 'rotate.auto');
    expect(find.text(en.levelAlready), findsOneWidget);
  });

  testWidgets('[자동]: 모르겠으면 그대로 두고 말한다', (tester) async {
    final (app, c, finder) = await open(tester);
    c.setTilt(5);
    await tap(tester, 'rotate.auto');
    expect(finder.asked, isNotNull);
    expect(now(app)['angle'], 5);
    expect(find.text(en.levelUnknown), findsOneWidget);
    // 손으로 밀면 안내가 처음으로 돌아온다.
    await tap(tester, 'rotate.right');
    expect(find.text(en.levelHint), findsOneWidget);
  });

  testWidgets('취소하면 원래대로, 완료하면 남는다', (tester) async {
    final (app, c, _) = await open(tester);
    c.setTilt(2);
    await tester.pump(const Duration(milliseconds: 400));
    await tap(tester, 'editor.tool.cancel');
    expect(app.container.read(editorControllerProvider(args)).stack.active, isEmpty);
    c
      ..openTool(ToolRegistry.builtIn[rotateTool]!)
      ..setTilt(-1.5);
    await c.applyTool();
    final op = app.container.read(editorControllerProvider(args)).stack.active.single;
    expect(op.params['angle'], 358.5);
    c.openTool(ToolRegistry.builtIn[rotateTool]!);
    expect(splitAngle(now(app)['angle']! as num).tilt, -1.5);
  });

  testWidgets('진짜 사진 파일에서 잰다: 원근으로 펴면 편 그림 기준으로', (tester) async {
    final dir = Directory.systemTemp.createTempSync('level');
    addTearDown(() => dir.deleteSync(recursive: true));
    final im = img.Image(width: 480, height: 640);
    const r = 3 * math.pi / 180;
    for (final p in im) {
      // 진짜 사진처럼 가장자리가 부드럽게 (한 화소를 네 점으로).
      var sum = 0;
      for (final (sx, sy) in const [(0.25, 0.25), (0.75, 0.25), (0.25, 0.75), (0.75, 0.75)]) {
        final dx = p.x + sx - 240;
        final dy = p.y + sy - 320;
        final x = dx * math.cos(r) + dy * math.sin(r);
        final y = -dx * math.sin(r) + dy * math.cos(r);
        sum += x.abs() % 70 < 34 && y.abs() % 80 < 46 ? 60 : 190;
      }
      p.setRgb(sum ~/ 4, sum ~/ 4, sum ~/ 4);
    }
    final path = '${dir.path}/b.png';
    File(path).writeAsBytesSync(img.encodePng(im));
    await tester.runAsync(() async {
      final f = HorizonFinder();
      expect(await f.tiltOf(path), closeTo(3, 0.3));
      expect(await f.tiltOf(path), closeTo(3, 0.3));
      // 세게 편 사진은 세로선이 부채처럼 벌어진다 → 그래도 3 이라면 안 편 그림을 잰 것이다.
      final bent = await f.tiltOf(path, bend: const Bend(vertical: 1, horizontal: 1));
      expect(bent, isNot(closeTo(3, 0.3)));
      expect(await f.tiltOf('${dir.path}/none.png'), isNull);
    });
  });
}
