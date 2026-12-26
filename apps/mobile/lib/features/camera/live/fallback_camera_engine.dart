import 'dart:async';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/features/camera/live/live_camera_engine.dart';
import 'package:beautychange/features/camera/video/loop_shot.dart';
import 'package:beautychange/features/camera/video/video_shot.dart';
import 'package:edit_core/edit_core.dart';

/// 네이티브 카메라 엔진 먼저, 이 빌드에 없으면(unsupported) 실시간 카메라 엔진 (ADR 0023).
/// 저장기의 LiveFallbackRenderEngine 과 같은 생각: 엔진이 붙으면 코드 수정 없이 그쪽으로 간다.
class FallbackCameraEngine
    implements CameraEngine, LiveCameraView, VideoCameraEngine, LoopCameraEngine {
  new(this.native, this.live);

  final CameraEngine native;
  final LiveCameraEngine live;

  /// 지금 쓰는 쪽. 처음 열기 전(null)엔 네이티브로 보낸다.
  CameraEngine? _active;

  final _events = StreamController<EngineEvent>.broadcast();
  StreamSubscription<EngineEvent>? _sub;

  CameraEngine get _current => _active ?? native;

  /// 실시간 엔진으로 돌고 있으면 그 미리보기 모양.
  @override
  LiveLook? get liveLook => identical(_active, live) ? live.liveLook : null;

  @override
  bool setAspectRatio(double ratio) => identical(_active, live) && live.setAspectRatio(ratio);

  @override
  Future<CameraSession> open(CameraConfig config) async {
    if (identical(_active, live)) return _use(live, await live.open(config));
    try {
      return _use(native, await native.open(config));
    } on EngineException catch (e) {
      if (e.code != EngineErrorCode.unsupported) rethrow;
      return _use(live, await live.open(config));
    }
  }

  CameraSession _use(CameraEngine engine, CameraSession session) {
    if (!identical(_active, engine)) {
      _active = engine;
      unawaited(_sub?.cancel());
      _sub = engine.events.listen(_events.add, onError: _events.addError);
    }
    return session;
  }

  @override
  Future<CameraSession> switchLens(CameraLens lens) => _current.switchLens(lens);

  @override
  Future<void> setFilter(FilterLayer left, {FilterLayer? right, double split = 1}) =>
      _current.setFilter(left, right: right, split: split);

  @override
  Future<void> setBeautyPlan(RenderPlan plan) => _current.setBeautyPlan(plan);

  @override
  Future<void> setFaceEffect(FaceEffectDef? effect, {int? glitter}) =>
      _current.setFaceEffect(effect, glitter: glitter);

  @override
  Future<CaptureResult> capture() => _current.capture();

  /// 동영상은 실시간 엔진만 찍는다.
  @override
  bool get canRecord => identical(_active, live) && live.canRecord;

  @override
  Future<void> startVideo() =>
      canRecord ? live.startVideo() : throw const EngineException(EngineErrorCode.unsupported);

  @override
  Future<VideoShot> stopVideo() =>
      canRecord ? live.stopVideo() : throw const EngineException(EngineErrorCode.unsupported);

  @override
  bool get canLoop => identical(_active, live) && live.canLoop;

  @override
  Future<VideoShot> takeLoop({Duration most = loopTake, void Function()? onTaken}) => canLoop
      ? live.takeLoop(most: most, onTaken: onTaken)
      : throw const EngineException(EngineErrorCode.unsupported);

  @override
  void endLoop() {
    if (_active case final LoopCameraEngine v) v.endLoop();
  }

  @override
  Future<void> setZoom(double ratio) => _current.setZoom(ratio);

  @override
  Future<void> setFocusPoint(double x, double y) => _current.setFocusPoint(x, y);

  @override
  Future<void> close() => _current.close();

  @override
  Stream<EngineEvent> get events => _events.stream;
}
