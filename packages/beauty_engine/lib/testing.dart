/// 테스트·위젯 미리보기용 가짜 엔진. 앱 코드에서는 쓰지 않는다.
library;

import 'dart:async';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:edit_core/edit_core.dart';

class FakePermissionGateway implements PermissionGateway {
  new({Map<PermissionKind, PermissionState>? states, this.grantOnRequest = true})
    : states = {...?states};

  final Map<PermissionKind, PermissionState> states;

  /// request 때 denied 를 granted 로 바꿀지.
  bool grantOnRequest;
  final List<PermissionKind> requested = [];
  int settingsOpened = 0;

  @override
  Future<PermissionState> status(PermissionKind kind) async =>
      states[kind] ?? PermissionState.denied;

  @override
  Future<PermissionState> request(PermissionKind kind) async {
    requested.add(kind);
    final s = await status(kind);
    if (s != PermissionState.denied) return s;
    return states[kind] = grantOnRequest
        ? PermissionState.granted
        : PermissionState.permanentlyDenied;
  }

  @override
  Future<bool> openAppSettings() async {
    settingsOpened++;
    return true;
  }
}

class FakeCameraEngine implements CameraEngine {
  new({this.failWith});

  /// 지정하면 open 이 이 오류로 실패한다.
  EngineErrorCode? failWith;
  CameraConfig? config;
  CameraLens? lens;
  FilterLayer? left;
  FilterLayer? right;
  double split = 1;
  FaceEffectDef? faceEffect;
  RenderPlan? beautyPlan;
  int captures = 0;
  bool closed = false;
  final _events = StreamController<EngineEvent>.broadcast();

  void emit(EngineEvent e) => _events.add(e);

  @override
  Future<CameraSession> open(CameraConfig config) async {
    if (failWith != null) throw EngineException(failWith!);
    this.config = config;
    lens = config.lens;
    closed = false;
    return _session();
  }

  @override
  Future<CameraSession> switchLens(CameraLens lens) async {
    this.lens = lens;
    return _session();
  }

  CameraSession _session() =>
      CameraSession(textureId: 1, width: 1080, height: 1440, lens: lens!, hasFlash: true);

  @override
  Future<void> setFilter(FilterLayer left, {FilterLayer? right, double split = 1}) async {
    this.left = left;
    this.right = right;
    this.split = split;
  }

  @override
  Future<void> setBeautyPlan(RenderPlan plan) async => beautyPlan = plan;

  @override
  Future<void> setFaceEffect(FaceEffectDef? effect, {int? glitter}) async => faceEffect = effect;

  @override
  Future<CaptureResult> capture() async {
    captures++;
    return CaptureResult(
      path: '/fake/capture_$captures.jpg',
      width: 1080,
      height: 1440,
      lens: lens ?? CameraLens.front,
      silent: config?.silent ?? true,
    );
  }

  @override
  Future<void> close() async => closed = true;

  @override
  Stream<EngineEvent> get events => _events.stream;
}

class FakeRenderEngine implements RenderEngine {
  final List<RenderPlan> previews = [];
  final List<ExportRequest> exports = [];

  @override
  Future<RenderPreview> openPreview(String sourcePath, {int maxLongEdge = 2048}) async =>
      const RenderPreview(textureId: 2, width: 1080, height: 1440);

  @override
  Future<void> updatePreview(int textureId, RenderPlan plan) async => previews.add(plan);

  @override
  Future<void> closePreview(int textureId) async {}

  @override
  Future<ExportResult> export(ExportRequest request) async {
    exports.add(request);
    return ExportResult(
      path: request.outPath,
      width: 1080,
      height: 1440,
      renderHash: request.plan.hash,
    );
  }
}

class FakeMediaLibrary implements MediaLibrary {
  new({this.failWith});

  /// 지정하면 저장이 이 오류로 실패한다.
  final EngineErrorCode? failWith;
  final List<String> saved = [];

  @override
  Future<String> save(String path, {required String album}) async {
    if (failWith != null) throw EngineException(failWith!, 'fake');
    saved.add(path);
    return 'fake://${saved.length}';
  }
}
