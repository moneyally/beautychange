// 카메라를 켜고 끄는 때 (알려진 버그 6): 시스템 권한 창이 떠 있는 동안 앱이 잠깐 '뒤로' 갔다 와도
// 한 번만 묻고 한 번만 연다 · 편집 화면을 띄운 채 앱을 껐다 켜도 뒤에 숨은 카메라를 켜지 않는다 ·
// 여는 도중 앱이 뒤로 가면 다 열리자마자 놓는다 · 설정에서 권한을 켜고 돌아오면 바로 켠다.
import 'dart:async';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/testing.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/features/camera/camera_controller.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/test_app.dart';

TestApp _app({PermissionState camera = PermissionState.granted}) => TestApp(
  permissions: FakePermissionGateway(
    states: {
      PermissionKind.camera: camera,
      PermissionKind.photosAdd: PermissionState.notRequired,
      PermissionKind.photosFull: PermissionState.granted,
    },
  ),
  gallery: FakePhotoGallery(count: 3),
);

/// 앱이 잠깐 뒤로 갔다 돌아온다 (시스템 창·알림 끌어내리기·다른 앱).
Future<void> _bounce(WidgetTester tester) async {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  await tester.pump();
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await tester.pump();
}

CameraStatus _status(TestApp app) => app.container.read(cameraControllerProvider).status;

void main() {
  testWidgets('권한 창이 떠 있는 사이 앱이 뒤로 갔다 와도 한 번만 묻고 한 번만 연다', (tester) async {
    final app = _app(camera: PermissionState.denied);
    final gate = app.permissions.requestGate = Completer<void>();
    await app.pump(tester, location: Routes.camera);
    await tester.pumpAndSettle();

    expect(find.text(en.permCameraTitle), findsOneWidget);
    await tester.tap(find.text(en.permCameraAllow));
    await tester.pumpAndSettle();
    // 시스템 창이 떠 있다 = 앱이 inactive 로 갔다가, 허용을 누르면 돌아온다.
    await _bounce(tester);
    await tester.pumpAndSettle();
    expect(find.text(en.permCameraTitle), findsNothing, reason: '안내를 또 띄우지 않는다');

    gate.complete();
    await tester.pumpAndSettle();
    expect(app.permissions.requested, [PermissionKind.camera]);
    expect(app.camera.opens, 1);
    expect(_status(app), CameraStatus.ready);
  });

  testWidgets('편집 화면을 띄운 채 앱을 껐다 켜도 뒤의 카메라는 켜지지 않고, 돌아오면 켠다', (tester) async {
    final app = _app();
    await app.pump(tester, location: Routes.camera);
    await tester.pumpAndSettle();
    expect(app.camera.opens, 1);

    await tester.tap(find.byTooltip(en.cameraRecentPhoto));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel(RegExp('^Photo from ')).first);
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, Routes.editor);
    expect(app.camera.closed, isTrue);

    await _bounce(tester);
    await tester.pumpAndSettle();
    expect(app.camera.opens, 1, reason: '편집 화면 뒤에서 카메라를 다시 켜지 않는다');
    expect(app.camera.closed, isTrue);

    app.router.pop();
    await tester.pumpAndSettle();
    expect(app.camera.opens, 2);
    expect(_status(app), CameraStatus.ready);
  });

  testWidgets('여는 도중 앱이 뒤로 가면 다 열리자마자 놓고, 돌아오면 다시 연다', (tester) async {
    final app = _app();
    final gate = app.camera.openGate = Completer<void>();
    await app.pump(tester, location: Routes.camera);
    await tester.pump();
    expect(_status(app), CameraStatus.opening);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    gate.complete();
    await tester.pumpAndSettle();
    expect(app.camera.closed, isTrue, reason: '뒤로 간 앱이 카메라를 쥐고 있지 않는다');
    expect(_status(app), CameraStatus.idle);

    app.camera.openGate = null;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(app.camera.opens, 2);
    expect(app.camera.closed, isFalse);
    expect(_status(app), CameraStatus.ready);
  });

  testWidgets('여는 도중 앱이 잠깐 뒤로 갔다 오면 다 연 뒤 한 번 더 열어 켜진 채로 둔다', (tester) async {
    final app = _app();
    final gate = app.camera.openGate = Completer<void>();
    await app.pump(tester, location: Routes.camera);
    await tester.pump();

    await _bounce(tester);
    app.camera.openGate = null;
    gate.complete();
    await tester.pumpAndSettle();
    expect(_status(app), CameraStatus.ready);
    expect(app.camera.closed, isFalse);
  });

  testWidgets('권한이 없던 화면은 설정에서 켜고 돌아오면 묻지 않고 바로 켠다', (tester) async {
    final app = _app(camera: PermissionState.permanentlyDenied);
    await app.pump(tester, location: Routes.camera);
    await tester.pumpAndSettle();
    // 영구 거부 = 설정 안내. 나중에.
    await tester.tap(find.text(en.commonLater));
    await tester.pumpAndSettle();
    expect(_status(app), CameraStatus.needsPermission);
    expect(app.camera.opens, 0);

    final asked = app.permissions.requested.length; // 영구 거부 확인용 (창 없음) 한 번
    app.permissions.states[PermissionKind.camera] = PermissionState.granted;
    await _bounce(tester);
    await tester.pumpAndSettle();
    expect(app.camera.opens, 1);
    expect(_status(app), CameraStatus.ready);
    expect(app.permissions.requested, hasLength(asked), reason: '돌아와서는 묻지 않고 상태만 본다');
  });

  testWidgets('권한이 여전히 없으면 돌아와도 안내를 다시 띄우지 않는다', (tester) async {
    final app = _app(camera: PermissionState.permanentlyDenied);
    await app.pump(tester, location: Routes.camera);
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.commonLater));
    await tester.pumpAndSettle();

    await _bounce(tester);
    await tester.pumpAndSettle();
    expect(find.text(en.commonLater), findsNothing);
    expect(_status(app), CameraStatus.needsPermission);
    expect(app.camera.opens, 0);
  });
}
