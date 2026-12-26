import 'dart:async';
import 'dart:math';

import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

/// camera 플러그인 대신 (PluginCameraSource 시험용). 부른 것을 기억한다.
class FakeCameraPlatform extends CameraPlatform with MockPlatformInterfaceMixin {
  final List<FlashMode> flashModes = [];
  final List<Offset?> focusPoints = [];
  final List<Offset?> exposurePoints = [];
  bool flashFails = false;
  bool lockFails = false;

  /// 놓은 카메라 번호.
  final List<int> disposed = [];
  final _init = StreamController<CameraInitializedEvent>.broadcast();

  static const cameras = [
    CameraDescription(name: 'back', lensDirection: CameraLensDirection.back, sensorOrientation: 90),
    CameraDescription(
      name: 'front',
      lensDirection: CameraLensDirection.front,
      sensorOrientation: 270,
    ),
  ];

  @override
  Future<List<CameraDescription>> availableCameras() async => cameras;

  @override
  Future<int> createCameraWithSettings(CameraDescription d, MediaSettings? s) async =>
      d.lensDirection == CameraLensDirection.front ? 2 : 1;

  @override
  Future<int> createCamera(CameraDescription d, ResolutionPreset? p, {bool enableAudio = false}) =>
      createCameraWithSettings(d, null);

  @override
  Stream<CameraInitializedEvent> onCameraInitialized(int cameraId) =>
      _init.stream.where((e) => e.cameraId == cameraId);

  @override
  // 끝나지 않는 흐름 (빈 흐름이면 플러그인의 .first 가 터진다).
  Stream<CameraErrorEvent> onCameraError(int cameraId) => _errors.stream;
  final _errors = StreamController<CameraErrorEvent>.broadcast();

  @override
  Stream<DeviceOrientationChangedEvent> onDeviceOrientationChanged() => const Stream.empty();

  @override
  Future<void> initializeCamera(
    int cameraId, {
    ImageFormatGroup imageFormatGroup = ImageFormatGroup.unknown,
  }) async {
    scheduleMicrotask(
      () => _init.add(
        CameraInitializedEvent(cameraId, 1440, 1080, ExposureMode.auto, true, FocusMode.auto, true),
      ),
    );
  }

  @override
  Future<void> lockCaptureOrientation(int cameraId, DeviceOrientation orientation) async {
    if (lockFails) throw CameraException('lockFailed', 'busy');
  }

  @override
  Future<double> getMaxZoomLevel(int cameraId) async => 8;

  @override
  Future<double> getMinZoomLevel(int cameraId) async => 1;

  @override
  Future<void> setFlashMode(int cameraId, FlashMode mode) async {
    if (flashFails) throw CameraException('setFlashModeFailed', 'no flash');
    flashModes.add(mode);
  }

  @override
  Future<void> setFocusPoint(int cameraId, Point<double>? point) async =>
      focusPoints.add(point == null ? null : Offset(point.x, point.y));

  @override
  Future<void> setExposurePoint(int cameraId, Point<double>? point) async =>
      exposurePoints.add(point == null ? null : Offset(point.x, point.y));

  @override
  Future<void> setFocusMode(int cameraId, FocusMode mode) async {}

  @override
  Future<void> setExposureMode(int cameraId, ExposureMode mode) async {}

  @override
  Future<void> setZoomLevel(int cameraId, double zoom) async {}

  @override
  bool supportsImageStreaming() => true;

  @override
  Stream<CameraImageData> onStreamedFrameAvailable(
    int cameraId, {
    CameraImageStreamOptions? options,
  }) => _frames.stream;
  final _frames = StreamController<CameraImageData>.broadcast();

  @override
  Future<void> dispose(int cameraId) async => disposed.add(cameraId);

  @override
  Widget buildPreview(int cameraId) => const SizedBox.shrink();
}
