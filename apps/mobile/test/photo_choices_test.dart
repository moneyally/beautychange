import 'dart:io';
import 'dart:ui' as ui;

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/face_glyphs.dart';
import 'package:beautychange/features/editor/live/face_locator.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:beautychange/features/editor/photo_choices.dart';
import 'package:beautychange/features/editor/tool_icons.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import 'support/face_fixture.dart';
import 'support/test_app.dart';

/// 편집기 고르기: 내 사진에 입힌 필터·룩 그림, 비교 버튼 (조사 meitu_screens_2026-12-25).
class _Faces implements FaceLocator {
  @override
  Future<List<FaceGeometry>> locate(ui.Image upright) async => [testFace()];
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('choices'));
  tearDown(() => dir.deleteSync(recursive: true));
  final t = DateTime(2026, 12, 25);

  Finder key(String k) => find.byKey(ValueKey(k));

  Future<void> settle(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 80 && !done(); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(done(), isTrue);
  }

  Future<(TestApp, EditorController)> open(WidgetTester tester, ToolCategory category) async {
    final im = img.Image(width: 320, height: 400);
    img.fill(im, color: img.ColorRgb8(214, 170, 148));
    final path = '${dir.path}/p.png';
    File(path).writeAsBytesSync(img.encodePng(im));
    final app = TestApp(
      fullEngine: false,
      faceLocator: _Faces(),
      projects: [
        Project(id: 'p1', sourcePath: path, stack: EditStack.empty, createdAt: t, updatedAt: t),
      ],
    );
    await app.pump(
      tester,
      location: Routes.editorWith(project: 'p1', category: category),
    );
    final args = EditorArgs(projectId: 'p1', category: category);
    await settle(
      tester,
      () =>
          app.container.read(editorControllerProvider(args)).faces != null &&
          key('editor.live').evaluate().isNotEmpty,
    );
    final c = app.container.read(editorControllerProvider(args).notifier);
    return (app, c);
  }

  ToolDef tool(String id) => ToolRegistry.builtIn[id]!;

  test('작은 그림 칸: 얼굴 둘레를 담고 사진 밖으로 안 나간다', () {
    const photo = Size(1000, 1500);
    for (final face in [testFace(), testFace(cx: 0.12, cy: 0.1, size: 0.5)]) {
      for (final aspect in [1.0, 0.8]) {
        final c = choiceCrop(photo, face, aspect: aspect);
        expect(c.left, greaterThanOrEqualTo(0));
        expect(c.top, greaterThanOrEqualTo(0));
        expect(c.right, lessThanOrEqualTo(1.0001));
        expect(c.bottom, lessThanOrEqualTo(1.0001));
        expect(c.width * 1000 / (c.height * 1500), closeTo(aspect, 1e-6), reason: '찌그러지지 않는다');
        expect(c.contains(face.leftEyeCenter), isTrue);
      }
    }
    expect(choiceCrop(photo, null).center.dx, closeTo(0.5, 1e-9));
  });

  test('편집기에 보이는 도구는 아이콘이 저마다 있고, 한 묶음 안에서 겹치지 않는다', () {
    for (final cat in ToolCategory.values) {
      final ids = [
        for (final d in ToolRegistry.builtIn.byCategory(cat))
          if (editorSupports(d) && liveSupportsTool(d)) d.id,
      ];
      final icons = [for (final id in ids) faceGlyphs[id] ?? toolItemIcons[id]];
      expect(icons, everyElement(isNotNull), reason: '$cat $ids');
      expect(icons.toSet(), hasLength(ids.length), reason: '$cat');
    }
  });

  testWidgets('필터: 분류 탭을 누르면 그 분류로 넘어가고, 카드를 누르면 걸리고, ☆ 는 즐겨찾기', (tester) async {
    final (app, c) = await open(tester, ToolCategory.filter);
    c.openTool(tool('filter.lut'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(key('editor.filter.none'), findsOneWidget);
    expect(key('editor.filter.film_warm'), findsNothing, reason: '아직 화면 밖');
    // 판이 다 올라올 때까지.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.ensureVisible(key('editor.filter.tab.film'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(key('editor.filter.tab.film'));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(key('editor.filter.film_gray'), findsOneWidget);
    await tester.tap(key('editor.filter.film_gray'));
    await tester.pump();
    expect(c.state.draft!.params['filter'], 'film_gray');
    // 그림이 실제로 구워진다 (내 사진에 입힌 것).
    await settle(
      tester,
      () => find
          .descendant(of: key('editor.filter.film_gray'), matching: find.byType(RawImage))
          .evaluate()
          .isNotEmpty,
    );
    await tester.tap(key('editor.filter.star'));
    await tester.pump();
    expect(app.container.read(appSettingsProvider).favoriteFilters, ['film_gray']);
    await tester.tap(key('editor.filter.star'));
    await tester.pump();
    expect(app.container.read(appSettingsProvider).favoriteFilters, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('화장은 고르기 전엔 없음 — 룩을 누르면 처음 세기로, 없음을 누르면 빠진다', (tester) async {
    final (_, c) = await open(tester, ToolCategory.makeup);
    c.openTool(tool('makeup.look'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(c.nothingChosen, isTrue);
    expect(c.previewPlan.steps.where((s) => (s.params['amount'] as int? ?? 0) > 0), isEmpty);
    await tester.tap(key('editor.look.coral'));
    await tester.pump();
    expect(c.state.draft!.params['look'], 'coral');
    expect(c.state.draft!.params['amount'], tool('makeup.look').defaults['amount']);
    // 카드 그림은 룩마다 한 번만 칠한다: 막대를 끌어도 같은 그림을 그대로 보여준다 (끌 때마다 칠하면 폰이 뜨거워진다).
    ui.Image? card(String look) => tester
        .widgetList<RawImage>(
          find.descendant(of: key('editor.look.$look.drawn'), matching: find.byType(RawImage)),
        )
        .firstOrNull
        ?.image;
    await settle(tester, () => card('daily') != null && card('coral') != null);
    final before = card('coral');
    expect(before, isNotNull);
    expect(card('daily'), isNot(same(before)));
    // 이미 칠한 뒤 다른 룩으로 바꾸면 맞춰 둔 세기는 그대로.
    c.setParam('amount', 35);
    await tester.pump();
    expect(card('coral'), same(before));
    await tester.tap(key('editor.look.rosy'));
    await tester.pump();
    expect(c.state.draft!.params['amount'], 35);
    await tester.tap(key('editor.look.none'));
    await tester.pump();
    expect(c.nothingChosen, isTrue);
    await tester.runAsync(c.applyTool);
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
  });

  testWidgets('립을 열어 보기만 하고 ✓ 하면 기록이 안 남고, 색을 고르면 남는다', (tester) async {
    final (_, c) = await open(tester, ToolCategory.makeup);
    c.openTool(tool('makeup.lip'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.runAsync(c.applyTool);
    expect(c.state.stack.active, isEmpty);
    c
      ..openTool(tool('makeup.lip'))
      ..setParam('color', '#E8846E');
    await tester.runAsync(c.applyTool);
    final op = c.state.stack.active.single;
    expect(op.params['color'], '#E8846E');
    expect(op.params['amount'], greaterThan(0));
    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets('비교 버튼: 건 보정이 있을 때만 보이고, 누르는 동안만 원본', (tester) async {
    final (_, c) = await open(tester, ToolCategory.reshape);
    expect(key('editor.compare'), findsNothing);
    c
      ..openTool(tool('face.shape.slim'))
      ..setParam('amount', 50);
    await tester.pump(const Duration(milliseconds: 400));
    final press = await tester.startGesture(tester.getCenter(key('editor.compare')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(c.state.comparing, isTrue);
    await tester.pump(const Duration(seconds: 1));
    expect(c.state.comparing, isTrue, reason: '오래 눌러도 놓을 때까지');
    expect(key('editor.compare'), findsOneWidget, reason: '누르는 동안 버튼이 사라지지 않는다');
    await press.up();
    await tester.pump(const Duration(milliseconds: 400));
    expect(c.state.comparing, isFalse);
  });

  testWidgets('첫 안내(막대로 맞추기)는 막대가 있는 도구를 열었을 때만', (tester) async {
    final (_, c) = await open(tester, ToolCategory.beauty);
    expect(find.text(en.onboardingFirstEditHint), findsNothing);
    c.openTool(tool('skin.smooth'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text(en.onboardingFirstEditHint), findsOneWidget);
    c.setParam('amount', 40);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text(en.onboardingFirstEditHint), findsNothing, reason: '한 번 움직이면 사라진다');
  });
}
