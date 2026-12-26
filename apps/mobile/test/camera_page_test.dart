import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/testing.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/features/camera/camera_controller.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/test_app.dart';

/// 필터 이름 토스트 타이머까지 흘려보낸다.
Future<void> settle(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.pump(const Duration(seconds: 1));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('카메라를 열면 고화질(기기 사진)로 엔진을 연다 — 소리 끔은 기본 꺼짐 (ADR 0073)', (tester) async {
    final app = TestApp();
    await app.pump(tester, location: Routes.camera);
    await settle(tester);
    expect(app.camera.config, isNotNull);
    expect(app.camera.config!.silent, isFalse, reason: '기본은 가장 큰 화소의 기기 사진');
    expect(app.camera.config!.lens, CameraLens.front);
    expect(find.byType(Texture), findsOneWidget);
  });

  testWidgets('옆 도구의 소리 끔을 누르면 무음으로 바뀌고 사진이 작아진다고 알린다', (tester) async {
    final app = TestApp();
    await app.pump(tester, location: Routes.camera);
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('camera.more')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('camera.quiet')));
    await tester.pump();
    expect(app.container.read(appSettingsProvider).quietCapture, isTrue);
    expect(find.text(en.cameraQuietOnToast), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('camera.quiet')));
    await tester.pump();
    expect(app.container.read(appSettingsProvider).quietCapture, isFalse);
    await settle(tester);
  });

  testWidgets('왼쪽으로 밀면 다음 필터로 넘어가고 엔진에 그 필터를 건다', (tester) async {
    final app = TestApp();
    await app.pump(tester, location: Routes.camera);
    await settle(tester);
    final order = app.container.read(cameraControllerProvider).order;

    await tester.drag(find.byType(Texture), const Offset(-260, 0));
    await settle(tester);

    expect(app.container.read(cameraControllerProvider).index, 1);
    expect(app.camera.left?.lutAsset, order[1].filter!.lutAsset(CameraLens.front));
    expect(app.camera.right, isNull, reason: '넘어간 뒤에는 한 필터만 그린다');
    final swipes = app.analytics.named('filter_swipe');
    expect(swipes.last['committed'], isTrue);
    expect(swipes.last['to'], order[1].id);
  });

  testWidgets('조금만 밀고 놓으면 제자리로 돌아온다', (tester) async {
    final app = TestApp();
    await app.pump(tester, location: Routes.camera);
    await settle(tester);

    final gesture = await tester.startGesture(tester.getCenter(find.byType(Texture)));
    for (var i = 0; i < 5; i++) {
      await gesture.moveBy(const Offset(-10, 0));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await gesture.up();
    await settle(tester);

    expect(app.container.read(cameraControllerProvider).index, 0);
    expect(app.analytics.named('filter_swipe').last['committed'], isFalse);
  });

  testWidgets('셔터를 누르면 찍고 확인 화면을 보여준다', (tester) async {
    final app = TestApp();
    await app.pump(tester, location: Routes.camera);
    await settle(tester);

    await tester.tap(find.bySemanticsLabel(en.cameraShutter));
    await settle(tester);

    expect(app.camera.captures, 1);
    expect(find.text(en.captureReviewEdit), findsOneWidget);
    final capture = app.analytics.named('camera_capture').single;
    expect(capture['capture_mode'], 'high_quality');
    expect(capture['beauty_on'], app.camera.beautyPlan!.steps.isNotEmpty);
  });

  testWidgets('보정 스위치는 켜져 있어도 막대가 다 0 이면 보정 없이 찍었다고 기록한다', (tester) async {
    final app = TestApp(
      settings: AppSettings(
        onboardingDone: true,
        birthYear: 1998,
        cameraBeauty: {
          for (final t in ToolRegistry.builtIn.all)
            if (t.cameraTier != null) t.id: 0,
        },
      ),
    );
    await app.pump(tester, location: Routes.camera);
    await settle(tester);
    expect(app.container.read(appSettingsProvider).beautyOn, isTrue);
    expect(app.camera.beautyPlan!.steps, isEmpty);
    await tester.tap(find.bySemanticsLabel(en.cameraShutter));
    await settle(tester);
    expect(app.analytics.named('camera_capture').single['beauty_on'], isFalse);
  });

  testWidgets('보정 막대를 올려 두고 찍으면 보정 켜고 찍었다고 기록한다', (tester) async {
    final app = TestApp(
      settings: const AppSettings(
        onboardingDone: true,
        birthYear: 1998,
        cameraBeauty: {'skin.smooth': 40},
      ),
    );
    await app.pump(tester, location: Routes.camera);
    await settle(tester);
    await tester.tap(find.bySemanticsLabel(en.cameraShutter));
    await settle(tester);
    expect(app.analytics.named('camera_capture').single['beauty_on'], isTrue);
  });

  testWidgets('카메라 전환 버튼은 후면으로 바꾼다', (tester) async {
    final app = TestApp();
    await app.pump(tester, location: Routes.camera);
    await settle(tester);
    await tester.tap(find.byTooltip(en.cameraFlip));
    await settle(tester);
    expect(app.camera.lens, CameraLens.rear);
    expect(app.analytics.named('camera_switch_lens').single['lens'], 'rear');
  });

  testWidgets('권한을 영구 거부했으면 설정 안내 후 권한 화면을 보여준다', (tester) async {
    final app = TestApp(
      permissions: FakePermissionGateway(
        states: {PermissionKind.camera: PermissionState.permanentlyDenied},
      ),
    );
    await app.pump(tester, location: Routes.camera);
    await settle(tester);
    expect(find.text(en.permCameraDeniedBody), findsOneWidget);
    await tester.tap(find.text(en.commonLater));
    await settle(tester);
    expect(find.text(en.cameraPermissionNeeded), findsOneWidget);
    expect(app.camera.config, isNull);
  });

  testWidgets('엔진을 쓸 수 없는 기기면 그렇게 알려준다', (tester) async {
    final app = TestApp(camera: FakeCameraEngine(failWith: EngineErrorCode.unsupported));
    await app.pump(tester, location: Routes.camera);
    await settle(tester);
    expect(find.text(en.errorEngineUnavailable), findsOneWidget);
    expect(find.text(en.commonRetry), findsNothing, reason: '다시 해도 안 되는 오류에는 재시도 버튼이 없다');
  });

  testWidgets('실제 안경이 보이면 가상 안경 효과를 끈다', (tester) async {
    final app = TestApp();
    await app.pump(tester, location: Routes.camera);
    await settle(tester);
    final glasses = builtInFaceEffects.firstWhere((e) => e.isGlasses);
    await app.container.read(cameraControllerProvider.notifier).setFaceEffect(glasses);
    expect(app.camera.faceEffect, glasses);

    app.camera.emit(
      const FacesDetected([
        FaceBox(trackId: 1, left: 0, top: 0, right: 1, bottom: 1, wearsGlasses: true),
      ]),
    );
    await settle(tester);
    expect(app.container.read(cameraControllerProvider).faceEffect, isNull);
    expect(app.camera.faceEffect, isNull);
  });
}
