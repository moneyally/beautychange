import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/testing.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/l10n/labels.g.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/features/camera/camera_controller.dart';
import 'package:beautychange/features/camera/live/live_eyes.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/test_app.dart';

/// 카메라 보정 판 (오너 2026-12-21 '완전 편집 카메라 모드'): 편집기와 같은 아이콘 줄 + 막대, 기기 등급만큼만.
void main() {
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<TestApp> open(WidgetTester tester, {FakeDeviceInfo? device}) async {
    final app = TestApp(device: device);
    await app.pump(tester, location: Routes.camera);
    await settle(tester);
    await tester.tap(find.byTooltip(en.cameraBeautyAdjust));
    await settle(tester);
    return app;
  }

  testWidgets('보정 버튼을 누르면 아이콘 줄 + 막대가 뜨고, 높은 기기엔 얼굴형까지', (tester) async {
    await open(tester);
    expect(find.byKey(const ValueKey('camera.beautyPanel')), findsOneWidget);
    expect(find.byKey(const ValueKey('deck.slider')), findsOneWidget);
    expect(find.byKey(const ValueKey('deck.item.skin.smooth')), findsOneWidget);
    await tester.dragUntilVisible(
      find.byKey(const ValueKey('deck.item.face.shape.slim')),
      find.byKey(const ValueKey('deck.item.skin.smooth')),
      const Offset(-200, 0),
    );
    expect(find.byKey(const ValueKey('deck.item.face.shape.slim')), findsOneWidget);
  });

  testWidgets('저사양 기기에선 얼굴형이 빠지고 피부만', (tester) async {
    await open(
      tester,
      device: FakeDeviceInfo(
        const DeviceInfo(platform: 'android', lowRamDevice: true, totalMemoryMb: 2048),
      ),
    );
    expect(find.byKey(const ValueKey('deck.item.skin.smooth')), findsOneWidget);
    expect(find.byKey(const ValueKey('deck.item.face.shape.slim')), findsNothing);
  });

  testWidgets('막대를 바꾸면 그 값이 저장되고 카메라 엔진에 간다, 0 은 빠진다', (tester) async {
    final app = await open(tester);
    await tester.tap(find.byKey(const ValueKey('deck.plus')));
    await settle(tester);
    final settings = app.container.read(appSettingsProvider);
    expect(settings.cameraBeauty['skin.smooth'], 31, reason: '매끈 기본 30 에서 1 올림');
    final plan = app.camera.beautyPlan!;
    expect(plan.steps.firstWhere((s) => s.tool.id == 'skin.smooth').params['amount'], 31);
    expect(
      plan.steps.map((s) => s.tool.id),
      isNot(contains('face.shape.slim')),
      reason: '얼굴형은 0 이라 안 넣음',
    );
  });

  testWidgets('카메라를 켜자마자 저장해 둔 얼굴형까지 건다 (기기 등급을 기다린 뒤)', (tester) async {
    final app = TestApp(
      settings: const AppSettings(
        onboardingDone: true,
        birthYear: 1998,
        cameraBeauty: {'face.shape.slim': 40},
      ),
    );
    await app.pump(tester, location: Routes.camera);
    await settle(tester);
    final first = app.camera.beautyPlan!;
    expect(first.steps.map((s) => s.tool.id), contains('face.shape.slim'));
  });

  testWidgets('보정 끔이면 빈 계획, 처음 값으로는 저장한 값을 지운다', (tester) async {
    final app = await open(tester);
    await tester.tap(find.byKey(const ValueKey('deck.plus')));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('camera.beautyReset')));
    await settle(tester);
    expect(app.container.read(appSettingsProvider).cameraBeauty, isEmpty);
    await tester.tap(find.byKey(const ValueKey('camera.beautyOnOff')));
    await settle(tester);
    expect(app.container.read(appSettingsProvider).beautyOn, isFalse);
    expect(app.camera.beautyPlan!.steps, isEmpty);
    expect(find.text(toolLabel(en, 'skin.smooth')), findsWidgets);
  });

  testWidgets('얼굴 효과는 매끈·눈 크기를 조금 같이 켠다 — 막대에 보이고, 사람이 정한 값(0 도)과 보정 끔이 이긴다 (ADR 0064)', (
    tester,
  ) async {
    final app = await open(tester);
    final camera = app.container.read(cameraControllerProvider.notifier);
    Map<String, Object?>? of(String id) =>
        app.camera.beautyPlan!.steps.where((s) => s.tool.id == id).firstOrNull?.params;
    expect(of('skin.smooth')!['amount'], 30);
    expect(of(eyeTool), isNull);

    final glitter = builtInFaceEffects.firstWhere((e) => e.id == 'silver_dew');
    await camera.setFaceEffect(glitter);
    await settle(tester);
    expect(of('skin.smooth'), {'amount': 45, 'texture': 45});
    expect(of(eyeTool)!['amount'], 35);
    final eyes = camera.cameraBeautyTools(QualityTier.q3).firstWhere((t) => t.id == eyeTool);
    expect(camera.cameraBeautyValue(eyes), 35, reason: '막대가 정직하게 보여 준다');
    expect(app.container.read(appSettingsProvider).cameraBeauty, isEmpty, reason: '저장하지는 않는다');

    await camera.setCameraBeauty(eyeTool, 0);
    expect(of(eyeTool), isNull, reason: '내리면 안 키운다');
    await camera.resetCameraBeauty();
    expect(of(eyeTool)!['amount'], 35);
    await camera.setBeautyOn(on: false);
    expect(app.camera.beautyPlan!.steps, isEmpty);
    await camera.setBeautyOn(on: true);
    await camera.setFaceEffect(null);
    expect(of(eyeTool), isNull);
    expect(of('skin.smooth')!['amount'], 30);
  });
}
