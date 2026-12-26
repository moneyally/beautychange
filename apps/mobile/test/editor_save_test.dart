import 'dart:async';
import 'dart:io';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/testing.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/l10n/labels.g.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/editor_page.dart';
import 'package:beautychange/features/home/home_page.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'support/test_app.dart';

/// 편집기 저장·닫기에서 사진과 고친 것을 잃지 않는다 (감사 2026-12-26).

/// 문을 열어 줄 때까지 저장이 안 끝나거나, [fail] 로 실패하는 엔진.
class _Engine extends FakeRenderEngine {
  new({this.gate, this.fail});

  final Completer<void>? gate;
  Exception? fail;

  @override
  Future<ExportResult> export(ExportRequest request) async {
    final done = await super.export(request);
    await gate?.future;
    if (fail case final e?) throw e;
    return done;
  }
}

/// 진짜 폴더에 사본을 만드는 앱 폴더.
class _RealDirs extends FakeAppDirs {
  new(this.at);

  final Directory at;

  @override
  Future<String> adoptSource(String path, {required String id}) async =>
      File(path).copySync('${at.path}/$id.jpg').path;
}

class _RealApp extends TestApp {
  new(this._dirs);

  final _RealDirs _dirs;

  @override
  FakeAppDirs get dirs => _dirs;
}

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
  EditorController controller(TestApp app) =>
      app.container.read(editorControllerProvider(_args).notifier);

  /// 홈 위에 편집기를 연다 (닫으면 돌아갈 곳이 있게).
  Future<void> open(WidgetTester tester, TestApp app) async {
    await app.pump(tester, location: Routes.home);
    unawaited(
      GoRouter.of(tester.element(find.byType(HomePage))).push(Routes.editorWith(project: 'p1')),
    );
    await tester.pumpAndSettle();
  }

  Future<void> apply(WidgetTester tester, String tool) async {
    await tester.tap(find.text(toolLabel(en, tool)).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('editor.tool.done')));
    await tester.pumpAndSettle();
  }

  for (final (name, error, text) in [
    (
      '남은 공간이 없으면',
      const FileSystemException('write', '/x', OSError('No space left', 28)) as Exception,
      en.exportNoSpaceToast,
    ),
    ('원본이 없으면', const PathNotFoundException('/x', OSError('none', 2)), en.errorDecode),
    ('사진 풀기가 실패하면', Exception('codec'), en.commonErrorGeneric),
  ]) {
    testWidgets('$name 알리고, 저장 버튼이 다시 눌린다', (tester) async {
      final engine = _Engine(fail: error);
      final app = TestApp(projects: [_project()], render: engine);
      await app.pump(tester, location: Routes.editorWith(project: 'p1'));
      await tester.tap(find.byKey(const ValueKey('editor.save')));
      await tester.pumpAndSettle();
      expect(find.text(text), findsOneWidget);
      expect(app.media.saved, isEmpty);
      engine.fail = null;
      await tester.tap(find.byKey(const ValueKey('editor.save')));
      await tester.pumpAndSettle();
      expect(app.media.saved, hasLength(1));
    });
  }

  testWidgets('저장을 누르고 바로 나가도 보관함에 들어가고, 됐다고 알린다', (tester) async {
    final gate = Completer<void>();
    final app = TestApp(
      projects: [_project()],
      render: _Engine(gate: gate),
    );
    await open(tester, app);
    await tester.tap(find.byKey(const ValueKey('editor.save')));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byTooltip(en.commonClose));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(EditorPage), findsNothing);
    expect(app.media.saved, isEmpty);
    gate.complete();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
    expect(app.media.saved, hasLength(1));
    expect(find.text(en.captureSavedToast), findsOneWidget);
    expect((await app.repo.find('p1'))!.exportedHash, isNotNull);
    await tester.pumpAndSettle();
    expect(app.container.read(editorControllerProvider(_args).exists), isFalse, reason: '끝나면 놓는다');
  });

  testWidgets('저장하는 사이에 고친 것이 옛 기록으로 덮이지 않는다', (tester) async {
    final gate = Completer<void>();
    final app = TestApp(
      projects: [_project()],
      render: _Engine(gate: gate),
    );
    await app.pump(tester, location: Routes.editorWith(project: 'p1'));
    await apply(tester, 'skin.smooth');
    final saving = controller(app).save(toLibrary: true, album: 'a');
    await tester.pump();
    await tester.pump();
    expect(app.render.exports, hasLength(1));
    controller(app).openTool(ToolRegistry.builtIn['skin.tone']!);
    await controller(app).applyTool();
    gate.complete();
    expect(await saving, isA<SaveDone>());
    await tester.pumpAndSettle();
    final kept = (await app.repo.find('p1'))!;
    expect([for (final o in kept.stack.active) o.type], ['skin.smooth', 'skin.tone']);
    expect(kept.exportedHash, app.render.exports.single.plan.hash);
    expect(app.container.read(editorControllerProvider(_args)).project!.stack.active, hasLength(2));
  });

  testWidgets('저장을 빠르게 두 번 눌러도 한 장만 들어간다', (tester) async {
    final app = TestApp(projects: [_project()]);
    await app.pump(tester, location: Routes.editorWith(project: 'p1'));
    final c = controller(app)..openTool(ToolRegistry.builtIn['skin.smooth']!);
    final both = await Future.wait([
      c.save(toLibrary: true, album: 'a'),
      c.save(toLibrary: true, album: 'a'),
    ]);
    expect(both.first, isA<SaveDone>());
    expect(both.last, isA<SaveFailed>().having((f) => f.code, 'code', EngineErrorCode.cancelled));
    expect(app.media.saved, hasLength(1));
    await tester.pumpAndSettle();
  });

  testWidgets('이미 저장한 사진도 [다시 저장하기]로 한 번 더 넣을 수 있다', (tester) async {
    final app = TestApp(projects: [_project()]);
    await app.pump(tester, location: Routes.editorWith(project: 'p1'));
    Future<void> save() async {
      await tester.tap(find.byKey(const ValueKey('editor.save')));
      await tester.pumpAndSettle();
    }

    await save();
    await tester.tap(find.text(en.exportContinue));
    await tester.pumpAndSettle();
    await save();
    expect(find.text(en.exportAlreadySaved), findsOneWidget);
    await tester.tap(find.text(en.exportSaveAgainButton));
    await tester.pumpAndSettle();
    expect(app.media.saved, hasLength(2));
    expect(find.text(en.exportDoneTitle), findsOneWidget);
  });

  group('고치던 값', () {
    Future<EditorController> half(WidgetTester tester, TestApp app) async {
      await open(tester, app);
      await tester.tap(find.text(toolLabel(en, 'skin.smooth')));
      await tester.pumpAndSettle();
      final c = controller(app)..setParam('amount', 77);
      await tester.pumpAndSettle();
      return c;
    }

    testWidgets('닫기를 누르면 묻고, [계속하기]면 그대로, [나가기]면 나간다', (tester) async {
      final app = TestApp(projects: [_project()]);
      await half(tester, app);
      await tester.tap(find.byTooltip(en.commonClose));
      await tester.pumpAndSettle();
      expect(find.text(en.editLeaveTitle), findsOneWidget);
      await tester.tap(find.text(en.editLeaveStay));
      await tester.pumpAndSettle();
      expect(app.container.read(editorControllerProvider(_args)).draft!.params['amount'], 77);
      await tester.tap(find.byTooltip(en.commonClose));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.collageLeaveGo));
      await tester.pumpAndSettle();
      expect(find.byType(EditorPage), findsNothing);
    });

    testWidgets('폰 뒤로 가기는 묶음에서 고친 여러 도구를 묻고 되돌린다', (tester) async {
      final app = TestApp(projects: [_project()]);
      final c = await half(tester, app);
      await c.switchTool(ToolRegistry.builtIn['skin.tone']!);
      await tester.pumpAndSettle();
      expect(c.losesDraft, isFalse, reason: '지금 도구는 안 바꿨다');
      Future<void> back() async {
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }

      await back();
      expect(find.text(en.editLeaveTitle), findsOneWidget);
      await tester.tap(find.text(en.editLeaveStay));
      await tester.pumpAndSettle();
      expect((await app.repo.find('p1'))!.stack.active, hasLength(1));
      await back();
      await tester.tap(find.text(en.collageLeaveGo));
      await tester.pumpAndSettle();
      expect((await app.repo.find('p1'))!.stack.active, isEmpty);
      expect(find.byType(EditorPage), findsOneWidget, reason: '판만 닫힌다');
      // 고친 게 없으면 묻지 않고 닫는다.
      c.openTool(ToolRegistry.builtIn['skin.tone']!);
      await tester.pumpAndSettle();
      await back();
      expect(find.text(en.editLeaveTitle), findsNothing);
      expect(app.container.read(editorControllerProvider(_args)).draft, isNull);
    });

    testWidgets('같은 값이면 만든 계획을 다시 쓰고, 값이 바뀌면 새로 만든다', (tester) async {
      final app = TestApp(projects: [_project()]);
      final c = await half(tester, app);
      final plan = c.previewPlan;
      expect(c.previewPlan, same(plan));
      c.setComparing(on: true);
      expect(c.previewPlan, same(plan), reason: '값과 상관없는 상태');
      c.setParam('amount', 78);
      expect(c.previewPlan, isNot(same(plan)));
      expect(c.previewPlan.steps.single.params['amount'], 78);
      await c.applyTool();
      await c.undo();
      expect(c.previewPlan.steps, isEmpty);
    });

    testWidgets('열어만 본 도구는 묻지 않는다', (tester) async {
      final app = TestApp(projects: [_project()]);
      await open(tester, app);
      await tester.tap(find.text(toolLabel(en, 'skin.smooth')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(en.commonClose));
      await tester.pumpAndSettle();
      expect(find.byType(EditorPage), findsNothing);
    });

    void hide(WidgetTester tester) => [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
    ].forEach(tester.binding.handleAppLifecycleStateChanged);
    void back(WidgetTester tester) => [
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ].forEach(tester.binding.handleAppLifecycleStateChanged);

    testWidgets('앱이 뒤로 가면 작업에 적어 두고, 돌아와 취소하면 되돌린다', (tester) async {
      final app = TestApp(projects: [_project()]);
      final c = await half(tester, app);
      hide(tester);
      await tester.pump();
      final kept = (await app.repo.find('p1'))!;
      expect(kept.stack.active.single.params['amount'], 77, reason: '이대로 꺼져도 남는다');
      back(tester);
      await tester.pumpAndSettle();
      expect(c.losesDraft, isTrue, reason: '화면은 고치던 그대로');
      await tester.tap(find.byKey(const ValueKey('editor.tool.cancel')));
      await tester.pumpAndSettle();
      expect((await app.repo.find('p1'))!.stack.active, isEmpty);
    });

    testWidgets('뒤로 갔다 와서 버리고 나가도 적어 둔 것이 남지 않는다', (tester) async {
      final app = TestApp(projects: [_project()]);
      await half(tester, app);
      hide(tester);
      await tester.pump();
      back(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(en.commonClose));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.collageLeaveGo));
      await tester.pumpAndSettle();
      expect((await app.repo.find('p1'))!.stack.active, isEmpty);
    });
  });

  group('원본 사본', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('copy'));
    tearDown(() => dir.deleteSync(recursive: true));

    for (final edit in [false, true]) {
      testWidgets(edit ? '고친 새 사진의 사본은 남는다' : '열어만 보고 닫은 새 사진의 사본은 지운다', (tester) async {
        final src = File('${dir.path}/pick.jpg')..writeAsBytesSync([1, 2, 3]);
        final own = Directory('${dir.path}/sources')..createSync();
        final app = _RealApp(_RealDirs(own));
        await app.pump(tester);
        final args = EditorArgs(sourcePath: src.path);
        final sub = app.container.listen(editorControllerProvider(args), (_, _) {});
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 10));
        }
        expect(own.listSync(), hasLength(1));
        if (edit) {
          final c = app.container.read(editorControllerProvider(args).notifier)
            ..openTool(ToolRegistry.builtIn['skin.smooth']!);
          await c.applyTool();
        }
        sub.close();
        await tester.pump();
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        expect(own.listSync(), hasLength(edit ? 1 : 0));
        expect(src.existsSync(), isTrue, reason: '고른 사진은 건드리지 않는다');
      });
    }
  });
}
