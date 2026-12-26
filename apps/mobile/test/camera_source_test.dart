import 'package:beautychange/features/camera/live/camera_source.dart';
import 'package:camera/camera.dart' show CameraPreview;
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_camera_platform.dart';

/// 실제 폰 카메라 길(PluginCameraSource)이 플러그인에 무엇을 부르는지 (코드 대조 2026-12-23).
void main() {
  late FakeCameraPlatform platform;
  setUp(() => CameraPlatform.instance = platform = FakeCameraPlatform());

  test('카메라를 열면 플래시를 끈다 (iOS 기본값 자동이 묻지 않고 터지지 않게)', () async {
    final s = PluginCameraSource();
    final info = await s.open(CameraLens.rear);
    expect(info.lens, CameraLens.rear);
    expect(platform.flashModes, [FlashMode.off]);
    await s.close();
  });

  test('플래시 없는 렌즈가 거절해도 카메라는 열린다', () async {
    platform.flashFails = true;
    final s = PluginCameraSource();
    final info = await s.open(CameraLens.front);
    expect(info.lens, CameraLens.front);
    await s.close();
  });

  test('열다가 막히면 쥐고 있던 카메라를 놓고 알린다', () async {
    platform.lockFails = true;
    final s = PluginCameraSource();
    await expectLater(s.open(CameraLens.front), throwsA(isA<PlatformException>()));
    expect(platform.disposed, [2]);
  });

  testWidgets('미리보기가 떠 있는 채로 카메라를 닫아도 꺼진 카메라를 그리지 않는다', (tester) async {
    final s = PluginCameraSource();
    await tester.runAsync(() async {
      await s.open(CameraLens.front);
      await s.startFrames((_) {});
    });
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(child: s.preview()),
      ),
    );
    expect(find.byType(CameraPreview), findsOneWidget);
    // 닫는 동안 프레임 멈춤으로 값이 바뀌고(다시 그리기 예약) 곧바로 꺼진다. 바깥 화면은 아직 모른다.
    await tester.runAsync(s.close);
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byType(CameraPreview), findsNothing);
  });
}
