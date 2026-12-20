import 'dart:async';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum CameraStatus { idle, opening, ready, needsPermission, failed }

@immutable
class CameraViewState {
  const new({
    required this.order,
    required this.intensities,
    this.status = CameraStatus.idle,
    this.lens = CameraLens.front,
    this.session,
    this.index = 0,
    this.faceEffect,
    this.faces = const [],
    this.thermalLevel = 0,
    this.capturing = false,
    this.lastCapture,
    this.error,
    this.aspectRatio = 3 / 4,
    this.zoom = 1,
  });

  final CameraStatus status;
  final CameraLens lens;
  final CameraSession? session;
  final FilterOrder order;
  final int index;
  final FilterIntensityStore intensities;
  final FaceEffectDef? faceEffect;
  final List<FaceBox> faces;
  final int thermalLevel;
  final bool capturing;
  final CaptureResult? lastCapture;
  final EngineErrorCode? error;
  final double aspectRatio;

  /// 지금 확대 배율 (1 ~ session.maxZoom).
  final double zoom;

  double get maxZoom => session?.maxZoom ?? 1;

  FilterSlot get slot => order.slots[index];
  FilterDef? get filter => slot.filter;
  int get intensity => filter == null ? 0 : intensities.intensityOf(filter!, lens);
  bool get anyFaceWearsGlasses => faces.any((f) => f.wearsGlasses);

  CameraViewState copyWith({
    CameraStatus? status,
    CameraLens? lens,
    CameraSession? session,
    FilterOrder? order,
    int? index,
    FilterIntensityStore? intensities,
    FaceEffectDef? Function()? faceEffect,
    List<FaceBox>? faces,
    int? thermalLevel,
    bool? capturing,
    CaptureResult? Function()? lastCapture,
    EngineErrorCode? Function()? error,
    double? aspectRatio,
    double? zoom,
  }) => CameraViewState(
    status: status ?? this.status,
    lens: lens ?? this.lens,
    session: session ?? this.session,
    order: order ?? this.order,
    index: index ?? this.index,
    intensities: intensities ?? this.intensities,
    faceEffect: faceEffect != null ? faceEffect() : this.faceEffect,
    faces: faces ?? this.faces,
    thermalLevel: thermalLevel ?? this.thermalLevel,
    capturing: capturing ?? this.capturing,
    lastCapture: lastCapture != null ? lastCapture() : this.lastCapture,
    error: error != null ? error() : this.error,
    aspectRatio: aspectRatio ?? this.aspectRatio,
    zoom: zoom ?? this.zoom,
  );
}

/// 카메라 화면 상태 (설계서 4장·19장). 엔진 호출은 모두 여기서만 한다.
class CameraController extends Notifier<CameraViewState> {
  StreamSubscription<EngineEvent>? _events;

  CameraEngine get _engine => ref.read(cameraEngineProvider);
  Analytics get _analytics => ref.read(analyticsProvider);

  @override
  CameraViewState build() {
    final settings = ref.read(appSettingsProvider);
    // onDispose 안에서는 ref 를 쓸 수 없어서 엔진을 미리 잡아 둔다.
    final engine = _engine;
    ref.onDispose(() {
      unawaited(_events?.cancel());
      unawaited(engine.close().catchError((Object _) {}));
    });
    return CameraViewState(
      order: _buildOrder(settings.favoriteFilters),
      intensities: FilterIntensityStore(values: settings.intensities),
    );
  }

  static FilterOrder _buildOrder(List<String> favorites) => FilterOrder.build(
    filters: builtInFilters,
    categories: builtInFilterCategories,
    favorites: favorites,
  );

  /// 권한 확인은 화면이 먼저 한다. 여기서는 권한이 있다고 보고 연다.
  Future<void> open({String? initialFilterId}) async {
    if (initialFilterId != null) {
      state = state.copyWith(index: state.order.indexOf(initialFilterId));
    }
    state = state.copyWith(status: CameraStatus.opening, error: () => null);
    final settings = ref.read(appSettingsProvider);
    try {
      final session = await _engine.open(
        CameraConfig(
          lens: state.lens,
          aspectRatio: state.aspectRatio,
          mirrorFront: settings.mirrorFront,
          silent: !settings.highQualityCapture,
        ),
      );
      _events ??= _engine.events.listen(_onEvent, onError: (_) {});
      // 세션을 새로 열면 렌즈가 1배로 돌아온다.
      state = state.copyWith(status: CameraStatus.ready, session: session, zoom: 1);
      await _pushFilter();
      await _pushBeauty();
      await _engine.setFaceEffect(state.faceEffect);
    } on EngineException catch (e) {
      state = state.copyWith(status: CameraStatus.failed, error: () => e.code);
    }
  }

  void markNeedsPermission() => state = state.copyWith(status: CameraStatus.needsPermission);

  Future<void> pause() async {
    if (state.status != CameraStatus.ready) return;
    await _engine.close().catchError((Object _) {});
    state = state.copyWith(status: CameraStatus.idle);
  }

  Future<void> flip() async {
    final lens = state.lens == CameraLens.front ? CameraLens.rear : CameraLens.front;
    _analytics.cameraSwitchLens(lens: EvCameraSwitchLensLens.values.byName(lens.name));
    state = state.copyWith(lens: lens);
    if (state.status != CameraStatus.ready) return;
    try {
      state = state.copyWith(session: await _engine.switchLens(lens), zoom: 1);
      // 렌즈마다 강도와 LUT(전면 전용)가 다르다.
      await _pushFilter();
    } on EngineException catch (e) {
      state = state.copyWith(status: CameraStatus.failed, error: () => e.code);
    }
  }

  FilterLayer layerAt(int index) {
    final f = state.order.slots[index].filter;
    return FilterLayer.of(
      f,
      state.lens,
      f == null ? 0 : state.intensities.intensityOf(f, state.lens),
    );
  }

  /// 스와이프 중 한 프레임. 엔진에는 두 필터와 경계만 보낸다.
  void previewSplit(SplitFrame frame) {
    if (state.status != CameraStatus.ready) return;
    unawaited(
      _engine
          .setFilter(
            layerAt(frame.leftIndex),
            right: frame.isSingle ? null : layerAt(frame.rightIndex),
            split: frame.isSingle ? 1 : frame.split,
          )
          .catchError((Object _) {}),
    );
  }

  Future<void> selectIndex(int index, {double velocity = 0, bool committed = true}) async {
    final from = state.filter?.id ?? 'original';
    final clamped = index.clamp(0, state.order.length - 1);
    state = state.copyWith(index: clamped);
    _analytics.filterSwipe(
      from: from,
      to: state.filter?.id ?? 'original',
      committed: committed,
      velocityBucket: velocity.abs() < 300
          ? EvVelocityBucket.slow
          : velocity.abs() < 1200
          ? EvVelocityBucket.medium
          : EvVelocityBucket.fast,
    );
    await _pushFilter();
  }

  Future<void> setIntensity(int value) async {
    final f = state.filter;
    if (f == null) return;
    state = state.copyWith(intensities: state.intensities.set(f, state.lens, value));
    await _pushFilter();
  }

  /// 슬라이더를 놓았을 때 저장하고 한 번만 기록한다.
  void commitIntensity() {
    final f = state.filter;
    if (f == null) return;
    ref
        .read(appSettingsProvider.notifier)
        .update((s) => s.copyWith(intensities: state.intensities.toJson()));
    _analytics.filterIntensityChange(
      filterId: f.id,
      lens: EvFilterIntensityChangeLens.values.byName(state.lens.name),
    );
  }

  Future<void> resetIntensity() async {
    final f = state.filter;
    if (f == null) return;
    state = state.copyWith(intensities: state.intensities.reset(f, state.lens));
    commitIntensity();
    await _pushFilter();
  }

  void toggleFavorite() {
    final f = state.filter;
    if (f == null) return;
    ref.read(appSettingsProvider.notifier).toggleFavorite(f.id);
    final favorites = ref.read(appSettingsProvider).favoriteFilters;
    _analytics.filterFavorite(filterId: f.id, onValue: favorites.contains(f.id));
    final order = _buildOrder(favorites);
    state = state.copyWith(order: order, index: order.indexOf(f.id));
  }

  Future<void> setFaceEffect(FaceEffectDef? effect) async {
    state = state.copyWith(faceEffect: () => effect);
    if (state.status == CameraStatus.ready) {
      await _engine.setFaceEffect(effect).catchError((Object _) {});
    }
  }

  Future<CaptureResult?> capture() async {
    if (state.status != CameraStatus.ready || state.capturing) return null;
    state = state.copyWith(capturing: true);
    try {
      final r = await _engine.capture();
      _analytics.cameraCapture(
        captureMode: r.silent ? EvCaptureMode.silent : EvCaptureMode.highQuality,
        lens: EvCameraCaptureLens.values.byName(r.lens.name),
        beautyOn: ref.read(appSettingsProvider).beautyOn,
        filterId: state.filter?.id ?? 'original',
      );
      state = state.copyWith(capturing: false, lastCapture: () => r);
      return r;
    } on EngineException catch (e) {
      state = state.copyWith(capturing: false, error: () => e.code);
      return null;
    }
  }

  /// 두 손가락 확대. 1 ~ 렌즈 최대 배율로 자른다. 엔진이 확대를 못 하면(최대 1배) 아무것도 안 한다.
  Future<void> setZoom(double ratio) async {
    if (state.status != CameraStatus.ready) return;
    final z = ratio.clamp(1.0, state.maxZoom);
    if (z == state.zoom) return;
    state = state.copyWith(zoom: z);
    await _engine.setZoom(z).catchError((Object _) {});
  }

  /// 탭한 곳에 초점. [x]·[y] 는 프리뷰 기준 0~1.
  Future<void> focusAt(double x, double y) async {
    if (state.status != CameraStatus.ready) return;
    await _engine.setFocusPoint(x.clamp(0.0, 1.0), y.clamp(0.0, 1.0)).catchError((Object _) {});
  }

  void clearCapture() => state = state.copyWith(lastCapture: () => null);

  /// 비율을 바꾸면 세션을 다시 연다 (센서 출력 크기가 바뀐다).
  Future<void> setAspectRatio(double ratio) async {
    if (ratio == state.aspectRatio) return;
    final wasReady = state.status == CameraStatus.ready;
    state = state.copyWith(aspectRatio: ratio);
    if (!wasReady) return;
    await _engine.close().catchError((Object _) {});
    await open();
  }

  Future<void> setBeautyOn({required bool on}) async {
    ref.read(appSettingsProvider.notifier).update((s) => s.copyWith(beautyOn: on));
    await _pushBeauty();
  }

  /// 카메라 실시간 보정: 실시간 등급(q1)인 무료 뷰티 도구를 기본값으로 건다.
  /// 끄면 빈 계획을 보내 필터만 남긴다.
  Future<void> _pushBeauty() async {
    if (state.status != CameraStatus.ready) return;
    final on = ref.read(appSettingsProvider).beautyOn;
    final registry = ref.read(toolRegistryProvider);
    var stack = EditStack.empty;
    if (on) {
      final now = DateTime.now();
      for (final t in registry.all) {
        if (t.category != ToolCategory.beauty || t.cameraTier != QualityTier.q1) continue;
        if (t.tier != ToolTier.free || t.macro) continue;
        stack = stack.apply(
          EditOp(id: 'cam.${t.id}', type: t.id, params: t.defaults, createdAt: now),
        );
      }
    }
    final plan = RenderPlan.build(
      stack,
      registry: registry,
      policy: ref.read(policyContextProvider),
    );
    await _engine.setBeautyPlan(plan).catchError((Object _) {});
  }

  Future<void> _pushFilter() async {
    if (state.status != CameraStatus.ready) return;
    await _engine.setFilter(layerAt(state.index)).catchError((Object _) {});
  }

  void _onEvent(EngineEvent e) {
    switch (e) {
      case FacesDetected(:final faces):
        state = state.copyWith(faces: faces);
        // 실제 안경을 쓴 얼굴에는 가상 안경을 겹치지 않는다 (설계서 19.9).
        if (state.faceEffect?.isGlasses ?? false) {
          if (state.anyFaceWearsGlasses) unawaited(setFaceEffect(null));
        }
      case ThermalChanged(:final level):
        if (level != state.thermalLevel) {
          _analytics.thermalState(level: EvLevel.values[level.clamp(0, EvLevel.values.length - 1)]);
        }
        state = state.copyWith(thermalLevel: level);
      case EngineFault(:final code):
        state = state.copyWith(status: CameraStatus.failed, error: () => code);
    }
  }
}

final NotifierProvider<CameraController, CameraViewState> cameraControllerProvider =
    NotifierProvider.autoDispose<CameraController, CameraViewState>(CameraController.new);
