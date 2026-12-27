import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/testing.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/widgets/bc_top_bar.dart';
import 'package:beautychange/core/widgets/photo_pick.dart';
import 'package:beautychange/features/batch/batch_look.dart';
import 'package:beautychange/features/batch/batch_maker.dart';
import 'package:beautychange/features/batch/batch_page.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/editor_page.dart';
import 'package:beautychange/features/editor/photo_choices.dart';
import 'package:beautychange/features/paywall/paywall_page.dart';
import 'package:beautychange/features/presets/preset_store.dart';
import 'package:beautychange/l10n/gen/app_localizations_en.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/face_fixture.dart';
import 'support/fake_batch.dart';
import 'support/test_app.dart';

/// 여러 장 보정 (ADR 0052).
class _PickyEngine extends FakeRenderEngine {
  final Set<String> bad = {};

  @override
  Future<ExportResult> export(ExportRequest request) {
    if (bad.contains(request.sourcePath)) throw const EngineException(EngineErrorCode.gpuLost);
    return super.export(request);
  }
}

/// 가짜 사진은 큰 그림이 끝내 안 열려 도는 표시가 남는다 → 멈출 때까지가 아니라 정해진 만큼만 돌린다.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

void main() {
  final en = AppLocalizationsEn();
  final free = builtInFilters.first;
  final preset = BeautyPreset(
    id: 'mine',
    name: '내 톤',
    values: const {
      'beauty.auto': {'amount': 40},
      adjustTool: {'exposure': 5, 'saturation': 12},
    },
  );

  group('보정 한 벌 → 편집 기록', () {
    Map<String, Map<String, Object?>> ops(EditStack s) => {
      for (final x in RenderPlan.build(s).steps) x.tool.id: x.params,
    };

    test('아무것도 안 고르면 빈 기록', () {
      expect(const BatchLook().isEmpty, isTrue);
      expect(const BatchLook().stackFor(hasFace: true, auto: const {}).active, isEmpty);
    });

    test('얼굴 보정은 얼굴이 있는 사진에만, 자동 톤은 잰 값의 세기만큼', () {
      final look = const BatchLook(beauty: 60, tone: 50).withFilter(free.id, 70);
      final face = ops(look.stackFor(hasFace: true, auto: {'exposure': 20, 'contrast': 10}));
      expect(face[beautyAutoTool]!['amount'], 60);
      expect(face[adjustTool]!['exposure'], 10);
      expect(face[filterTool], containsPair('amount', 70));
      final none = ops(look.stackFor(hasFace: false, auto: null));
      expect(none.keys, [filterTool]);
    });

    test('내 보정 위에 여기서 고른 것이 덮고, 내 보정의 다른 값은 남는다', () {
      final look = const BatchLook(beauty: 80, tone: 100).withPreset(preset);
      final got = ops(look.stackFor(hasFace: true, auto: {'exposure': 30}));
      expect(got[beautyAutoTool]!['amount'], 80);
      expect(got[adjustTool]!['exposure'], 30);
      expect(got[adjustTool]!['saturation'], 12);
    });
  });

  late BatchScript script;
  late _PickyEngine engine;
  setUp(() {
    script = BatchScript();
    engine = _PickyEngine();
  });

  TestApp app({
    FakePermissionGateway? permissions,
    FakeMediaLibrary? media,
    FakePhotoGallery? gallery,
    AppSettings settings = const AppSettings(onboardingDone: true, birthYear: 1998),
  }) => TestApp(
    settings: settings,
    extraPrefs: {galleryPromptedKey: true},
    permissions: permissions,
    media: media,
    gallery: gallery,
    render: engine,
    extraOverrides: [batchMakerProvider.overrideWith((ref) => FakeBatchMaker(ref, script))],
  );

  Finder key(String k) => find.byKey(ValueKey(k));
  Future<TestApp> open(WidgetTester tester, int n, {TestApp? with_}) async {
    final a = with_ ?? app();
    await a.pump(tester, location: Routes.batchWith([for (var i = 0; i < n; i++) '/fake/$i.jpg']));
    return a;
  }

  Future<void> tap(WidgetTester tester, String k) async {
    await tester.ensureVisible(key(k));
    await tester.tap(key(k));
    await settle(tester);
  }

  Future<void> pickFilter(WidgetTester tester, String id) async {
    // 필터 줄은 길어서 그 필터를 바로 고른 것으로.
    tester.widget<FilterChoices>(find.byType(FilterChoices)).onSelect(id);
    await settle(tester);
  }

  bool canSave(WidgetTester tester) =>
      tester.widget<BcSaveButton>(key('batch.save')).onPressed != null;
  List<String> made() => [for (final e in engine.exports) e.sourcePath];

  group('고르기', () {
    testWidgets('권한이 없으면 시스템 고르기로 여러 장, 두 장부터 여러 장 보정으로', (tester) async {
      final a = app()..systemPicksResult = ['/fake/a.jpg', '/fake/b.jpg'];
      await a.pump(tester);
      await tap(tester, 'home.go.edit');
      expect(a.systemPickMax, batchMaxPhotos);
      expect(find.byType(BatchPage), findsOneWidget);
      expect(key('batch.item.1'), findsOneWidget);
    });

    testWidgets('한 장이면 지금처럼 편집기로', (tester) async {
      final a = app()..systemPicksResult = ['/fake/a.jpg'];
      await a.pump(tester);
      await tap(tester, 'home.go.edit');
      expect(find.byType(EditorPage), findsOneWidget);
      expect(find.byType(BatchPage), findsNothing);
    });

    testWidgets('격자: 처음엔 누르면 바로 한 장, [여러 장]을 켜면 번호로 고르고 다시 누르면 풀린다', (tester) async {
      FakePermissionGateway allowed() => FakePermissionGateway(
        states: {
          PermissionKind.photosFull: PermissionState.granted,
          PermissionKind.photosAdd: PermissionState.notRequired,
        },
      );
      final a = app(permissions: allowed(), gallery: FakePhotoGallery(count: 6));
      await a.pump(tester);
      await tap(tester, 'home.go.edit');
      final tiles = find.descendant(of: find.byType(SliverGrid), matching: find.byType(Image));
      expect(tiles, findsWidgets);
      await tap(tester, 'gallery.multi');
      expect(key('gallery.multi'), findsNothing);
      await tester.tap(tiles.at(0));
      await tester.tap(tiles.at(2));
      await settle(tester);
      expect(find.text(en.galleryDoneButton(2, batchMaxPhotos)), findsOneWidget);
      // 고른 사진을 한 번 더 누르면 풀린다 (번호도 하나 빠진다), 다시 누르면 다시 고른다.
      await tester.tap(tiles.at(2));
      await settle(tester);
      expect(find.text(en.galleryDoneButton(1, batchMaxPhotos)), findsOneWidget);
      await tester.tap(tiles.at(2));
      await settle(tester);
      expect(find.byType(BatchPage), findsNothing);
      await tester.tap(find.text(en.galleryDoneButton(2, batchMaxPhotos)));
      await settle(tester);
      expect(find.byType(BatchPage), findsOneWidget);
      expect(key('batch.item.2'), findsNothing);

      a.router.go(Routes.home);
      await settle(tester);
      await tap(tester, 'home.go.edit');
      await tester.tap(tiles.at(1));
      await settle(tester);
      expect(find.byType(EditorPage), findsOneWidget);
    });
  });

  testWidgets('고른 필터가 모든 사진에 들어가 저장된다. 다 저장하면 저장 버튼이 꺼지고, 바꾸면 다시 켜진다', (tester) async {
    final a = await open(tester, 3);
    expect(canSave(tester), isFalse, reason: '아직 아무것도 안 바꿨다');
    await pickFilter(tester, free.id);
    expect(canSave(tester), isTrue);
    await tap(tester, 'batch.save');
    expect(made(), ['/fake/0.jpg', '/fake/1.jpg', '/fake/2.jpg']);
    for (final e in engine.exports) {
      expect(e.plan.steps.single.params['filter'], free.id);
    }
    expect(a.media.saved, hasLength(3));
    expect(find.text(en.batchDoneTitle(3)), findsOneWidget);
    await tester.tap(find.text(en.batchLeaveStay));
    await settle(tester);
    expect(canSave(tester), isFalse);
    await tap(tester, 'batch.tab.beauty');
    await tester.tap(find.byType(Slider));
    await settle(tester);
    expect(canSave(tester), isTrue);
  });

  testWidgets('얼굴이 있는 사진에만 원탭 보정이 들어가고, 안 바뀐 사진은 저장하지 않고 알린다', (tester) async {
    script
      ..faces['/fake/1.jpg'] = [testFace()]
      ..tone = null;
    await open(tester, 3);
    await tap(tester, 'batch.tab.beauty');
    await tester.tap(find.byType(Slider));
    await settle(tester);
    await tap(tester, 'batch.save');
    expect(made(), ['/fake/1.jpg']);
    expect(engine.exports.single.plan.steps.single.tool.id, beautyAutoTool);
    expect(find.text(en.batchDoneTitle(1)), findsOneWidget);
    expect(find.text(en.batchUnchanged(2)), findsOneWidget);
  });

  testWidgets('얼굴이 한 장도 없으면 원탭 보정 막대가 없다 (자동 톤만)', (tester) async {
    await open(tester, 2);
    await tap(tester, 'batch.tab.beauty');
    expect(find.text(en.toolBeautyAuto), findsNothing);
    expect(find.text(en.toolAutoTone), findsWidgets);
  });

  testWidgets('저장해 둔 내 보정을 누르면 입고 다시 누르면 벗는다. 없으면 탭이 없다', (tester) async {
    script.faces['/fake/0.jpg'] = [testFace()];
    final a = await open(tester, 2);
    expect(key('batch.tab.preset'), findsNothing);
    await a.container.read(presetsProvider.notifier).add(preset);
    await settle(tester);
    await tap(tester, 'batch.tab.preset');
    await tap(tester, 'batch.preset.mine');
    expect(canSave(tester), isTrue);
    await tap(tester, 'batch.preset.mine');
    expect(canSave(tester), isFalse);
  });

  testWidgets('한 장이 실패해도 나머지는 저장하고, 다시 누르면 그 사진만', (tester) async {
    await open(tester, 3);
    await pickFilter(tester, free.id);
    engine.bad.add('/fake/1.jpg');
    await tap(tester, 'batch.save');
    expect(made(), ['/fake/0.jpg', '/fake/2.jpg']);
    expect(find.text(en.batchFailed(1)), findsOneWidget);
    await tester.tap(find.text(en.batchLeaveStay));
    await settle(tester);
    expect(key('batch.mark.1.failed'), findsOneWidget);
    engine.bad.clear();
    await tap(tester, 'batch.save');
    expect(made(), ['/fake/0.jpg', '/fake/2.jpg', '/fake/1.jpg']);
    await tester.tap(find.text(en.batchLeaveStay));
    await settle(tester);
    expect(key('batch.mark.1.failed'), findsNothing);
  });

  testWidgets('보관함이 거절하면 저장했다고 하지 않는다', (tester) async {
    await open(
      tester,
      2,
      with_: app(media: FakeMediaLibrary(failWith: EngineErrorCode.unknown)),
    );
    await pickFilter(tester, free.id);
    await tap(tester, 'batch.save');
    expect(find.text(en.batchDoneTitle(2)), findsNothing);
    expect(find.text(en.batchFailed(2)), findsOneWidget);
    expect(canSave(tester), isTrue);
  });

  testWidgets('저장하는 동안 몇 장째인지 보이고, 그만두면 지금 장까지만. 그동안 나가지 못한다', (tester) async {
    await open(tester, 4);
    await pickFilter(tester, free.id);
    script.onRest = () async {
      if (script.rests == 1) {
        await tester.pump();
        expect(find.text(en.batchProgress(1, 4)), findsOneWidget);
        expect(key('batch.strip'), findsNothing);
        tester.widget<TextButton>(key('batch.stop')).onPressed!();
      }
    };
    await tap(tester, 'batch.save');
    expect(made(), hasLength(2), reason: '누른 뒤 하던 한 장까지');
    expect(find.text(en.batchDoneTitle(2)), findsOneWidget);
  });

  // 필터는 전부 무료지만, PRO 때 저장해 둔 내 보정에는 PRO 도구가 들어 있을 수 있다.
  group('PRO 도구가 든 내 보정', () {
    final film = BeautyPreset(
      id: 'film',
      name: '필름',
      values: const {
        'effect.film': {'dust': 40},
        adjustTool: {'exposure': 5},
      },
    );

    Future<TestApp> openWith(WidgetTester tester) async {
      expect(ToolRegistry.builtIn['effect.film']!.tier, ToolTier.pro);
      final a = await open(tester, 2);
      await a.container.read(presetsProvider.notifier).add(film);
      await settle(tester);
      await tap(tester, 'batch.tab.preset');
      await tap(tester, 'batch.preset.film');
      await tap(tester, 'batch.save');
      expect(find.text(en.exportProTitle), findsOneWidget);
      expect(engine.exports, isEmpty);
      return a;
    }

    testWidgets('빼고 저장: PRO 도구만 빠진다', (tester) async {
      await openWith(tester);
      await tester.tap(find.text(en.exportWithoutProButton));
      await settle(tester);
      expect(engine.exports, hasLength(2));
      expect(engine.exports.first.plan.steps.map((s) => s.tool.id), [adjustTool]);
    });

    testWidgets('PRO 보기로 가면 저장하지 않고 결제 화면이 열린다', (tester) async {
      await openWith(tester);
      await tester.tap(find.text(en.exportSeeProButton));
      await settle(tester);
      expect(find.byType(PaywallPage), findsOneWidget);
      expect(engine.exports, isEmpty);
    });
  });

  testWidgets('이 사진만 고치기: 지금 보정을 들고 편집기로, 바꾸고 오면 그 사진만 다르게 남는다', (tester) async {
    final a = await open(tester, 2);
    await pickFilter(tester, free.id);
    await tap(tester, 'batch.item.1');
    await tap(tester, 'batch.one');
    expect(find.byType(EditorPage), findsOneWidget);
    final id = tester.widget<EditorPage>(find.byType(EditorPage)).projectId!;
    final args = EditorArgs(projectId: id);
    final c = a.container.read(editorControllerProvider(args).notifier);
    expect(
      a.container.read(editorControllerProvider(args)).stack.active.single.params['filter'],
      free.id,
    );
    await c.undo();
    c
      ..openTool(ToolRegistry.builtIn[adjustTool]!)
      ..setParam('exposure', 30);
    await c.applyTool();
    a.router.pop();
    await settle(tester);
    expect(key('batch.mark.1.own'), findsOneWidget);
    expect(find.text(en.batchOwnHint), findsOneWidget);
    await tap(tester, 'batch.save');
    expect(engine.exports, hasLength(2));
    expect(engine.exports[0].plan.steps.single.tool.id, filterTool);
    expect(engine.exports[1].plan.steps.single.tool.id, adjustTool);
    await tester.tap(find.text(en.batchLeaveStay));
    await settle(tester);
    await tap(tester, 'batch.together');
    expect(key('batch.mark.1.own'), findsNothing);
    expect(canSave(tester), isTrue);
  });

  testWidgets('편집기에 갔다가 안 바꾸고 오면 계속 같이 보정한다', (tester) async {
    final a = await open(tester, 2);
    await pickFilter(tester, free.id);
    await tap(tester, 'batch.one');
    a.router.pop();
    await settle(tester);
    expect(key('batch.mark.0.own'), findsNothing);
  });

  testWidgets('안 바꾸고 나온 뒤 보정을 바꾸고 다시 들어가면 새 보정으로 열린다', (tester) async {
    final a = await open(tester, 2);
    final other = builtInFilters[1];
    await pickFilter(tester, free.id);
    await tap(tester, 'batch.one');
    a.router.pop();
    await settle(tester);
    await pickFilter(tester, other.id);
    await tap(tester, 'batch.one');
    final id = tester.widget<EditorPage>(find.byType(EditorPage)).projectId!;
    final s = a.container.read(editorControllerProvider(EditorArgs(projectId: id)));
    expect(s.stack.active.single.params['filter'], other.id);
    a.router.pop();
    await settle(tester);
    expect(key('batch.mark.0.own'), findsNothing, reason: '바꾼 게 없으니 계속 같이 보정한다');
  });

  testWidgets('따로 고친 것을 같이 보정으로 돌려도 그 작업은 남고, 다시 고치면 새 작업이다', (tester) async {
    final a = await open(tester, 1);
    await pickFilter(tester, free.id);
    await tap(tester, 'batch.one');
    final first = tester.widget<EditorPage>(find.byType(EditorPage)).projectId!;
    final c = a.container.read(editorControllerProvider(EditorArgs(projectId: first)).notifier)
      ..openTool(ToolRegistry.builtIn[adjustTool]!)
      ..setParam('exposure', 30);
    await c.applyTool();
    a.router.pop();
    await settle(tester);
    await tap(tester, 'batch.together');
    await tap(tester, 'batch.one');
    expect(tester.widget<EditorPage>(find.byType(EditorPage)).projectId, isNot(first));
    expect((await a.repo.find(first))!.stack.active, hasLength(2));
  });

  testWidgets('편집기에서 저장하고 오면 또 저장하지 않는다. 저장한 뒤 더 고쳤으면 저장한다', (tester) async {
    final a = await open(tester, 1);
    await pickFilter(tester, free.id);
    await tap(tester, 'batch.one');
    final id = tester.widget<EditorPage>(find.byType(EditorPage)).projectId!;
    Future<void> saveThere() async {
      await tester.tap(key('editor.save'));
      await settle(tester);
      await tester.tap(find.text(en.exportContinue));
      await settle(tester);
    }

    await saveThere();
    a.router.pop();
    await settle(tester);
    expect(a.media.saved, hasLength(1));
    expect(canSave(tester), isFalse);
    await tap(tester, 'batch.one');
    final c = a.container.read(editorControllerProvider(EditorArgs(projectId: id)).notifier)
      ..openTool(ToolRegistry.builtIn[adjustTool]!)
      ..setParam('exposure', 30);
    await c.applyTool();
    a.router.pop();
    await settle(tester);
    expect(canSave(tester), isTrue);
  });

  testWidgets('빼기·더 넣기 (같은 사진은 한 번만). 다 빼면 고르기 버튼만 남는다', (tester) async {
    final a = await open(tester, 2);
    a.systemPicksResult = ['/fake/0.jpg', '/fake/9.jpg'];
    await tap(tester, 'batch.add');
    expect(a.systemPickMax, batchMaxPhotos - 2);
    expect(key('batch.item.2'), findsOneWidget);
    expect(key('batch.item.3'), findsNothing);
    for (var i = 0; i < 3; i++) {
      await tap(tester, 'batch.remove');
    }
    expect(find.text(en.batchEmpty), findsOneWidget);
    a.systemPicksResult = ['/fake/5.jpg'];
    await tap(tester, 'batch.pick');
    expect(key('batch.item.0'), findsOneWidget);
  });

  testWidgets('열 수 없는 사진은 빼고 알린다', (tester) async {
    script.broken.add('/fake/1.jpg');
    await open(tester, 3);
    expect(key('batch.item.1'), findsOneWidget);
    expect(key('batch.item.2'), findsNothing);
    expect(find.text(en.errorDecode), findsOneWidget);
  });

  testWidgets('저장 안 한 보정이 있으면 나갈 때 묻고, 안 바꿨거나 저장했으면 그냥 나간다', (tester) async {
    await open(tester, 2);
    await tester.tap(find.byTooltip(en.commonClose));
    await settle(tester);
    expect(find.byType(BatchPage), findsNothing);
    await tester.pumpWidget(const SizedBox());
    final a = await open(tester, 2);
    await pickFilter(tester, free.id);
    await tester.tap(find.byTooltip(en.commonClose));
    await settle(tester);
    expect(find.text(en.batchLeaveTitle), findsOneWidget);
    await tester.tap(find.text(en.collageLeaveGo));
    await settle(tester);
    expect(find.byType(BatchPage), findsNothing);
    expect(a.media.saved, isEmpty);
  });

  testWidgets('원본도 함께 저장: 처음 한 번만', (tester) async {
    final a = await open(
      tester,
      1,
      with_: app(
        settings: const AppSettings(onboardingDone: true, birthYear: 1998, saveOriginal: true),
      ),
    );
    await pickFilter(tester, free.id);
    await tap(tester, 'batch.save');
    expect(a.media.saved, hasLength(2));
    await tester.tap(find.text(en.batchLeaveStay));
    await settle(tester);
    await pickFilter(tester, builtInFilters[1].id);
    await tap(tester, 'batch.save');
    expect(a.media.saved, hasLength(3));
  });

  testWidgets('위치를 지울 수 없는 원본은 넣지 않고, 끝난 판에서 알린다', (tester) async {
    final a = await open(
      tester,
      1,
      with_: app(
        settings: const AppSettings(onboardingDone: true, birthYear: 1998, saveOriginal: true),
      ),
    );
    a.dirs.unreadable = true;
    await pickFilter(tester, free.id);
    await tap(tester, 'batch.save');
    expect(a.media.saved, hasLength(1));
    expect(find.text(en.saveOriginalSkipped), findsOneWidget);
  });
}
