import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/l10n/labels.g.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/test_app.dart';

/// 묶음 화면 (피부·얼굴형): 아이콘 줄 + 막대 하나, ✕ · 묶음 이름 · ✓ (오너 2026-12-21, 참고 앱 피부 화면).
void main() {
  final t = DateTime(2026, 12, 21);
  Project project() => Project(
    id: 'p1',
    sourcePath: '/fake/p1.jpg',
    stack: EditStack.empty,
    createdAt: t,
    updatedAt: t,
  );
  const args = EditorArgs(projectId: 'p1');

  Future<(TestApp, EditorController)> open(WidgetTester tester) async {
    final app = TestApp(projects: [project()]);
    await app.pump(tester, location: Routes.editorWith(project: 'p1'));
    return (app, app.container.read(editorControllerProvider(args).notifier));
  }

  EditorState st(TestApp app) => app.container.read(editorControllerProvider(args));

  testWidgets('피부 도구를 누르면 아이콘 줄 + 막대 + ✕·묶음 이름·✓ 판이 뜬다', (tester) async {
    final (app, c) = await open(tester);
    await tester.tap(find.byKey(const ValueKey('editor.tool.skin.smooth')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('deck.tools')), findsOneWidget);
    // 가로로 넘기는 줄 — 앞쪽 도구들이 보이고, 고른 도구가 들어 있다.
    final first = c.toolsIn(ToolCategory.beauty).take(3);
    for (final tool in first) {
      expect(find.byKey(ValueKey('deck.tool.${tool.id}')), findsOneWidget, reason: tool.id);
    }
    expect(find.byTooltip(en.commonCancel), findsOneWidget);
    expect(find.byTooltip(en.commonDone), findsOneWidget);
    expect(find.text(toolCategoryLabel(en, ToolCategory.beauty)), findsWidgets);
    expect(find.byType(Slider), findsOneWidget, reason: '막대는 하나');
    expect(st(app).deckBase, isNotNull);
  });

  testWidgets('먼 도구를 열어도 도구 줄에서 고른 것이 화면 안에 보인다', (tester) async {
    final (_, c) = await open(tester);
    final tools = c.toolsIn(ToolCategory.beauty);
    bool inside(ToolDef t) {
      final f = find.byKey(ValueKey('deck.tool.${t.id}'));
      if (f.evaluate().isEmpty) return false;
      final r = tester.getRect(f);
      return r.left >= 0 &&
          r.right <= tester.view.physicalSize.width / tester.view.devicePixelRatio;
    }

    c.openTool(tools.last);
    await tester.pumpAndSettle();
    expect(inside(tools.last), isTrue, reason: '처음 열 때');
    await c.switchTool(tools.first);
    await tester.pumpAndSettle();
    expect(inside(tools.first), isTrue, reason: '묶음 안에서 바꿀 때');
  });

  testWidgets('아이콘을 바꾸면 앞 도구에서 바꾼 값은 남고, 다른 도구로 넘어간다', (tester) async {
    final (app, c) = await open(tester);
    c
      ..openTool(ToolRegistry.builtIn['skin.shine']!)
      ..setParam('amount', 70);
    await c.switchTool(ToolRegistry.builtIn['skin.smooth']!);
    await tester.pumpAndSettle();
    expect(st(app).draft!.tool.id, 'skin.smooth');
    expect(st(app).stack.active.single.type, 'skin.shine');
    expect(st(app).stack.active.single.params['amount'], 70);

    // 안 바꾸고 넘어가면 기록을 늘리지 않는다 (둘러보기).
    await c.switchTool(ToolRegistry.builtIn['skin.tone']!);
    expect(st(app).stack.active, hasLength(1));

    // 돌아오면 남긴 값에서 시작한다.
    await c.switchTool(ToolRegistry.builtIn['skin.shine']!);
    expect(st(app).draft!.params['amount'], 70);
  });

  testWidgets('✕ 는 묶음에 들어올 때로 되돌린다 (여러 도구를 바꿨어도)', (tester) async {
    final (app, c) = await open(tester);
    c
      ..openTool(ToolRegistry.builtIn['skin.shine']!)
      ..setParam('amount', 70);
    await c.switchTool(ToolRegistry.builtIn['skin.smooth']!);
    c.setParam('amount', 80);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('editor.tool.cancel')));
    await tester.pumpAndSettle();
    expect(st(app).stack.active, isEmpty);
    expect(st(app).draft, isNull);
    expect(st(app).deckBase, isNull);
    expect((await app.repo.find('p1'))!.stack.active, isEmpty, reason: '프로젝트도 되돌아간다');
  });

  testWidgets('✓ 는 확정하고, 이미 적용된 값을 안 바꿨으면 기록을 늘리지 않는다', (tester) async {
    final (app, c) = await open(tester);
    c
      ..openTool(ToolRegistry.builtIn['skin.shine']!)
      ..setParam('amount', 60);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('editor.tool.done')));
    await tester.pumpAndSettle();
    expect(st(app).stack.active, hasLength(1));
    expect(st(app).deckBase, isNull);

    c.openTool(ToolRegistry.builtIn['skin.shine']!);
    await c.applyTool();
    expect(st(app).stack.active, hasLength(1), reason: '같은 값 다시 확정은 기록 안 늘림');
  });

  testWidgets('자르기·돌리기(편집)만 따로 판 (취소·완료 글자 버튼)', (tester) async {
    final (_, c) = await open(tester);
    c.openTool(ToolRegistry.builtIn['edit.rotate']!);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('deck.tools')), findsNothing);
    expect(find.text(en.commonCancel), findsOneWidget);
    expect(c.inDeck, isFalse);
  });

  testWidgets('아래 탭으로 묶음을 오간다: 바꾼 값은 남고, ✕ 는 지금 묶음에서 한 것만 되돌린다', (tester) async {
    final (app, c) = await open(tester);
    c
      ..openTool(ToolRegistry.builtIn['skin.shine']!)
      ..setParam('amount', 70);
    await tester.pumpAndSettle();
    final filterTab = find.byKey(const ValueKey('deck.category.filter'));
    await tester.ensureVisible(filterTab);
    await tester.pumpAndSettle();
    await tester.tap(filterTab);
    await tester.pumpAndSettle();
    expect(st(app).draft!.tool.category, ToolCategory.filter);
    expect(st(app).category, ToolCategory.filter);
    expect(st(app).stack.active.single.type, 'skin.shine');
    c.setParam('filter', 'film_gray');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('editor.tool.cancel')));
    await tester.pumpAndSettle();
    expect(st(app).stack.active.single.type, 'skin.shine', reason: '앞 묶음에서 한 일은 남는다');
    expect(st(app).draft, isNull);
  });

  testWidgets('기기 글자를 아주 크게 해도 도구 목록·묶음 판이 넘치지 않는다', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final (_, c) = await open(tester);
    expect(tester.takeException(), isNull, reason: '도구 목록');
    for (final id in ['skin.smooth', 'filter.lut', 'adjust.curve', 'adjust.basic']) {
      c.openTool(ToolRegistry.builtIn[id]!);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: id);
    }
  });

  testWidgets('묶음만 둘러보면 아무 기록도 안 남는다', (tester) async {
    final (app, c) = await open(tester);
    c.openTool(ToolRegistry.builtIn['skin.smooth']!);
    await tester.pumpAndSettle();
    for (final to in [ToolCategory.filter, ToolCategory.adjust, ToolCategory.beauty]) {
      await tester.runAsync(() => c.switchCategory(to));
      await tester.pumpAndSettle();
    }
    expect(st(app).stack.active, isEmpty);
    await tester.runAsync(() => c.switchCategory(ToolCategory.edit));
    await tester.pumpAndSettle();
    expect(st(app).draft, isNull, reason: '편집 묶음은 도구 목록으로');
    expect(find.byKey(const ValueKey('editor.tool.edit.rotate')), findsOneWidget);
  });

  test('얼굴형은 0 에서 시작한다 (리뷰: 0 으로 놔도 과하다), 피부 매끈은 살짝', () {
    for (final id in [
      'face.shape.slim',
      'face.shape.small',
      'face.jaw.vline',
      'face.eyes.size',
      'face.eyes.aegyo',
    ]) {
      expect(ToolRegistry.builtIn[id]!.defaults['amount'], 0, reason: id);
    }
    expect(ToolRegistry.builtIn['skin.smooth']!.defaults['amount'], lessThanOrEqualTo(30));
  });
}
