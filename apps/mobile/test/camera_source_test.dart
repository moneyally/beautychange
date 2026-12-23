import 'package:beautychange/features/camera/live/camera_source.dart';
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';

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
}
