// 권한 묻기 흐름 (설계서 16.1, 알려진 버그 5 후속 — AOSP PermissionController 동작 근거는 PermissionVerdict.kt).
// 약속: request 의 '영구 거부'는 시스템이 창 없이 거절했을 때만. 방금 창에서 거부했으면 '거부'.
import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/testing.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/features/camera/camera_controller.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/test_app.dart';

/// 새 폰으로 복원된 '다시 묻지 않음': 상태는 '물어볼 수 있음'으로 보이는데 요청하면 창 없이 바로 거절.
class _RestoredBlockGateway extends FakePermissionGateway {
  new() : super(states: {PermissionKind.camera: PermissionState.denied});

  @override
  Future<PermissionState> request(PermissionKind kind) async {
    requested.add(kind);
    return states[kind] = PermissionState.permanentlyDenied;
  }
}

Future<TestApp> _open(WidgetTester tester, FakePermissionGateway permissions) async {
  final app = TestApp(permissions: permissions);
  await app.pump(tester, location: Routes.camera);
  await tester.pumpAndSettle();
  return app;
}

CameraStatus _status(TestApp app) => app.container.read(cameraControllerProvider).status;

void main() {
  testWidgets('창에서 방금 거부하면 설정 안내를 또 띄우지 않는다', (tester) async {
    final app = await _open(
      tester,
      FakePermissionGateway(
        states: {PermissionKind.camera: PermissionState.denied},
        grantOnRequest: false,
      ),
    );
    await tester.tap(find.text(en.permCameraAllow));
    await tester.pumpAndSettle();
    expect(find.text(en.permCameraDeniedBody), findsNothing);
    expect(_status(app), CameraStatus.needsPermission);
    expect(app.analytics.named('permission_prompt').single['result'], 'denied');
  });

  testWidgets('시스템이 창 없이 거절하면(새 폰 복원) 바로 설정 안내', (tester) async {
    final app = await _open(tester, _RestoredBlockGateway());
    await tester.tap(find.text(en.permCameraAllow));
    await tester.pumpAndSettle();
    expect(find.text(en.permCameraDeniedBody), findsOneWidget, reason: '[허용]을 눌렀는데 아무 일도 없으면 안 된다');
    await tester.tap(find.text(en.commonOpenSettings));
    await tester.pumpAndSettle();
    expect(app.permissions.settingsOpened, 1);
  });

  testWidgets('영구 거부로 보여도 설정에서 매번 묻기로 바꿨으면 창이 떠서 허용할 수 있다', (tester) async {
    final app = await _open(
      tester,
      FakePermissionGateway(states: {PermissionKind.camera: PermissionState.permanentlyDenied})
        ..promptsWhenBlocked = true,
    );
    expect(find.text(en.permCameraDeniedBody), findsNothing);
    expect(app.permissions.requested, [PermissionKind.camera]);
    expect(_status(app), CameraStatus.ready);
  });

  testWidgets('정말 막혔으면 창 없는 확인 한 번 뒤 설정 안내', (tester) async {
    final app = await _open(
      tester,
      FakePermissionGateway(states: {PermissionKind.camera: PermissionState.permanentlyDenied}),
    );
    expect(app.permissions.requested, [PermissionKind.camera]);
    expect(find.text(en.permCameraDeniedBody), findsOneWidget);
    expect(app.analytics.named('permission_prompt'), isEmpty, reason: '창이 안 떴으니 묻기 기록 없음');
  });
}
