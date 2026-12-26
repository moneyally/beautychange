import 'dart:async';
import 'dart:io';

import 'package:beauty_engine/beauty_engine.dart' show EngineErrorCode;
import 'package:beautychange/features/camera/live/camera_frame.dart';
import 'package:beautychange/features/camera/live/live_report.dart';
import 'package:camera/camera.dart' as cam;
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// 실시간 카메라가 쓰는 기기 카메라 (ADR 0023). 진짜는 공식 camera 플러그인, 시험은 가짜.
abstract interface class CameraSource {
  /// 렌즈를 연다. 이미 열려 있으면 닫고 다시. [sound] 면 동영상에 소리도 담는다 (마이크를 이미 허락받았을 때만 — 여기서 묻지 않는다).
  /// [aspect] = 화면 비율(가로÷세로) — 그에 맞는 장면 모양으로 연다(폰 카메라). [photo] = 기기 사진 찍기도 쓴다(고화질 촬영).
  Future<CameraSourceInfo> open(
    CameraLens lens, {
    bool sound = false,
    double aspect = 3 / 4,
    bool photo = false,
  });

  /// 화면 비율이 바뀌었다. 장면 모양이 바뀌어 다시 열었으면 새 정보, 그대로면 null.
  Future<CameraSourceInfo?> setAspect(double aspect);

  /// 받을 장면의 긴 변 (0 = 이 카메라가 고른 대로). 플러그인은 늘 미리보기 크기라 무시한다.
  void setFrameEdge(int edge);

  /// 조용한 촬영을 카메라가 원래 크기로 해 준다: 지금 장면을 바로 세워 [aspect] 로 가운데 자르고 [flip] 이면 좌우를
  /// 뒤집어 [path] 에 그림 파일로. 못 하는 카메라면 null — 그러면 받은 장면으로 찍는다.
  Future<GrabbedShot?> grab(String path, {required double aspect, required bool flip});

  /// 쓰는 중 카메라가 끊겼다 (다른 앱이 가져감·그래픽 칩 오류).
  Stream<EngineErrorCode> get faults;

  /// 미리보기 위젯 (Android 는 회전·거울 보정이 들어간 플러그인 미리보기).
  Widget preview();

  /// 프레임을 계속 받는다. [onFrame] 이 끝나기 전 프레임은 버려도 된다.
  ///
  /// 켜고 꺼도 미리보기는 끊기지 않는다 (플러그인·CameraX 1.6.2 코드로 확인, 2026-12-26). 안드로이드는 카메라를 다시 묶지 않고
  /// 되풀이 주문에 프레임 칸을 넣고 뺄 뿐이고(ImageAnalysis.setAnalyzer → UseCaseManager.activate → startRepeating),
  /// 아이폰은 넘길지 말지 표시만 바꾼다(DefaultCamera.isStreamingImages). 다만 [stopFrames] 가 끝난 다음에 다시 켜야 한다 —
  /// 겹치면 플러그인이 새 흐름을 놓쳐 못 끈다. 켜자마자 꺼도 안 된다 (한 장은 받은 뒤에).
  Future<void> startFrames(void Function(CameraFrame frame) onFrame);
  Future<void> stopFrames();

  Future<void> setZoom(double ratio);
  Future<void> setFocusPoint(double x, double y);

  /// 기기 사진 찍기 (셔터음이 날 수 있다 — 고화질 촬영을 켰을 때만).
  Future<String> takePicture();

  /// 동영상을 찍기 시작한다. 받던 프레임은 멈추고, onFrame 을 주면 찍는 동안에도 준다 (얼굴 효과·반짝이가 켜졌을 때만 —
  /// 셋을 한꺼번에 돌리면 뜨거워진다).
  Future<void> startVideo({void Function(CameraFrame frame)? onFrame});

  /// 그만 찍고 파일 자리를 돌려준다. 프레임은 다시 startFrames 로 받는다.
  Future<VideoClip> stopVideo();

  Future<void> close();
}

/// 찍은 파일. mirrored = 전면 카메라가 화면처럼 거울로 담겼나.
typedef VideoClip = ({String path, bool mirrored});

/// 카메라가 원래 크기로 찍어 준 그림 파일.
typedef GrabbedShot = ({String path, int width, int height});

@immutable
class CameraSourceInfo {
  const new({
    required this.lens,
    required this.width,
    required this.height,
    this.maxZoom = 1,
    this.hasFlash = false,
  });

  final CameraLens lens;

  /// 바로 세운 미리보기 크기.
  final int width;
  final int height;
  final double maxZoom;
  final bool hasFlash;
}

/// 공식 camera 플러그인 (0.12.x). 소리는 마이크를 허락받았을 때만 켠다 — 켜고 열면 플러그인이 바로 권한을 묻기 때문.
class PluginCameraSource implements CameraSource {
  /// 열린 카메라. 닫을 때 먼저 비워 화면에서 미리보기를 뺀다 — 플러그인 미리보기는 카메라가 값을 바꾸면
  /// 스스로 다시 그리는데, 그 사이 카메라가 꺼지면 '꺼진 카메라를 그렸다'는 오류가 난다 (2026-12-25 안드로이드 기기 시험).
  final _open = ValueNotifier<cam.CameraController?>(null);
  cam.CameraController? get _c => _open.value;
  cam.CameraDescription? _desc;
  bool _busy = false;

  @override
  Future<CameraSourceInfo> open(
    CameraLens lens, {
    bool sound = false,
    double aspect = 3 / 4,
    bool photo = false,
  }) async {
    await close();
    final all = await _plugin(cam.availableCameras);
    if (all.isEmpty) throw PlatformException(code: 'cameraNotFound');
    final want = lens == CameraLens.front
        ? cam.CameraLensDirection.front
        : cam.CameraLensDirection.back;
    final desc = all.firstWhere((d) => d.lensDirection == want, orElse: () => all.first);
    final c = cam.CameraController(
      desc,
      cam.ResolutionPreset.veryHigh,
      enableAudio: sound,
      // 안드로이드는 어두우면 한 장을 오래 받아서(1초에 15장까지 떨어진다) 조금만 움직여도 뭉갠다 (오너 갤럭시, 2026-12-26).
      // 1초 30장으로 묶으면 한 장이 1/30초를 못 넘는다. FHD 녹화가 되는 카메라면 (30, 30) 을 늘 받는다
      // (CameraCharacteristics CONTROL_AE_AVAILABLE_TARGET_FPS_RANGES). 아이폰은 원래 30장이라 그대로.
      fps: Platform.isAndroid ? 30 : null,
      // Android 는 NV21 한 덩어리, iOS 는 BGRA (ML Kit 공식 예제와 같은 고르기).
      imageFormatGroup: Platform.isIOS ? cam.ImageFormatGroup.bgra8888 : cam.ImageFormatGroup.nv21,
    );
    final double maxZoom;
    try {
      await _plugin(c.initialize);
      await _plugin(() => c.lockCaptureOrientation(DeviceOrientation.portraitUp));
      maxZoom = await _plugin(c.getMaxZoomLevel);
    } on Object {
      // 열다 만 카메라를 쥐고 있지 않는다.
      await c.dispose();
      rethrow;
    }
    // 플래시는 늘 끔: 화면에 플래시 단추가 없고, iOS 플러그인 기본값이 '자동'이라 고화질 촬영 + 어두운 곳에서
    // 묻지도 않고 터질 수 있다(camera_avfoundation DefaultCamera flashMode 기본 auto). 플래시 없는 렌즈는 거절해도 된다.
    try {
      await c.setFlashMode(cam.FlashMode.off);
    } on Object {
      // 플래시 없는 렌즈(전면 등).
    }
    _open.value = c;
    _desc = desc;
    liveReport.source = '플러그인';
    final size = c.value.previewSize;
    // previewSize 는 센서(가로) 기준이라 세로 화면에선 바꿔 준다.
    final w = size == null ? 1080 : size.shortestSide.round();
    final h = size == null ? 1440 : size.longestSide.round();
    return CameraSourceInfo(
      lens: desc.lensDirection == cam.CameraLensDirection.front
          ? CameraLens.front
          : CameraLens.rear,
      width: w,
      height: h,
      maxZoom: maxZoom,
      hasFlash: desc.lensDirection == cam.CameraLensDirection.back,
    );
  }

  /// 플러그인은 늘 16:9 로 열어 비율이 바뀌어도 다시 열 것이 없다.
  @override
  Future<CameraSourceInfo?> setAspect(double aspect) async => null;

  @override
  void setFrameEdge(int edge) {}

  /// 플러그인은 원래 크기 장면을 따로 줄 수 없다 → 받은 장면으로 찍는다.
  @override
  Future<GrabbedShot?> grab(String path, {required double aspect, required bool flip}) async =>
      null;

  @override
  Stream<EngineErrorCode> get faults => const Stream.empty();

  @override
  Widget preview() {
    if (_c == null) return const SizedBox.shrink();
    return ValueListenableBuilder(
      valueListenable: _open,
      builder: (_, c, _) => c == null || !c.value.isInitialized
          ? const SizedBox.shrink()
          : cam.CameraPreview(c, key: ObjectKey(c)),
    );
  }

  @override
  Future<void> startFrames(void Function(CameraFrame frame) onFrame) async {
    final c = _c;
    final desc = _desc;
    if (c == null || desc == null || c.value.isStreamingImages) return;
    await _plugin(
      () => c.startImageStream((img) {
        if (_busy) return;
        _busy = true;
        liveReport.frameSize = '${img.width}×${img.height}';
        try {
          onFrame(_frameOf(img, desc));
        } finally {
          _busy = false;
        }
      }),
    );
  }

  static CameraFrame _frameOf(cam.CameraImage img, cam.CameraDescription desc) {
    final front = desc.lensDirection == cam.CameraLensDirection.front;
    final format = switch (img.format.group) {
      cam.ImageFormatGroup.bgra8888 => FrameFormat.bgra8888,
      cam.ImageFormatGroup.yuv420 => FrameFormat.yuv420,
      _ => FrameFormat.nv21,
    };
    final ios = Platform.isIOS;
    return CameraFrame(
      width: img.width,
      height: img.height,
      format: format,
      planes: [
        for (final p in img.planes)
          FramePlane(p.bytes, bytesPerRow: p.bytesPerRow, bytesPerPixel: p.bytesPerPixel ?? 1),
      ],
      // iOS 프레임은 이미 기기 방향대로 돌아 있고 전면은 거울이다 (플러그인 소스). Android 는 센서 그대로.
      rotation: ios ? 0 : desc.sensorOrientation,
      mirror: !ios && front,
    );
  }

  @override
  Future<void> stopFrames() async {
    final c = _c;
    if (c != null && c.value.isStreamingImages) await _plugin(c.stopImageStream);
  }

  @override
  Future<void> setZoom(double ratio) async => await _c?.setZoomLevel(ratio);

  @override
  Future<void> setFocusPoint(double x, double y) async {
    final c = _c;
    if (c == null) return;
    try {
      await c.setFocusPoint(Offset(x, y));
      await c.setExposurePoint(Offset(x, y));
    } on cam.CameraException {
      // 초점 맞추기를 못 하는 렌즈 (고정 초점 전면 등) — 그대로 둔다.
    }
  }

  @override
  Future<String> takePicture() async {
    final c = _c;
    if (c == null) throw StateError('camera closed');
    return (await _plugin(c.takePicture)).path;
  }

  @override
  Future<void> startVideo({void Function(CameraFrame frame)? onFrame}) async {
    final c = _c;
    final desc = _desc;
    if (c == null || desc == null) throw PlatformException(code: 'cameraClosed');
    // 안드로이드는 프레임 받기와 녹화를 같이 묶어야 해서(플러그인 startVideoCapturing) 먼저 멈춘다.
    await stopFrames();
    await _plugin(
      () => c.startVideoRecording(
        // 찍는 동안 렌즈를 바꾸지 않는다.
        enablePersistentRecording: false,
        onAvailable: onFrame == null
            ? null
            : (img) {
                if (_busy) return;
                _busy = true;
                try {
                  onFrame(_frameOf(img, desc));
                } finally {
                  _busy = false;
                }
              },
      ),
    );
  }

  @override
  Future<VideoClip> stopVideo() async {
    final c = _c;
    final desc = _desc;
    if (c == null || desc == null) throw PlatformException(code: 'cameraClosed');
    final file = await _plugin(c.stopVideoRecording);
    return (
      path: file.path,
      // iOS 플러그인은 전면을 거울로 담고(DefaultCamera isVideoMirrored), 안드로이드(CameraX)는 거울 없이 담는다.
      mirrored: Platform.isIOS && desc.lensDirection == cam.CameraLensDirection.front,
    );
  }

  /// 플러그인 CameraException 을 엔진이 아는 PlatformException 으로 (코드·설명 그대로).
  static Future<T> _plugin<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on cam.CameraException catch (e) {
      throw PlatformException(code: e.code, message: e.description);
    }
  }

  @override
  Future<void> close() async {
    final c = _c;
    _open.value = null;
    _desc = null;
    if (c == null) return;
    if (c.value.isStreamingImages) await c.stopImageStream().catchError((Object _) {});
    await c.dispose();
  }
}
