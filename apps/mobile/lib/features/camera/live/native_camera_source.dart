import 'dart:async';
import 'dart:io';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/features/camera/live/camera_frame.dart';
import 'package:beautychange/features/camera/live/camera_source.dart';
import 'package:beautychange/features/camera/live/live_report.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// 폰 코드가 쥔 카메라 (ADR 0072). 미리보기는 폰이 바로 세워 그린 텍스처이고, 장면은 부탁할 때만 줄여서 온다 —
/// 1080p 장면을 통째로 Dart 로 옮기지 않는다 (예전 camera 플러그인 길은 한 장에 화면 스레드에서 약 32MB 복사).
///
/// 장면은 이미 바로 섰고 화면처럼 거울이다 → [CameraFrame.rotation] 0, [CameraFrame.mirror] false (아이폰 플러그인과 같은 모양).
class NativeCameraSource implements CameraSource {
  new({NativeCamera? camera, Future<Directory> Function()? tempDir})
    : _camera = camera ?? PigeonNativeCamera(),
      _tempDir = tempDir ?? (() async => Directory.systemTemp);

  final NativeCamera _camera;
  final Future<Directory> Function() _tempDir;

  /// 얼굴 찾기·반짝이·동그라미가 쓰는 크기. 얼굴 점 모델이 256 칸이라 얼굴이 화면의 반이면 이것으로 넉넉하다.
  static const analysisEdge = 640;

  /// 지금 화면에 둔 텍스처 (닫을 때 먼저 비워 꺼진 텍스처를 그리지 않게).
  final _texture = ValueNotifier<int?>(null);
  int _edge = analysisEdge;
  bool _sound = false;
  void Function(CameraFrame frame)? _onFrame;

  @override
  Future<CameraSourceInfo> open(
    CameraLens lens, {
    bool sound = false,
    double aspect = 3 / 4,
    bool photo = false,
  }) async {
    _texture.value = null;
    _sound = sound;
    final info = await _camera.open(lens, aspectRatio: aspect, sound: sound, photo: photo);
    liveReport.source = '폰';
    return _shown(info);
  }

  CameraSourceInfo _shown(NativeCameraInfo info) {
    _texture.value = info.textureId;
    return CameraSourceInfo(
      lens: info.lens,
      width: info.width,
      height: info.height,
      maxZoom: info.maxZoom,
      hasFlash: info.hasFlash,
    );
  }

  @override
  Future<CameraSourceInfo?> setAspect(double aspect) async {
    final info = await _camera.setAspectRatio(aspect);
    return info == null ? null : _shown(info);
  }

  @override
  Widget preview() => ValueListenableBuilder(
    valueListenable: _texture,
    builder: (_, id, _) => id == null
        ? const SizedBox.shrink()
        // 화면을 채우려고 늘려 그리니 가장자리가 계단지지 않게.
        : Texture(key: ValueKey(id), textureId: id, filterQuality: FilterQuality.medium),
  );

  @override
  void setFrameEdge(int edge) {
    final next = edge > 0 ? edge : analysisEdge;
    if (next == _edge) return;
    _edge = next;
    if (_onFrame != null) unawaited(_camera.frames(_edge, _take).catchError((Object _) {}));
  }

  @override
  Future<void> startFrames(void Function(CameraFrame frame) onFrame) async {
    _onFrame = onFrame;
    await _camera.frames(_edge, _take);
  }

  void _take(NativeFrame f) {
    final onFrame = _onFrame;
    if (onFrame == null) return;
    liveReport.frameSize = '${f.width}×${f.height}';
    onFrame(
      CameraFrame(
        width: f.width,
        height: f.height,
        format: FrameFormat.nv21,
        planes: [FramePlane(f.nv21, bytesPerRow: f.width)],
      ),
    );
  }

  @override
  Future<void> stopFrames() async {
    _onFrame = null;
    await _camera.frames(0, null);
  }

  @override
  Future<GrabbedShot?> grab(String path, {required double aspect, required bool flip}) async {
    final shot = await _camera.grab(path, aspectRatio: aspect, flip: flip);
    return (path: shot.path, width: shot.width, height: shot.height);
  }

  @override
  Future<void> setZoom(double ratio) => _camera.setZoom(ratio);

  @override
  Future<void> setFocusPoint(double x, double y) async {
    try {
      await _camera.setFocusPoint(x, y);
    } on EngineException {
      // 초점을 못 맞추는 렌즈 — 그대로 둔다.
    }
  }

  @override
  Future<String> takePicture() async =>
      await _camera.takePicture('${(await _tempDir()).path}/bc_photo_${_stamp()}.jpg');

  @override
  Future<void> startVideo({void Function(CameraFrame frame)? onFrame}) async {
    await _camera.startVideo('${(await _tempDir()).path}/bc_video_${_stamp()}.mp4', sound: _sound);
    // 찍는 동안 장면은 효과가 따라가야 할 때만 (나머지는 쉬어 덜 뜨겁게).
    if (onFrame == null) {
      await stopFrames();
    } else {
      await startFrames(onFrame);
    }
  }

  @override
  Future<VideoClip> stopVideo() async {
    final clip = await _camera.stopVideo();
    return (path: clip.path, mirrored: clip.mirrored);
  }

  @override
  Stream<EngineErrorCode> get faults => _camera.faults;

  @override
  Future<void> close() async {
    _onFrame = null;
    _texture.value = null;
    await _camera.close();
  }

  static int _stamp() => DateTime.now().microsecondsSinceEpoch;
}

/// 폰 카메라를 먼저 쓰고, 이 기기·빌드에서 못 열면(`unsupported`) 이번 실행 동안은 camera 플러그인으로 (ADR 0072).
class PreferredCameraSource implements CameraSource {
  new(this.primary, this.backup);

  final CameraSource primary;
  final CameraSource backup;
  bool _fellBack = false;

  /// 예비로 물러섰나 (점검용).
  bool get fellBack => _fellBack;

  CameraSource get _now => _fellBack ? backup : primary;

  @override
  Future<CameraSourceInfo> open(
    CameraLens lens, {
    bool sound = false,
    double aspect = 3 / 4,
    bool photo = false,
  }) async {
    if (!_fellBack) {
      try {
        return await primary.open(lens, sound: sound, aspect: aspect, photo: photo);
      } on EngineException catch (e) {
        if (e.code != EngineErrorCode.unsupported) rethrow;
      } on MissingPluginException {
        // 폰 카메라가 없는 빌드.
      }
      _fellBack = true;
      liveReport.source = '플러그인';
      await primary.close().catchError((Object _) {});
    }
    return await backup.open(lens, sound: sound, aspect: aspect, photo: photo);
  }

  @override
  Future<CameraSourceInfo?> setAspect(double aspect) => _now.setAspect(aspect);

  @override
  void setFrameEdge(int edge) => _now.setFrameEdge(edge);

  @override
  Widget preview() => _now.preview();

  @override
  Future<void> startFrames(void Function(CameraFrame frame) onFrame) => _now.startFrames(onFrame);

  @override
  Future<void> stopFrames() => _now.stopFrames();

  @override
  Future<GrabbedShot?> grab(String path, {required double aspect, required bool flip}) =>
      _now.grab(path, aspect: aspect, flip: flip);

  @override
  Future<void> setZoom(double ratio) => _now.setZoom(ratio);

  @override
  Future<void> setFocusPoint(double x, double y) => _now.setFocusPoint(x, y);

  @override
  Future<String> takePicture() => _now.takePicture();

  @override
  Future<void> startVideo({void Function(CameraFrame frame)? onFrame}) =>
      _now.startVideo(onFrame: onFrame);

  @override
  Future<VideoClip> stopVideo() => _now.stopVideo();

  @override
  Stream<EngineErrorCode> get faults => _fellBack ? backup.faults : primary.faults;

  @override
  Future<void> close() => _now.close();
}
