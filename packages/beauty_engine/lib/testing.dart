/// 테스트·위젯 미리보기용 가짜 엔진. 앱 코드에서는 쓰지 않는다.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:edit_core/edit_core.dart';

class FakePermissionGateway implements PermissionGateway {
  new({Map<PermissionKind, PermissionState>? states, this.grantOnRequest = true})
    : states = {...?states};

  final Map<PermissionKind, PermissionState> states;

  /// request 때 denied 를 granted 로 바꿀지. false 면 사용자가 창에서 거부한 것 → 이번 결과는 denied,
  /// 다음 status 부터 permanentlyDenied (OS 가 기억).
  bool grantOnRequest;

  /// 영구 거부 상태에서 request 하면 창이 뜨는지 (설정에서 '매번 묻기'로 바꾼 경우). 기본 false = 창 없이 바로 거절.
  bool promptsWhenBlocked = false;
  final List<PermissionKind> requested = [];
  int settingsOpened = 0;

  /// 넣으면 request 가 이것이 끝날 때까지 기다린다 (시스템 권한 창이 떠 있는 동안 흉내).
  Completer<void>? requestGate;

  @override
  Future<PermissionState> status(PermissionKind kind) async =>
      states[kind] ?? PermissionState.denied;

  @override
  Future<PermissionState> request(PermissionKind kind) async {
    requested.add(kind);
    await requestGate?.future;
    final s = await status(kind);
    final blocked = s == PermissionState.permanentlyDenied && !promptsWhenBlocked;
    if (blocked) return s; // 창 없이 바로 거절
    if (s != PermissionState.denied && s != PermissionState.permanentlyDenied) return s;
    if (grantOnRequest) return states[kind] = PermissionState.granted;
    states[kind] = PermissionState.permanentlyDenied;
    return PermissionState.denied; // 방금 창에서 거부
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

  /// open 이 불린 횟수.
  int opens = 0;

  /// 넣으면 open 이 이것이 끝날 때까지 기다린다 (카메라 여는 데 시간이 걸리는 기기 흉내).
  Completer<void>? openGate;

  /// 가짜 렌즈의 최대 배율.
  double maxZoom = 5;
  double zoom = 1;
  final List<(double, double)> focusPoints = [];
  final _events = StreamController<EngineEvent>.broadcast();

  void emit(EngineEvent e) => _events.add(e);

  @override
  Future<CameraSession> open(CameraConfig config) async {
    opens++;
    await openGate?.future;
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

  CameraSession _session() => CameraSession(
    textureId: 1,
    width: 1080,
    height: 1440,
    lens: lens!,
    hasFlash: true,
    maxZoom: maxZoom,
  );

  @override
  Future<void> setZoom(double ratio) async => zoom = ratio;

  @override
  Future<void> setFocusPoint(double x, double y) async => focusPoints.add((x, y));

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

  /// true 면 찍을 때 필터 입히기 전 사진(rawPath)과 [rawFilterId]·[rawFilterAmount] 를 같이 돌려준다 (실시간 카메라처럼).
  bool keepRaw = false;
  String? rawFilterId;
  int rawFilterAmount = 0;

  /// 카메라 묶음으로 찍은 흉내 ([CaptureResult.ops]).
  Map<String, Map<String, Object>> rawOps = const {};

  @override
  Future<CaptureResult> capture() async {
    captures++;
    final filter = keepRaw ? rawFilterId : null;
    return CaptureResult(
      path: '/fake/capture_$captures.jpg',
      width: 1080,
      height: 1440,
      lens: lens ?? CameraLens.front,
      silent: config?.silent ?? true,
      rawPath: keepRaw ? '/fake/capture_${captures}_raw.jpg' : null,
      filterId: filter,
      filterAmount: filter == null ? 0 : rawFilterAmount,
      ops: filter == null ? const {} : rawOps,
    );
  }

  @override
  Future<void> close() async => closed = true;

  @override
  Stream<EngineEvent> get events => _events.stream;
}

class FakeRenderEngine implements RenderEngine {
  new({this.unsupported = false});

  /// true 면 네이티브 엔진이 없는 기기처럼 미리보기·저장이 `unsupported` (ADR 0016 실시간 렌더러 시험).
  final bool unsupported;

  final List<RenderPlan> previews = [];
  final List<ExportRequest> exports = [];

  @override
  Future<RenderPreview> openPreview(String sourcePath, {int maxLongEdge = 2048}) async {
    if (unsupported) throw const EngineException(EngineErrorCode.unsupported);
    return const RenderPreview(textureId: 2, width: 1080, height: 1440);
  }

  @override
  Future<void> updatePreview(int textureId, RenderPlan plan) async => previews.add(plan);

  @override
  Future<void> closePreview(int textureId) async {}

  @override
  Future<ExportResult> export(ExportRequest request) async {
    exports.add(request);
    if (unsupported) throw const EngineException(EngineErrorCode.unsupported);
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

  /// 넣은 순간의 파일 내용 (파일이 없으면 null) — 넣은 뒤 지워지는 임시 복사본도 확인할 수 있게.
  final List<Uint8List?> savedBytes = [];

  @override
  Future<String> save(String path, {required String album}) async {
    if (failWith != null) throw EngineException(failWith!, 'fake');
    saved.add(path);
    final f = File(path);
    savedBytes.add(f.existsSync() ? f.readAsBytesSync() : null);
    return 'fake://${saved.length}';
  }
}

/// 가짜 사진 보관함. [count] 장이 최근 순으로 있다. 썸네일·원본 경로는 실제 파일이 아니다.
class FakePhotoGallery implements PhotoGallery {
  new({this.count = 0, this.failWith});

  final int count;
  final EngineErrorCode? failWith;
  final List<({int offset, int limit})> pages = [];
  final List<String> exported = [];

  static String idOf(int i) => 'fake-photo-$i';

  @override
  Future<List<PhotoAsset>> recent({required int limit, int offset = 0}) async {
    if (failWith != null) throw EngineException(failWith!, 'fake');
    pages.add((offset: offset, limit: limit));
    final end = (offset + limit).clamp(0, count);
    return [
      for (var i = offset; i < end; i++)
        PhotoAsset(
          id: idOf(i),
          width: 3000,
          height: 4000,
          takenAt: DateTime.utc(2026, 12, 20).subtract(Duration(minutes: i)),
        ),
    ];
  }

  @override
  Future<String> thumbnail(String id, {required int size}) async => '/fake/thumbs/$id-$size.jpg';

  @override
  Future<String> exportOriginal(String id) async {
    if (failWith != null) throw EngineException(failWith!, 'fake');
    exported.add(id);
    return '/fake/pick/$id.jpg';
  }
}

/// 가짜 공유. 보낸 기록만 남긴다.
class FakeSharer implements Sharer {
  new({this.targets = const []});

  final List<ShareTarget> targets;
  final List<({String path, String mime, ShareTarget? target})> shared = [];

  @override
  Future<List<ShareTarget>> installedTargets() async => targets;

  @override
  Future<bool> share(String path, {String mime = 'image/png', ShareTarget? target}) async {
    shared.add((path: path, mime: mime, target: target));
    return true;
  }
}

class FakeDeviceInfo implements DeviceInfoSource {
  new([
    this.value = const DeviceInfo(
      platform: 'android',
      mediaPerformanceClass: 34,
      totalMemoryMb: 8192,
    ),
  ]);

  DeviceInfo value;

  /// true 면 엔진 없음(unsupported) 처럼 실패한다.
  bool fail = false;

  @override
  Future<DeviceInfo> info() async {
    if (fail) throw const EngineException(EngineErrorCode.unsupported);
    return value;
  }
}

/// 가짜 동영상 굽기. 부탁받은 일을 적어 두고 [gate] 가 있으면 그때까지 기다린다.
class FakeVideoRenderer implements VideoRenderer, ClipMaker {
  final List<VideoRenderJob> jobs = [];

  /// 왔다갔다로 묶어 달라고 한 일과 그때 장면 파일의 크기.
  final List<ClipJob> clips = [];
  final List<int> clipBytes = [];

  @override
  Future<VideoFile> clip(ClipJob job) async {
    clips.add(job);
    clipBytes.add(File(job.framesPath).lengthSync());
    if (failWith case final code?) throw EngineException(code, 'fake');
    return VideoFile(
      path: job.outPath,
      width: job.width,
      height: job.height,
      duration: Duration(milliseconds: job.order.length * 1000 ~/ job.fps),
    );
  }

  Completer<void>? gate;
  EngineErrorCode? failWith;
  int cancels = 0;
  void Function(double value)? progress;

  @override
  Future<VideoFile> render(VideoRenderJob job, {void Function(double value)? onProgress}) async {
    jobs.add(job);
    progress = onProgress;
    await gate?.future;
    if (failWith case final code?) throw EngineException(code, 'fake');
    return VideoFile(
      path: job.outPath,
      width: job.width,
      height: job.height,
      duration: const Duration(seconds: 7),
    );
  }

  @override
  Future<void> cancel() async {
    cancels++;
    failWith = EngineErrorCode.cancelled;
    gate?.complete();
  }
}

/// 장면을 골라 넘기는 가짜 훑기.
class FakeVideoScanner implements VideoScanner {
  new({this.scene, this.failWith});

  /// 그 시각의 장면 (없으면 작은 회색 그림).
  VideoScene Function(Duration at)? scene;
  EngineErrorCode? failWith;

  /// 부탁받은 구간들.
  final List<(Duration, Duration)> asked = [];

  @override
  Future<int> scan(
    String path, {
    required Duration start,
    required Duration end,
    required int fps,
    required int longEdge,
    required Future<bool> Function(VideoScene scene) onScene,
  }) async {
    asked.add((start, end));
    if (failWith case final code?) throw EngineException(code, 'fake');
    var n = 0;
    while (true) {
      final at = start + Duration(microseconds: n * 1000000 ~/ fps);
      if (at >= end) break;
      n++;
      final next =
          scene?.call(at) ??
          VideoScene(
            at: at,
            width: 8,
            height: 8,
            bytesPerRow: 32,
            rotation: 0,
            bgra: true,
            bytes: Uint8List(8 * 8 * 4),
          );
      if (!await onScene(next)) break;
    }
    return n;
  }
}
