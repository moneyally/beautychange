import 'dart:async';
import 'dart:io';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/testing.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:beautychange/features/projects/project_repository.dart';
import 'package:beautychange/features/projects/project_thumbs.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import 'support/test_app.dart';

/// 그릴 때 실제로 파일을 쓰는 가짜 엔진 (썸네일 파일 다루기 시험용).
class _WritingEngine implements RenderEngine {
  new({this.fail = false});

  final bool fail;
  final List<ExportRequest> exports = [];

  @override
  Future<ExportResult> export(ExportRequest request) async {
    exports.add(request);
    if (fail) throw const EngineException(EngineErrorCode.gpuLost);
    File(request.outPath).writeAsBytesSync([1, 2, 3]);
    return ExportResult(
      path: request.outPath,
      width: 360,
      height: 480,
      renderHash: request.plan.hash,
    );
  }

  @override
  Future<RenderPreview> openPreview(String sourcePath, {int maxLongEdge = 2048}) =>
      throw UnimplementedError();

  @override
  Future<void> updatePreview(int textureId, RenderPlan plan) async {}

  @override
  Future<void> closePreview(int textureId) async {}
}

EditStack _stack(String tool, int amount) {
  final params = tool == 'adjust.basic' ? {'exposure': amount} : {'amount': amount};
  final op = EditOp(id: 'o', type: tool, params: params, createdAt: DateTime(2026, 12, 23));
  return EditStack.empty.apply(op);
}

RenderPlan _plan(Project p, {PolicyContext policy = PolicyContext.standard}) =>
    projectPlan(p, registry: ToolRegistry.builtIn, policy: policy);

void main() {
  final t = DateTime(2026, 12, 23);
  Project project(String id, EditStack stack) =>
      Project(id: id, sourcePath: '/fake/$id.jpg', stack: stack, createdAt: t, updatedAt: t);

  group('썸네일 파일', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('thumbs'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('편집이 없으면 그리지 않는다 (카드는 원본)', () async {
      final engine = _WritingEngine();
      final thumbs = ProjectThumbs(engine: engine, dir: () async => dir);
      final p = project('p1', EditStack.empty);
      expect(await thumbs.of(p, _plan(p)), isNull);
      expect(engine.exports, isEmpty);
    });

    test('편집이 있으면 저장과 같은 길로 작게(워터마크 없이) 한 번만 그린다', () async {
      final engine = _WritingEngine();
      final thumbs = ProjectThumbs(engine: engine, dir: () async => dir);
      final p = project('p1', _stack('adjust.basic', 30));
      final plan = _plan(p);
      final path = await thumbs.of(p, plan);
      expect(path, '${dir.path}/${ProjectThumbs.fileName('p1', plan.hash)}');
      expect(File(path!).existsSync(), isTrue);
      expect(await thumbs.of(p, plan), path);
      expect(thumbs.cached('p1', plan), path);
      expect(engine.exports, hasLength(1));
      final r = engine.exports.single;
      expect(r.maxLongEdge, ProjectThumbs.longEdge);
      expect(r.watermark, isFalse);
      expect(r.plan.hash, plan.hash);
      expect(r.sourcePath, '/fake/p1.jpg');
    });

    test('편집이 바뀌면 새로 그리고 옛 그림은 지운다 (다른 프로젝트 것은 그대로)', () async {
      final engine = _WritingEngine();
      final thumbs = ProjectThumbs(engine: engine, dir: () async => dir);
      final a = project('p1', _stack('adjust.basic', 30));
      final other = project('p11', _stack('adjust.basic', 30));
      final first = await thumbs.of(a, _plan(a));
      final keep = await thumbs.of(other, _plan(other));
      final b = a.copyWith(stack: _stack('adjust.basic', 45));
      final second = await thumbs.of(b, _plan(b));
      expect(second, isNot(first));
      expect(File(first!).existsSync(), isFalse);
      expect(File(second!).existsSync(), isTrue);
      expect(File(keep!).existsSync(), isTrue, reason: 'p1 로 시작하는 다른 프로젝트 p11');
    });

    test('편집을 바꿨다가 되돌리면 지운 그림을 가리키지 않고 다시 그린다', () async {
      final engine = _WritingEngine();
      final thumbs = ProjectThumbs(engine: engine, dir: () async => dir);
      final a = project('p1', _stack('adjust.basic', 30));
      final b = a.copyWith(stack: _stack('adjust.basic', 45));
      await thumbs.of(a, _plan(a));
      await thumbs.of(b, _plan(b));
      expect(thumbs.cached('p1', _plan(a)), isNull);
      final again = await thumbs.of(a, _plan(a));
      expect(File(again!).existsSync(), isTrue);
      expect(engine.exports, hasLength(3));
    });

    test('줄 서는 동안 편집이 또 바뀌면 중간 계획은 건너뛰고 마지막만 그린다', () async {
      final engine = _WritingEngine();
      final thumbs = ProjectThumbs(engine: engine, dir: () async => dir);
      final plans = [
        for (final v in [10, 20, 30]) _plan(project('p1', _stack('adjust.basic', v))),
      ];
      final p = project('p1', _stack('adjust.basic', 30));
      final results = await Future.wait([for (final plan in plans) thumbs.of(p, plan)]);
      expect(results.take(2), everyElement(isNull));
      expect(results.last, isNotNull);
      expect(engine.exports.map((e) => e.plan.hash), [plans.last.hash]);
    });

    test('그리지 못하면 원본을 보여 주고, 같은 계획은 다시 그리지 않는다', () async {
      final engine = _WritingEngine(fail: true);
      final thumbs = ProjectThumbs(engine: engine, dir: () async => dir);
      final p = project('p1', _stack('adjust.basic', 30));
      expect(await thumbs.of(p, _plan(p)), isNull);
      expect(await thumbs.of(p, _plan(p)), isNull);
      expect(engine.exports, hasLength(1));
    });

    test('완전히 지운 프로젝트의 썸네일만 지운다', () async {
      final engine = _WritingEngine();
      final thumbs = ProjectThumbs(engine: engine, dir: () async => dir);
      final a = project('p1', _stack('adjust.basic', 30));
      final b = project('p2', _stack('adjust.basic', 30));
      final pa = await thumbs.of(a, _plan(a));
      final pb = await thumbs.of(b, _plan(b));
      await ProjectThumbs.forget(dir, ['p1']);
      expect(File(pa!).existsSync(), isFalse);
      expect(File(pb!).existsSync(), isTrue);
    });
  });

  testWidgets('진짜 저장기로 그리면 긴 변 480, 편집(밝게)이 실제로 보인다', (tester) async {
    final dir = Directory.systemTemp.createTempSync('thumbs_real');
    addTearDown(() => dir.deleteSync(recursive: true));
    final src = '${dir.path}/src.png';
    final gray = img.Image(width: 1200, height: 800)..clear(img.ColorRgb8(100, 100, 100));
    File(src).writeAsBytesSync(img.encodePng(gray));
    final thumbs = ProjectThumbs(
      engine: LiveFallbackRenderEngine(FakeRenderEngine(unsupported: true), DartExporter()),
      dir: () async => Directory('${dir.path}/thumbs')..createSync(),
    );
    final p = Project(
      id: 'p1',
      sourcePath: src,
      stack: _stack('adjust.basic', 40),
      createdAt: t,
      updatedAt: t,
    );
    final path = await tester.runAsync(() => thumbs.of(p, _plan(p)));
    final out = img.decodeJpg(File(path!).readAsBytesSync())!;
    expect((out.width, out.height), (480, 320));
    expect(out.getPixel(240, 160).r, greaterThan(110), reason: '밝게 한 편집이 썸네일에 들어가야 한다');
  });

  group('작업 카드', () {
    Image photoOf(WidgetTester tester, String id) => tester.widget<Image>(
      find.descendant(of: find.byKey(ValueKey('projects.thumb.$id')), matching: find.byType(Image)),
    );
    String fileOf(Image image) {
      final provider = image.image;
      final file = provider is ResizeImage ? provider.imageProvider : provider;
      return (file as FileImage).file.path;
    }

    testWidgets('편집한 모습을 보여 주고, 길게 누르는 동안만 원본을 보여 준다', (tester) async {
      final thumbs = FakeProjectThumbs(paths: {'p1': '/fake/thumbs/p1.edit.jpg'});
      final app = TestApp(projects: [project('p1', _stack('adjust.basic', 30))], thumbs: thumbs);
      await app.pump(tester, location: Routes.projects);
      await tester.pumpAndSettle();
      expect(fileOf(photoOf(tester, 'p1')), '/fake/thumbs/p1.edit.jpg');

      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('projects.thumb.p1'))),
      );
      await tester.pump(const Duration(milliseconds: 600)); // 길게 누르기 판정(500ms)보다 길게
      await tester.pumpAndSettle();
      expect(fileOf(photoOf(tester, 'p1')), '/fake/p1.jpg');
      final l = AppLocalizations.of(tester.element(find.byType(Scaffold).first));
      expect(find.text(l.projectsDuplicate), findsNothing, reason: '메뉴는 … 버튼에만');

      await gesture.up();
      await tester.pumpAndSettle();
      expect(fileOf(photoOf(tester, 'p1')), '/fake/thumbs/p1.edit.jpg');
      expect(tester.takeException(), isNull);
    });

    testWidgets('편집이 없는 작업은 썸네일을 부탁하지 않고 원본을 보여 준다', (tester) async {
      final thumbs = FakeProjectThumbs();
      final app = TestApp(projects: [project('p1', EditStack.empty)], thumbs: thumbs);
      await app.pump(tester, location: Routes.projects);
      await tester.pumpAndSettle();
      expect(thumbs.asked, isEmpty);
      expect(fileOf(photoOf(tester, 'p1')), '/fake/p1.jpg');
    });

    testWidgets('편집기에 가려진 동안엔 그리지 않고, 돌아오면 바뀐 편집으로 그린다', (tester) async {
      final thumbs = FakeProjectThumbs(paths: {'p1': '/fake/thumbs/p1.edit.jpg'});
      final first = project('p1', _stack('adjust.basic', 30));
      final app = TestApp(projects: [first], thumbs: thumbs);
      await app.pump(tester, location: Routes.projects);
      await tester.pumpAndSettle();
      // 홈의 내 필름과 작업 목록이 같은 계획을 부탁한다 (진짜 ProjectThumbs 는 한 번만 그린다).
      expect(thumbs.asked.toSet(), {('p1', _plan(first).hash)});
      final before = thumbs.asked.length;

      final context = tester.element(find.byKey(const ValueKey('projects.thumb.p1')));
      unawaited(GoRouter.of(context).push(Routes.editorWith(project: 'p1')));
      await tester.pumpAndSettle();
      final edited = first.copyWith(stack: _stack('adjust.basic', 45));
      await app.repo.save(edited);
      app.container.invalidate(projectsProvider);
      // 앱 안 DB 읽기는 실제 시간에서 끝난다.
      await tester.runAsync(() => app.container.read(projectsProvider.future));
      await tester.pumpAndSettle();
      final listed = app.container.read(projectsProvider).value!;
      expect(
        listed.single.stack.active.single.params['exposure'],
        45,
        reason: '카드가 바뀐 편집을 받아야 시험이 뜻이 있다',
      );
      expect(thumbs.asked, hasLength(before), reason: '편집기 뒤에서 그리지 않는다');

      GoRouter.of(context).pop();
      await tester.pumpAndSettle();
      expect(thumbs.asked.map((a) => a.$2), contains(_plan(edited).hash));
      expect(tester.takeException(), isNull);
    });

    testWidgets("'저장됨' 표시는 편집기와 같은 정책(만 14세 미만 상한)으로 본다", (tester) async {
      final kid = DateTime.now().year - 10;
      const policy = PolicyContext(ageBand: AgeBand.under14);
      final p = project('p1', _stack('face.shape.slim', 90));
      final capped = _plan(p, policy: policy).hash;
      expect(capped, isNot(_plan(p).hash), reason: '상한이 계획을 바꿔야 이 시험이 뜻이 있다');
      final app = TestApp(
        settings: AppSettings(onboardingDone: true, birthYear: kid),
        projects: [p.copyWith(exportedHash: capped)],
      );
      await app.pump(tester, location: Routes.projects);
      await tester.pumpAndSettle();
      final l = AppLocalizations.of(tester.element(find.byType(Scaffold).first));
      expect(find.text(l.projectsSaved), findsOneWidget);
    });
  });
}
