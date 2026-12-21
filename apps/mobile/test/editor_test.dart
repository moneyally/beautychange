import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/testing.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/billing/entitlements_notifier.dart';
import 'package:beautychange/core/l10n/labels.g.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/test_app.dart';

Project _project() {
  final t = DateTime(2026, 12, 20);
  return Project(
    id: 'p1',
    sourcePath: '/fake/p1.jpg',
    stack: EditStack.empty,
    createdAt: t,
    updatedAt: t,
  );
}

const _args = EditorArgs(projectId: 'p1');

void main() {
  test('에디터 목록에는 전용 입력이나 서버가 필요한 도구가 없다', () {
    final tools = ToolRegistry.builtIn.all.where(editorSupports).toList();
    expect(tools, isNotEmpty);
    expect(tools.any((t) => t.isCloud), isFalse);
    expect(tools.any((t) => t.params.any((p) => p.type == ParamType.strokes)), isFalse);
    expect(tools.any((t) => t.id == 'filter.lut'), isTrue);
  });

  testWidgets('홈 도구 칸에서 묶음을 지정해 열면 그 묶음 도구가 펼쳐져 있다', (tester) async {
    final app = TestApp(projects: [_project()]);
    await app.pump(
      tester,
      location: Routes.editorWith(project: 'p1', category: ToolCategory.filter),
    );
    const args = EditorArgs(projectId: 'p1', category: ToolCategory.filter);
    expect(app.container.read(editorControllerProvider(args)).category, ToolCategory.filter);
    expect(
      find.text(toolLabel(en, 'skin.smooth')),
      findsNothing,
      reason: '뷰티 묶음이 아니라 필터 묶음이 보여야 한다',
    );
  });

  testWidgets('조절판은 왼쪽 취소 · 오른쪽 완료, 취소하면 아무것도 남지 않는다', (tester) async {
    final app = TestApp(projects: [_project()]);
    await app.pump(tester, location: Routes.editorWith(project: 'p1'));
    await tester.tap(find.text(toolLabel(en, 'skin.smooth')));
    await tester.pumpAndSettle();
    final cancel = find.byKey(const ValueKey('editor.tool.cancel'));
    final done = find.byKey(const ValueKey('editor.tool.done'));
    expect(tester.getCenter(cancel).dx, lessThan(tester.getCenter(done).dx));
    expect(find.descendant(of: cancel, matching: find.text(en.commonCancel)), findsOneWidget);
    expect(find.descendant(of: done, matching: find.text(en.commonDone)), findsOneWidget);
    await tester.tap(cancel);
    await tester.pumpAndSettle();
    expect(app.container.read(editorControllerProvider(_args)).stack.active, isEmpty);
    expect((await app.repo.find('p1'))!.stack.active, isEmpty);
  });

  testWidgets('도구를 적용하면 스택에 쌓이고 프로젝트에 자동 저장된다', (tester) async {
    final app = TestApp(projects: [_project()]);
    await app.pump(tester, location: Routes.editorWith(project: 'p1'));

    await tester.tap(find.text(toolLabel(en, 'skin.smooth')));
    await tester.pumpAndSettle();
    expect(find.text(paramLabelOf('texture')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('editor.tool.done')));
    await tester.pumpAndSettle();

    final s = app.container.read(editorControllerProvider(_args));
    expect(s.stack.active.single.type, 'skin.smooth');
    expect((await app.repo.find('p1'))!.stack.active, hasLength(1));
    expect(app.render.previews.last.steps.single.tool.id, 'skin.smooth');
    expect(app.analytics.named('tool_apply').single['tool'], 'skin.smooth');
  });

  testWidgets('저장하면 내보내고 보관함에 넣는다', (tester) async {
    final app = TestApp(projects: [_project()]);
    await app.pump(tester, location: Routes.editorWith(project: 'p1'));
    await tester.tap(find.text(toolLabel(en, 'skin.smooth')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('editor.tool.done')));
    await tester.pumpAndSettle();

    await tester.tap(find.text(en.commonSave));
    await tester.pumpAndSettle();

    expect(app.render.exports, hasLength(1));
    final req = app.render.exports.single;
    expect(req.keepLocation, isFalse, reason: '위치 정보는 기본으로 지운다');
    expect(req.watermark, isTrue, reason: '무료 저장은 워터마크');
    expect(req.maxLongEdge, 2048);
    expect(app.media.saved, [req.outPath]);
    expect(find.text(en.exportDoneTitle), findsOneWidget);
    expect((await app.repo.find('p1'))!.exportedHash, req.plan.hash);
  });

  testWidgets('같은 결과를 다시 저장하면 이미 저장했다고 알린다', (tester) async {
    final app = TestApp(projects: [_project()]);
    await app.pump(tester, location: Routes.editorWith(project: 'p1'));
    await tester.tap(find.text(toolLabel(en, 'skin.smooth')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('editor.tool.done')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.commonSave));
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.exportContinue));
    await tester.pumpAndSettle();

    await tester.tap(find.text(en.commonSave));
    await tester.pumpAndSettle();
    expect(find.text(en.exportAlreadySaved), findsOneWidget);
    expect(app.render.exports, hasLength(1));
  });

  testWidgets('고치던 도구가 열린 채 저장해도 그 편집이 프로젝트에 남는다', (tester) async {
    final app = TestApp(projects: [_project()]);
    await app.pump(tester, location: Routes.editorWith(project: 'p1'));
    final c = app.container.read(editorControllerProvider(_args).notifier)
      ..openTool(ToolRegistry.builtIn['skin.smooth']!);
    final out = await c.save(toLibrary: true, album: 'BeautyChange');
    await tester.pumpAndSettle();

    expect(out, isA<SaveDone>());
    final saved = (await app.repo.find('p1'))!;
    expect(saved.stack.active.single.type, 'skin.smooth', reason: '저장이 편집 전 프로젝트로 덮으면 안 된다');
    expect(saved.isSaved(RenderPlan.build(saved.stack, sourceId: 'p1').hash), isTrue);
  });

  testWidgets('보관함에 못 넣었으면 저장됨으로 남기지 않고 다시 저장할 수 있다', (tester) async {
    final app = TestApp(
      projects: [_project()],
      media: FakeMediaLibrary(failWith: EngineErrorCode.unknown),
    );
    await app.pump(tester, location: Routes.editorWith(project: 'p1'));
    final c = app.container.read(editorControllerProvider(_args).notifier)
      ..openTool(ToolRegistry.builtIn['skin.smooth']!);
    final first = await c.save(toLibrary: true, album: 'BeautyChange');
    await tester.pumpAndSettle();
    expect(first, isA<SaveDone>().having((d) => d.inLibrary, 'inLibrary', isFalse));
    expect((await app.repo.find('p1'))!.exportedHash, isNull);

    final again = await c.save(toLibrary: true, album: 'BeautyChange');
    expect(again, isNot(isA<SaveAlreadySaved>()));
    expect(app.render.exports, hasLength(2));
  });

  testWidgets('워터마크로 저장한 뒤 PRO 가 되면 깨끗한 사진으로 다시 저장할 수 있다', (tester) async {
    final app = TestApp(projects: [_project()]);
    await app.pump(tester, location: Routes.editorWith(project: 'p1'));
    final c = app.container.read(editorControllerProvider(_args).notifier)
      ..openTool(ToolRegistry.builtIn['skin.smooth']!);
    expect(await c.save(toLibrary: true, album: 'BeautyChange'), isA<SaveDone>());
    expect(await c.save(toLibrary: true, album: 'BeautyChange'), isA<SaveAlreadySaved>());

    app.container.read(entitlementsProvider.notifier).entitlements = const Entitlements(
      isPro: true,
    );
    expect(await c.save(toLibrary: true, album: 'BeautyChange'), isA<SaveDone>());
    expect(app.render.exports.last.watermark, isFalse);
    expect(app.render.exports.last.maxLongEdge, 0);
    expect(await c.save(toLibrary: true, album: 'BeautyChange'), isA<SaveAlreadySaved>());
    await tester.pumpAndSettle();
  });

  testWidgets('밑에 화면 없이 열린 편집 화면은 닫으면 홈으로 간다', (tester) async {
    final app = TestApp(projects: [_project()]);
    await app.pump(tester);
    // 온보딩처럼 go 로 바로 들어온다 (밑에 화면 없음).
    app.router.go(Routes.editorWith(project: 'p1'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(en.commonClose));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(app.router.state.uri.path, Routes.home);
  });

  testWidgets('밑에 화면 없이 열린 편집 화면에서 뒤로 가기는 앱을 끄지 않고 홈으로 간다', (tester) async {
    final app = TestApp(projects: [_project()]);
    await app.pump(tester);
    // 온보딩처럼 go 로 바로 들어온다 (밑에 화면 없음).
    app.router.go(Routes.editorWith(project: 'p1'));
    await tester.pumpAndSettle();
    final handled = await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(handled, isTrue, reason: 'false 면 시스템이 앱을 닫는다');
    expect(app.router.state.uri.path, Routes.home);
  });

  testWidgets('PRO 도구가 들어 있으면 저장할 때 페이월을 연다', (tester) async {
    final pro = ToolRegistry.builtIn.all.firstWhere(
      (t) => t.tier == ToolTier.pro && editorSupports(t),
    );
    final app = TestApp(projects: [_project()]);
    await app.pump(tester, location: Routes.editorWith(project: 'p1'));
    final c = app.container.read(editorControllerProvider(_args).notifier)..openTool(pro);
    await c.applyTool();
    await tester.pumpAndSettle();
    expect(find.text(en.editorProPreview), findsOneWidget);

    await tester.tap(find.text(en.commonSave));
    await tester.pumpAndSettle();
    expect(find.text(en.paywallTitle), findsOneWidget);
    expect(app.analytics.named('paywall_view').single['trigger'], 'pro_tool_save');
    expect(app.render.exports, isEmpty);
  });

  testWidgets('실행 취소하면 마지막 도구가 빠진다', (tester) async {
    final app = TestApp(projects: [_project()]);
    await app.pump(tester, location: Routes.editorWith(project: 'p1'));
    await tester.tap(find.text(toolLabel(en, 'skin.smooth')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('editor.tool.done')));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip(en.editorUndo));
    await tester.pumpAndSettle();
    final s = app.container.read(editorControllerProvider(_args));
    expect(s.stack.active, isEmpty);
    expect(s.stack.canRedo, isTrue);
  });
}

String paramLabelOf(String name) => paramLabel(en, name);
