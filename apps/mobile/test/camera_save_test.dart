// 카메라 확인 화면 [저장] (ADR 0019 보탬, 오너 2026-12-22 ②): 무료 사용자가 PRO 필터로 찍으면
// 막지 않고 고르게 한다 — 필터 빼고 원본 저장 / PRO 알아보기. [편집]은 필터 입히기 전 사진 + 필터 한 줄.
import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/testing.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/billing/entitlements_notifier.dart';
import 'package:beautychange/features/camera/camera_controller.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/editor_page.dart';
import 'package:beautychange/features/paywall/paywall_page.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/test_app.dart';

Future<void> settle(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.pump(const Duration(seconds: 1));
  await tester.pumpAndSettle();
}

final FilterDef proFilter = builtInFilters.firstWhere((f) => f.isPro);
final FilterDef freeFilter = builtInFilters.firstWhere((f) => !f.isPro && f.id != 'original');

/// 카메라를 열고 [filter] 로 찍은 확인 화면까지. [keepRaw] = 엔진이 필터 입히기 전 사진을 남김.
Future<TestApp> shoot(
  WidgetTester tester, {
  required FilterDef filter,
  bool keepRaw = true,
  Map<String, Map<String, Object>> ops = const {},
  bool pro = false,
  bool fullEngine = true,
  FakeMediaLibrary? media,
  FakePermissionGateway? permissions,
}) async {
  final app = TestApp(media: media, permissions: permissions, fullEngine: fullEngine);
  app.camera
    ..keepRaw = keepRaw
    ..rawFilterId = filter.id
    ..rawOps = ops
    ..rawFilterAmount = 70;
  await app.pump(tester, location: Routes.cameraWith(filterId: filter.id));
  await settle(tester);
  if (pro) {
    app.container.read(entitlementsProvider.notifier).entitlements = const Entitlements(
      isPro: true,
    );
  }
  await tester.tap(find.bySemanticsLabel(en.cameraShutter));
  await settle(tester);
  expect(find.byKey(const ValueKey('camera.review.save')), findsOneWidget);
  return app;
}

Future<void> tapSave(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('camera.review.save')));
  await settle(tester);
}

EditorArgs argsOf(EditorPage p) => EditorArgs(
  sourcePath: p.sourcePath,
  projectId: p.projectId,
  category: p.category,
  rotateTurns: p.rotateTurns,
  filterId: p.filterId,
  filterAmount: p.filterAmount,
  opsJson: p.opsJson,
  openTool: p.openTool,
);

/// 저장한 계획의 필터 줄 (없으면 빈 목록).
List<(String?, num?)> filtersOf(ExportRequest r) => [
  for (final s in r.plan.steps)
    if (s.tool.id == 'filter.lut') (s.params['filter'] as String?, s.params['amount'] as num?),
];

/// 저장한 계획의 회전 각도 (회전 줄이 없으면 null).
num? angleOf(ExportRequest r) => [
  for (final s in r.plan.steps)
    if (s.tool.id == 'edit.rotate') s.params['angle'] as num?,
].firstOrNull;

void main() {
  testWidgets('확인 화면에서 돌려 둔 방향 그대로 저장한다 (원본 위에 필터를 다시 입힐 때도)', (tester) async {
    final app = await shoot(tester, filter: freeFilter);
    await tester.tap(find.byKey(const ValueKey('camera.rotate')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('camera.rotate')));
    await tester.pump();
    await tapSave(tester);
    final r = app.render.exports.single;
    expect(angleOf(r), 180);
    expect(filtersOf(r), [(freeFilter.id, 70)]);
  });

  testWidgets('필터가 이미 들어간 사진(원본 없음)도 돌린 방향은 저장에 넣는다', (tester) async {
    final app = await shoot(tester, filter: freeFilter, keepRaw: false);
    await tester.tap(find.byKey(const ValueKey('camera.rotate')));
    await tester.pump();
    await tapSave(tester);
    final r = app.render.exports.single;
    expect(angleOf(r), 90);
    expect(filtersOf(r), isEmpty);
  });

  testWidgets('찍은 뒤: 글자·스티커·그리기를 누르면 그 도구가 열린 편집기로, 필터는 그대로 따라간다', (tester) async {
    for (final id in ['overlay.text', 'overlay.sticker', 'overlay.draw']) {
      final app = await shoot(tester, filter: freeFilter, fullEngine: false);
      await tester.tap(find.byKey(ValueKey('camera.review.$id')));
      // 가짜 사진이라 편집기가 계속 '여는 중'이다 → 다 멈추길 기다리지 않는다.
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      final page = tester.widget<EditorPage>(find.byType(EditorPage));
      expect((page.openTool, page.filterId, page.filterAmount), (id, freeFilter.id, 70));
      final args = app.container.read(editorControllerProvider(argsOf(page)));
      expect(args.draft?.tool.id, id);
      expect(args.stack.active.single.type, 'filter.lut');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('공유: 보관함 권한을 묻지 않고, 저장과 같은 그림을 공유 창으로 보내고, 화면은 남는다', (tester) async {
    final app = await shoot(tester, filter: freeFilter);
    await tester.tap(find.byKey(const ValueKey('camera.review.share')));
    await settle(tester);
    expect(filtersOf(app.render.exports.single), [(freeFilter.id, 70)]);
    expect(app.sharer.shared.single.path, app.render.exports.single.outPath);
    expect(app.media.saved, isEmpty);
    expect(app.permissions.requested, isNot(contains(PermissionKind.photosAdd)));
    expect(find.byKey(const ValueKey('camera.review.save')), findsOneWidget);
    expect(find.text(en.captureSavedToast), findsNothing);
  });

  testWidgets('무료 + PRO 필터는 공유도 저장과 같은 판정을 거친다', (tester) async {
    final app = await shoot(tester, filter: proFilter);
    await tester.tap(find.byKey(const ValueKey('camera.review.share')));
    await settle(tester);
    expect(find.text(en.captureProTitle), findsOneWidget);
    expect(app.sharer.shared, isEmpty);
    await tester.tap(find.text(en.captureWithoutProButton));
    await settle(tester);
    expect(filtersOf(app.render.exports.single), isEmpty);
    expect(app.sharer.shared, hasLength(1));
    expect(app.media.saved, isEmpty);
  });

  testWidgets('원본 보기는 누르고 있는 동안만, 다시 찍기는 카메라로 돌아간다', (tester) async {
    final app = await shoot(tester, filter: freeFilter);
    String path() =>
        (tester.widget<Image>(find.byKey(const ValueKey('camera.review.photo'))).image as FileImage)
            .file
            .path;
    final baked = path();
    final g = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('camera.review.compare'))),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(path(), '/fake/capture_1_raw.jpg');
    await g.up();
    await tester.pump();
    expect(path(), baked);
    await tester.tap(find.byKey(const ValueKey('camera.review.retake')));
    await settle(tester);
    expect(find.byKey(const ValueKey('camera.review')), findsNothing);
    expect(app.container.read(cameraControllerProvider).status, CameraStatus.ready);
    expect(find.byKey(const ValueKey('camera.pickerOpen')), findsOneWidget);
  });

  testWidgets('카메라 묶음으로 찍으면 필터·빛·입자·날짜가 저장에 다 들어가고, 편집기에선 한 번에 되돌려진다', (tester) async {
    final camera = builtInCameras.firstWhere((c) => c.id == 'digicam');
    final app = TestApp();
    app.camera
      ..keepRaw = true
      ..rawFilterId = camera.filterId
      ..rawFilterAmount = 100
      ..rawOps = ({...camera.ops}..remove('filter.lut'));
    await app.pump(tester, location: Routes.cameraWith(filterId: 'camera:digicam'));
    await settle(tester);
    expect(app.camera.left?.ops.keys, camera.ops.keys.where((k) => k != 'filter.lut'));
    await tester.tap(find.bySemanticsLabel(en.cameraShutter));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('camera.review.edit')));
    await settle(tester);
    final page = tester.widget<EditorPage>(find.byType(EditorPage));
    final editor = editorControllerProvider(argsOf(page));
    final ops = app.container.read(editor).stack.active;
    expect({for (final o in ops) o.type: o.params}, camera.ops);
    await app.container.read(editor.notifier).undo();
    expect(app.container.read(editor).stack.active, isEmpty);
  });

  testWidgets('카메라 묶음 그대로 [저장]: 저장 계획에도 같은 값이 든다', (tester) async {
    final camera = builtInCameras.firstWhere((c) => c.id == 'night_flash');
    final app = await shoot(
      tester,
      filter: builtInFilters.firstWhere((f) => f.id == camera.filterId),
      ops: {...camera.ops}..remove('filter.lut'),
    );
    await tapSave(tester);
    final steps = {
      for (final s in app.render.exports.single.plan.steps) s.tool.id: s.params['amount'],
    };
    expect(steps['effect.flash'], camera.ops['effect.flash']!['amount']);
    expect(steps['effect.grain'], camera.ops['effect.grain']!['amount']);
  });

  testWidgets('돌리지 않았으면 회전 줄이 없다', (tester) async {
    final app = await shoot(tester, filter: freeFilter);
    await tapSave(tester);
    expect(angleOf(app.render.exports.single), isNull);
  });

  testWidgets('무료 + PRO 필터: 저장하면 고르게 하고, 필터 빼고 저장 = 입히기 전 사진을 그대로', (tester) async {
    final app = await shoot(tester, filter: proFilter);
    await tapSave(tester);
    expect(find.text(en.captureProTitle), findsOneWidget);
    expect(find.text(en.captureProBody), findsOneWidget);
    expect(app.render.exports, isEmpty);
    expect(app.media.saved, isEmpty);

    await tester.tap(find.text(en.captureWithoutProButton));
    await settle(tester);
    final r = app.render.exports.single;
    expect(r.sourcePath, '/fake/capture_1_raw.jpg');
    expect(filtersOf(r), isEmpty);
    expect(app.media.saved, [r.outPath]);
    expect(find.text(en.captureSavedToast), findsOneWidget);
    expect(find.byKey(const ValueKey('camera.review.save')), findsNothing); // 다시 찍을 수 있게 닫힘
  });

  testWidgets('무료 + PRO 필터: PRO 알아보기는 결제 화면으로 가고 저장은 안 한다', (tester) async {
    final app = await shoot(tester, filter: proFilter);
    await tapSave(tester);
    await tester.tap(find.text(en.exportSeeProButton));
    await settle(tester);
    expect(find.byType(PaywallPage), findsOneWidget);
    expect(app.media.saved, isEmpty);
  });

  testWidgets('PRO 사용자는 고르지 않고 원본 위에 찍은 필터·세기 그대로 저장한다', (tester) async {
    final app = await shoot(tester, filter: proFilter, pro: true);
    await tapSave(tester);
    expect(find.text(en.captureProTitle), findsNothing);
    final r = app.render.exports.single;
    expect(r.sourcePath, '/fake/capture_1_raw.jpg');
    expect(filtersOf(r), [(proFilter.id, 70)]);
    expect(r.watermark, isFalse);
    expect(r.maxLongEdge, 0);
    expect(app.media.saved, [r.outPath]);
  });

  testWidgets('무료 필터는 무료 사용자도 바로 저장된다', (tester) async {
    final app = await shoot(tester, filter: freeFilter);
    await tapSave(tester);
    expect(find.text(en.captureProTitle), findsNothing);
    expect(filtersOf(app.render.exports.single), [(freeFilter.id, 70)]);
    expect(app.media.saved, hasLength(1));
  });

  testWidgets('입히기 전 사진을 못 남기는 엔진이면 필터를 뺄 수 없다고 하고 PRO 로만 안내한다', (tester) async {
    final app = await shoot(tester, filter: proFilter, keepRaw: false);
    await tapSave(tester);
    expect(find.text(en.captureProBodyBaked), findsOneWidget);
    expect(find.text(en.captureWithoutProButton), findsNothing);
    expect(app.media.saved, isEmpty);
  });

  testWidgets('원본 없는 엔진이라도 무료 필터면 찍은 사진을 다시 입히지 않고 저장한다', (tester) async {
    final app = await shoot(tester, filter: freeFilter, keepRaw: false);
    await tapSave(tester);
    final r = app.render.exports.single;
    expect(r.sourcePath, '/fake/capture_1.jpg');
    expect(filtersOf(r), isEmpty);
  });

  testWidgets('보관함에 못 넣으면 저장했다고 하지 않고 확인 화면을 남긴다', (tester) async {
    await shoot(
      tester,
      filter: freeFilter,
      media: FakeMediaLibrary(failWith: EngineErrorCode.busy),
    );
    await tapSave(tester);
    expect(find.text(en.captureSavedToast), findsNothing);
    expect(find.byKey(const ValueKey('camera.review.save')), findsOneWidget);
  });

  testWidgets('보관함 권한을 안 주면 보관함에 넣지 않고 저장했다고도 하지 않는다', (tester) async {
    final app = await shoot(
      tester,
      filter: freeFilter,
      permissions: FakePermissionGateway(
        states: {
          PermissionKind.camera: PermissionState.granted,
          PermissionKind.photosAdd: PermissionState.denied,
        },
        grantOnRequest: false,
      ),
    );
    await tester.tap(find.byKey(const ValueKey('camera.review.save')));
    await settle(tester);
    // 사전 안내가 뜨면 '나중에'.
    final later = find.text(en.commonLater);
    if (later.evaluate().isNotEmpty) {
      await tester.tap(later);
      await settle(tester);
    }
    expect(app.media.saved, isEmpty);
    expect(find.text(en.captureSavedToast), findsNothing);
  });

  testWidgets('[편집]은 필터 입히기 전 사진 + 찍은 필터·세기 한 줄로 연다 (편집기에서 바꾸거나 뺄 수 있게)', (tester) async {
    final app = await shoot(tester, filter: proFilter);
    await tester.tap(find.byKey(const ValueKey('camera.review.edit')));
    await settle(tester);
    final page = tester.widget<EditorPage>(find.byType(EditorPage));
    expect(page.sourcePath, '/fake/capture_1_raw.jpg');
    final args = EditorArgs(
      sourcePath: page.sourcePath,
      filterId: page.filterId,
      filterAmount: page.filterAmount,
    );
    final ops = app.container.read(editorControllerProvider(args)).stack.active;
    expect(ops.map((o) => (o.type, o.params['filter'], o.params['amount'])), [
      ('filter.lut', proFilter.id, 70),
    ]);
  });

  testWidgets('원본 없는 엔진이면 [편집]은 예전처럼 찍은 사진만 연다', (tester) async {
    await shoot(tester, filter: proFilter, keepRaw: false);
    await tester.tap(find.byKey(const ValueKey('camera.review.edit')));
    await settle(tester);
    final page = tester.widget<EditorPage>(find.byType(EditorPage));
    expect(page.sourcePath, '/fake/capture_1.jpg');
    expect(page.filterId, isNull);
  });

  testWidgets('템플릿에서 필터를 골라 연 카메라는 셔터를 누르면 그 필터 그대로 찍힌다 (띠가 원본에 남지 않음)', (tester) async {
    final app = TestApp();
    await app.pump(tester, location: Routes.cameraWith(filterId: freeFilter.id));
    await settle(tester);
    await tester.tap(find.bySemanticsLabel(en.cameraShutter));
    await settle(tester);
    expect(app.camera.captures, 1);
    expect(app.container.read(cameraControllerProvider).filter?.id, freeFilter.id);
  });

  testWidgets('글자를 아주 크게 해도 확인 화면 버튼 세 개가 넘치지 않는다', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await shoot(tester, filter: freeFilter);
    expect(tester.takeException(), isNull);
  });
  group('PRO 얼굴 효과 (사진에 그려져 뺄 수 없다)', () {
    Future<TestApp> shootWith(
      WidgetTester tester,
      FaceEffectDef fx, {
      bool face = true,
      bool pro = false,
    }) async {
      final app = TestApp();
      await app.pump(tester, location: Routes.camera);
      await settle(tester);
      if (pro) {
        app.container.read(entitlementsProvider.notifier).entitlements = const Entitlements(
          isPro: true,
        );
      }
      await app.container.read(cameraControllerProvider.notifier).setFaceEffect(fx);
      if (face) {
        app.camera.emit(
          const FacesDetected([
            FaceBox(trackId: 1, left: 0.2, top: 0.2, right: 0.8, bottom: 0.8, wearsGlasses: false),
          ]),
        );
      }
      await settle(tester);
      await tester.tap(find.bySemanticsLabel(en.cameraShutter));
      await settle(tester);
      return app;
    }

    final proFx = builtInFaceEffects.firstWhere((e) => e.tier == ToolTier.pro && !e.isGlasses);
    final freeFx = builtInFaceEffects.firstWhere((e) => e.tier == ToolTier.free && !e.isGlasses);

    testWidgets('무료 사용자가 PRO 얼굴 효과로 찍으면 빼고 저장할 수 없고 PRO 로만 — 저장 안 함', (tester) async {
      final app = await shootWith(tester, proFx);
      await tapSave(tester);
      expect(find.text(en.captureProFaceTitle), findsOneWidget);
      expect(find.text(en.captureProFaceBody), findsOneWidget);
      expect(find.text(en.captureWithoutProButton), findsNothing, reason: '효과는 뺄 수 없다');
      expect(app.media.saved, isEmpty);
    });

    testWidgets('무료 얼굴 효과·PRO 사용자·얼굴이 안 보였을 때는 바로 저장된다', (tester) async {
      for (final (fx, face, pro) in [
        (freeFx, true, false),
        (proFx, true, true),
        (proFx, false, false),
      ]) {
        final app = await shootWith(tester, fx, face: face, pro: pro);
        await tapSave(tester);
        expect(
          find.text(en.captureProFaceTitle),
          findsNothing,
          reason: '${fx.id} face=$face pro=$pro',
        );
        expect(app.media.saved, hasLength(1));
        await tester.pumpWidget(const SizedBox());
      }
    });
  });
}
