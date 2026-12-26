import 'dart:async';

import 'package:beauty_engine/src/engine_error.dart';
import 'package:beauty_engine/src/gen/engine_api.g.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 폰 코드가 쥔 카메라 (ADR 0072). 미리보기는 [NativeCameraInfo.textureId] 텍스처에 이미 바로 서서 그려진다.
/// 장면은 `frames` 로 부탁할 때만, 줄인 NV21 로 한 장씩 온다 — 받는 쪽이 끝나야 다음 장이 온다.
@immutable
class NativeCameraInfo {
  const new({
    required this.textureId,
    required this.width,
    required this.height,
    required this.lens,
    required this.maxZoom,
    required this.hasFlash,
  });

  final int textureId;

  /// 바로 선 미리보기 크기.
  final int width;
  final int height;
  final CameraLens lens;
  final double maxZoom;
  final bool hasFlash;
}

/// 줄인 장면 하나: 바로 섰고(회전 0) 화면처럼 거울이다. NV21, 한 줄 = [width] 바이트. 색은 BT.601 전범위.
@immutable
class NativeFrame {
  const new({required this.width, required this.height, required this.at, required this.nv21});

  final int width;
  final int height;

  /// 카메라가 찍은 때 (단조 시계).
  final Duration at;
  final Uint8List nv21;
}

typedef NativeShot = ({String path, int width, int height});
typedef NativeClip = ({String path, bool mirrored});

abstract interface class NativeCamera {
  /// 이미 열려 있으면 닫고 다시. 못 열면 [EngineException] (`unsupported`·`cameraInUse`…).
  Future<NativeCameraInfo> open(
    CameraLens lens, {
    required double aspectRatio,
    bool sound = false,
    bool photo = false,
  });

  /// 장면 모양(4:3·16:9)이 바뀌어 다시 열었으면 새 정보, 그대로면 null.
  Future<NativeCameraInfo?> setAspectRatio(double ratio);

  /// [longEdge] 로 줄인 장면을 [onFrame] 으로. 0 이면 그만. [onFrame] 이 끝나야(Future 가 끝나야) 다음 장이 온다.
  Future<void> frames(int longEdge, FutureOr<void> Function(NativeFrame frame)? onFrame);

  /// 조용한 촬영: 지금 장면을 원래 크기로, 바로 세워 [aspectRatio] 로 가운데 자르고 [flip] 이면 좌우를 뒤집어 BMP 로.
  Future<NativeShot> grab(String path, {required double aspectRatio, required bool flip});

  /// 기기 사진 (열 때 photo 였을 때만).
  Future<String> takePicture(String path);
  Future<void> startVideo(String path, {required bool sound});
  Future<NativeClip> stopVideo();
  Future<void> setZoom(double ratio);
  Future<void> setFocusPoint(double x, double y);
  Future<void> close();

  /// 쓰는 중 카메라가 끊겼다.
  Stream<EngineErrorCode> get faults;
}

class PigeonNativeCamera implements NativeCamera, NativeCameraFlutterApi {
  new({NativeCameraHostApi? api, BinaryMessenger? messenger})
    : _api = api ?? NativeCameraHostApi(binaryMessenger: messenger),
      _messenger = messenger;

  final NativeCameraHostApi _api;
  final BinaryMessenger? _messenger;
  final _faults = StreamController<EngineErrorCode>.broadcast();
  FutureOr<void> Function(NativeFrame frame)? _onFrame;
  bool _listening = false;

  void _listen() {
    if (_listening) return;
    _listening = true;
    NativeCameraFlutterApi.setUp(this, binaryMessenger: _messenger);
  }

  @override
  Future<NativeCameraInfo> open(
    CameraLens lens, {
    required double aspectRatio,
    bool sound = false,
    bool photo = false,
  }) => guardEngine(() async {
    _listen();
    return _info(
      await _api.open(
        NativeOpenMsg(
          lens: lens == CameraLens.front ? LensMsg.front : LensMsg.rear,
          aspectRatio: aspectRatio,
          sound: sound,
          photo: photo,
        ),
      ),
    );
  });

  @override
  Future<NativeCameraInfo?> setAspectRatio(double ratio) => guardEngine(() async {
    final m = await _api.setAspectRatio(ratio);
    return m == null ? null : _info(m);
  });

  @override
  Future<void> frames(int longEdge, FutureOr<void> Function(NativeFrame frame)? onFrame) =>
      guardEngine(() async {
        _onFrame = longEdge > 0 ? onFrame : null;
        await _api.frames(_onFrame == null ? 0 : longEdge);
      });

  @override
  Future<NativeShot> grab(String path, {required double aspectRatio, required bool flip}) =>
      guardEngine(() async {
        final r = await _api.grab(path, aspectRatio, flip);
        return (path: r.path, width: r.width, height: r.height);
      });

  @override
  Future<String> takePicture(String path) => guardEngine(() => _api.takePicture(path));

  @override
  Future<void> startVideo(String path, {required bool sound}) =>
      guardEngine(() => _api.startVideo(path, sound));

  @override
  Future<NativeClip> stopVideo() => guardEngine(() async {
    final r = await _api.stopVideo();
    return (path: r.path, mirrored: r.mirrored);
  });

  @override
  Future<void> setZoom(double ratio) => guardEngine(() => _api.setZoom(ratio));

  @override
  Future<void> setFocusPoint(double x, double y) => guardEngine(() => _api.setFocusPoint(x, y));

  @override
  Future<void> close() => guardEngine(() async {
    _onFrame = null;
    await _api.close();
  });

  @override
  Stream<EngineErrorCode> get faults => _faults.stream;

  // ── 폰 코드가 부른다 ──

  @override
  Future<void> onFrame(NativeFrameMsg m) async {
    final f = _onFrame;
    if (f == null) return;
    await f(
      NativeFrame(
        width: m.width,
        height: m.height,
        at: Duration(microseconds: m.timeUs),
        nv21: m.nv21,
      ),
    );
  }

  @override
  void onError(String code, String message) => _faults.add(EngineErrorCode.fromWire(code));

  static NativeCameraInfo _info(NativeInfoMsg m) => NativeCameraInfo(
    textureId: m.textureId,
    width: m.width,
    height: m.height,
    lens: m.lens == LensMsg.front ? CameraLens.front : CameraLens.rear,
    maxZoom: m.maxZoom < 1 ? 1 : m.maxZoom,
    hasFlash: m.hasFlash,
  );
}
