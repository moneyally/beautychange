import 'dart:async';
import 'dart:io';
import 'dart:ui' show Size;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/billing/entitlements_notifier.dart';
import 'package:beautychange/core/device/device_tier.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/storage/app_dirs.dart';
import 'package:beautychange/features/camera/fx/face_fx.dart';
import 'package:beautychange/features/camera/fx/fx_recipe.dart';
import 'package:beautychange/features/camera/live/live_camera_engine.dart';
import 'package:beautychange/features/camera/live/live_eyes.dart';
import 'package:beautychange/features/camera/video/loop_shot.dart';
import 'package:beautychange/features/camera/video/video_look_bake.dart';
import 'package:beautychange/features/camera/video/video_shot.dart';
import 'package:beautychange/features/editor/editor_controller.dart'
    show SaveDone, SaveFailed, SaveNeedsPro, SaveOutcome;
import 'package:beautychange/features/my_effects/my_effect_store.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum CameraStatus { idle, opening, ready, needsPermission, failed }

/// 동영상을 찍는 중 (ADR 0048).
@immutable
class Recording {
  const new({this.locked = false, this.sound = false, this.loop = false, this.most});

  /// 손을 떼도 계속 찍는다 (옆 자물쇠로 밀었다).
  final bool locked;

  /// 소리도 담고 있나.
  final bool sound;

  /// 왔다갔다 찍기.
  final bool loop;

  /// 왔다갔다가 저절로 끝나는 때. null 이면 동영상 최대 길이.
  final Duration? most;
}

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
    this.recording,
    this.lastVideo,
    this.capturedFaceEffect,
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

  /// 동영상을 찍는 중이면 그 상태.
  final Recording? recording;

  /// 방금 찍은 동영상 (확인 화면).
  final VideoShot? lastVideo;

  /// 찍을 때 얼굴에 그려진 얼굴 효과 (얼굴이 보였을 때만). 저장 판정에 쓴다 — 사진에 구워져 뺄 수 없다.
  final FaceEffectDef? capturedFaceEffect;
  final EngineErrorCode? error;
  final double aspectRatio;

  /// 지금 확대 배율 (1 ~ session.maxZoom).
  final double zoom;

  double get maxZoom => session?.maxZoom ?? 1;

  FilterSlot get slot => order.slots[index];
  FilterDef? get filter => slot.filter;
  CameraDef? get camera => slot.camera;

  /// 세기 막대 값: 카메라면 묶음 전체의 진하기, 필터면 그 필터 세기.
  int get intensity => switch ((camera, filter)) {
    _ when slot.saved != null => slot.saved!.amount,
    (final c?, _) => intensities.cameraOf(c).strength,
    (_, final f?) => intensities.intensityOf(f, lens),
    _ => 0,
  };

  /// 카메라 묶음의 입자 막대 값.
  int get grain => slot.saved?.grain ?? (camera == null ? 50 : intensities.cameraOf(camera!).grain);

  /// 지금 화면을 내 효과로 저장할 수 있나: 얼굴 효과나 카메라 묶음이 있고, 이미 저장한 칸이 아닐 때.
  /// 필터 하나만 켠 것은 ☆ 즐겨찾기가 맡는다. 내 효과 칸에서 얼굴 효과를 바꿨으면 새로 저장할 수 있다.
  bool get canSaveLook => switch (slot.saved) {
    final s? => s.faceEffect != faceEffect?.id && !(faceEffect == null && s.look == null),
    null => faceEffect != null || camera != null,
  };

  bool get anyFaceWearsGlasses => faces.any((f) => f.wearsGlasses);

  /// [index] 칸을 지금 렌즈·기억한 세기로 입힌 모양 (미리보기·띠·고르는 판·찍기가 같은 것을 쓴다).
  FilterLayer layerAt(int index) {
    final slot = order.slots[index];
    final f = slot.filter;
    final mine = slot.saved;
    if ((slot.camera, f) case (final c?, final f?)) {
      final v = mine == null ? intensities.cameraOf(c) : (strength: mine.amount, grain: mine.grain);
      return FilterLayer.camera(c, f, lens, strength: v.strength, grain: v.grain);
    }
    return FilterLayer.of(
      f,
      lens,
      f == null ? 0 : mine?.amount ?? intensities.intensityOf(f, lens),
    );
  }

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
    Recording? Function()? recording,
    VideoShot? Function()? lastVideo,
    FaceEffectDef? Function()? capturedFaceEffect,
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
    recording: recording != null ? recording() : this.recording,
    lastVideo: lastVideo != null ? lastVideo() : this.lastVideo,
    capturedFaceEffect: capturedFaceEffect != null ? capturedFaceEffect() : this.capturedFaceEffect,
    error: error != null ? error() : this.error,
    aspectRatio: aspectRatio ?? this.aspectRatio,
    zoom: zoom ?? this.zoom,
  );
}

/// 저장 판정에서 PRO 얼굴 효과 때문에 막혔다는 표시 ([SaveNeedsPro.lockedTools] 에 든다).
const proFaceEffectLock = 'face.effect';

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
      _keepTimer?.cancel();
      _limitTimer?.cancel();
      unawaited(_events?.cancel());
      unawaited(engine.close().catchError((Object _) {}));
    });
    // 내 효과는 DB 에서 조금 뒤에 온다. 저장·지우기도 이 길로 띠에 반영된다. 보고 있던 칸은 그대로 둔다.
    ref.listen(myEffectsProvider, (_, next) {
      if (next.value case final mine?) _setSaved(mine);
    });
    final mine = ref.read(myEffectsProvider).value ?? const <SavedLook>[];
    final order = _buildOrder(settings.favoriteFilters, mine);
    return CameraViewState(
      order: order,
      index: order.originalIndex,
      intensities: FilterIntensityStore(values: settings.intensities),
    );
  }

  void _setSaved(List<SavedLook> mine) {
    final id = state.slot.id;
    final order = _buildOrder(ref.read(appSettingsProvider).favoriteFilters, mine);
    state = state.copyWith(order: order, index: order.indexOf(id));
  }

  static FilterOrder _buildOrder(List<String> favorites, List<SavedLook> saved) =>
      FilterOrder.build(
        filters: FilterShelf.shown,
        categories: builtInFilterCategories,
        favorites: favorites,
        cameras: builtInCameras,
        saved: saved,
      );

  /// 여는 중에 [pause] 가 불렸으면 true — 다 열리자마자 다시 닫는다 (앱이 뒤로 간 사이 카메라를 쥐고 있지 않게).
  var _pauseWhenOpen = false;

  /// 닫는 중이면 그 작업. 다 닫힌 다음에 열어야 한다 — 닫는 사이에 연 것으로 치면 까만 화면에 남는다.
  Future<void>? get closing => _closing;
  Future<void>? _closing;

  /// 권한 확인은 화면이 먼저 한다. 여기서는 권한이 있다고 보고 연다.
  Future<void> open({String? initialFilterId}) async {
    _pauseWhenOpen = false;
    if (_closing case final closing?) {
      await closing;
      // 기다리는 사이 나갔거나 앱이 또 뒤로 갔다.
      if (!ref.mounted || _pauseWhenOpen) return;
    }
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
          silent: settings.quietCapture,
        ),
      );
      // 여는 사이 화면을 나갔다: 닫기는 엔진이 줄 세워 두었다 (FallbackCameraEngine).
      if (!ref.mounted) return;
      if (_pauseWhenOpen) {
        _pauseWhenOpen = false;
        await _engine.close().catchError((Object _) {});
        if (!ref.mounted) return;
        state = state.copyWith(status: CameraStatus.idle);
        return;
      }
      _events ??= _engine.events.listen(_onEvent, onError: (_) {});
      // 세션을 새로 열면 렌즈가 1배로 돌아온다.
      _zoom = 1;
      state = state.copyWith(status: CameraStatus.ready, session: session, zoom: 1);
      // 찍은 사진을 보던 중에 앱을 다녀왔으면 다시 쉰다.
      if (state.lastCapture != null || state.lastVideo != null) _cover(on: true);
      await _pushFilter();
      // 기기 등급을 알아야 얼굴형(q2↑)을 넣을지 정한다. 못 읽으면 q1 (cameraTierProvider).
      await ref.read(cameraTierProvider.future);
      if (!ref.mounted) return;
      await _pushBeauty();
      if (!ref.mounted) return;
      await _engine.setFaceEffect(state.faceEffect);
    } on EngineException catch (e) {
      if (!ref.mounted) return;
      state = state.copyWith(status: CameraStatus.failed, error: () => e.code);
    }
  }

  void markNeedsPermission() => state = state.copyWith(status: CameraStatus.needsPermission);

  Future<void> pause() async {
    // 이미 닫는 중이면 같이 기다린다 (앱이 뒤로 갈 때 세 번 불린다).
    if (_closing case final closing?) {
      _pauseWhenOpen = true;
      return await closing;
    }
    if (state.status == CameraStatus.opening) {
      _pauseWhenOpen = true;
      return;
    }
    if (state.status != CameraStatus.ready) return;
    await (_closing = _close().whenComplete(() => _closing = null));
  }

  Future<void> _close() async {
    final engine = _engine;
    // 찍는 중에 앱이 뒤로 가면 거기까지 찍은 것으로 끝낸다 (버리지 않는다).
    if (state.recording != null) await finishVideo();
    await engine.close().catchError((Object _) {});
    if (ref.mounted) state = state.copyWith(status: CameraStatus.idle);
  }

  bool _flipping = false;

  Future<void> flip() async {
    // 바꾸는 중에 또 누른 것은 흘린다 (연달아 누르면 카메라 두 개가 한꺼번에 열린다).
    if (_flipping) return;
    _flipping = true;
    try {
      await _flip();
    } finally {
      _flipping = false;
    }
  }

  Future<void> _flip() async {
    final lens = state.lens == CameraLens.front ? CameraLens.rear : CameraLens.front;
    _analytics.cameraSwitchLens(lens: EvCameraSwitchLensLens.values.byName(lens.name));
    state = state.copyWith(lens: lens);
    if (state.status != CameraStatus.ready) return;
    try {
      final session = await _engine.switchLens(lens);
      if (!ref.mounted) return;
      _zoom = 1;
      state = state.copyWith(session: session, zoom: 1);
      // 렌즈마다 강도와 LUT(전면 전용)가 다르다.
      await _pushFilter();
    } on EngineException catch (e) {
      if (!ref.mounted) return;
      state = state.copyWith(status: CameraStatus.failed, error: () => e.code);
    }
  }

  /// 스와이프 중 한 프레임. 엔진에는 두 필터와 경계만 보낸다.
  void previewSplit(SplitFrame frame) {
    if (state.status != CameraStatus.ready) return;
    unawaited(
      _engine
          .setFilter(
            state.layerAt(frame.leftIndex),
            right: frame.isSingle ? null : state.layerAt(frame.rightIndex),
            split: frame.isSingle ? 1 : frame.split,
          )
          .catchError((Object _) {}),
    );
  }

  Future<void> selectIndex(int index, {double velocity = 0, bool committed = true}) async {
    final before = state.slot;
    final clamped = index.clamp(0, state.order.length - 1);
    state = state.copyWith(index: clamped);
    _analytics.filterSwipe(
      from: before.trackId,
      to: state.slot.trackId,
      committed: committed,
      velocityBucket: velocity.abs() < 300
          ? EvVelocityBucket.slow
          : velocity.abs() < 1200
          ? EvVelocityBucket.medium
          : EvVelocityBucket.fast,
    );
    await _pushFilter();
    await _wearSavedFace(before);
  }

  /// 내 효과로 넘어오기 전에 켜 두었던 얼굴 효과. 내 효과에서 나가면 이것으로 돌아간다
  /// (저장한 효과를 구경만 했는데 쓰던 얼굴 효과가 사라지거나, 반대로 남아 있으면 안 된다).
  FaceEffectDef? _faceBefore;

  Future<void> _wearSavedFace(FilterSlot before) async {
    final now = state.slot.saved;
    if (before == state.slot || (now == null && before.saved == null)) return;
    if (before.saved == null) _faceBefore = state.faceEffect;
    final want = now == null
        ? _faceBefore
        : now.faceEffect == null
        ? null
        : ref.read(faceEffectCatalogProvider).byId(now.faceEffect!);
    if (want?.id != state.faceEffect?.id) await _applyFace(want);
  }

  Future<void> setIntensity(int value) async {
    final f = state.filter;
    if (f == null) return;
    if (_tuneSaved((s) => s.copyWith(amount: value))) {
      await _pushFilter();
      return;
    }
    final c = state.camera;
    state = state.copyWith(
      intensities: c == null
          ? state.intensities.set(f, state.lens, value)
          : state.intensities.setCamera(c, strength: value),
    );
    await _pushFilter();
  }

  /// 카메라 묶음의 입자 (0~100, 50 = 정해 둔 만큼).
  Future<void> setCameraGrain(int value) async {
    final c = state.camera;
    if (c == null) return;
    if (_tuneSaved((s) => s.copyWith(grain: value))) {
      await _pushFilter();
      return;
    }
    state = state.copyWith(intensities: state.intensities.setCamera(c, grain: value));
    await _pushFilter();
  }

  /// 내 효과 칸이면 막대가 그 효과의 값을 바꾼다 (다른 데서 쓰는 필터 세기는 안 건드린다). 아니면 false.
  bool _tuneSaved(SavedLook Function(SavedLook) change) {
    final mine = state.slot.saved;
    if (mine == null) return false;
    final next = change(mine);
    // 띠에는 오래된 것부터 놓이므로 새것이 앞이 되게 뒤집는다.
    final looks = [for (final s in state.order.slots) ?s.saved].reversed;
    _setSaved([
      for (final x in looks)
        if (x.id == next.id) next else x,
    ]);
    return true;
  }

  /// 슬라이더를 놓았을 때 저장하고 한 번만 기록한다.
  void commitIntensity() {
    final f = state.filter;
    if (f == null) return;
    if (state.slot.saved case final mine?) {
      unawaited(ref.read(myEffectsProvider.notifier).save(mine));
      return;
    }
    ref
        .read(appSettingsProvider.notifier)
        .update((s) => s.copyWith(intensities: state.intensities.toJson()));
    _analytics.filterIntensityChange(
      filterId: state.slot.id ?? f.id,
      lens: EvFilterIntensityChangeLens.values.byName(state.lens.name),
    );
  }

  Future<void> resetIntensity() async {
    final f = state.filter;
    if (f == null) return;
    final c = state.camera;
    if (_tuneSaved(
      (s) => s.copyWith(
        amount: c == null
            ? f.defaultIntensity(state.lens, frontScale: state.intensities.frontScale)
            : 50,
        grain: 50,
      ),
    )) {
      commitIntensity();
      await _pushFilter();
      return;
    }
    state = state.copyWith(
      intensities: c == null
          ? state.intensities.reset(f, state.lens)
          : state.intensities.resetCamera(c),
    );
    commitIntensity();
    await _pushFilter();
  }

  void toggleFavorite() {
    final f = state.filter;
    if (f == null || state.camera != null || state.slot.saved != null) return;
    ref.read(appSettingsProvider.notifier).toggleFavorite(f.id);
    final favorites = ref.read(appSettingsProvider).favoriteFilters;
    _analytics.filterFavorite(filterId: f.id, onValue: favorites.contains(f.id));
    final order = _buildOrder(favorites, ref.read(myEffectsProvider).value ?? const []);
    state = state.copyWith(order: order, index: order.indexOf(f.id));
  }

  /// 사용자가 얼굴 효과를 골랐다. 내 효과 칸에서 골랐어도 그 뒤로 쓰는 효과가 된다.
  Future<void> setFaceEffect(FaceEffectDef? effect) {
    if (state.slot.saved != null) _faceBefore = effect;
    return _applyFace(effect);
  }

  /// 지금 화면(색·진하기·얼굴 효과)을 내 효과로 저장하고 그 칸으로 간다. 같은 것이 이미 있으면 그 칸으로만 간다.
  Future<SavedLook?> saveLook(String Function(int n) nameOf) async {
    if (!state.canSaveLook) return null;
    final mine = await ref.read(myEffectsProvider.future);
    final slot = state.slot;
    final names = {for (final m in mine) m.name};
    var n = 1;
    while (names.contains(nameOf(n))) {
      n++;
    }
    final made = SavedLook(
      id: DateTime.now().microsecondsSinceEpoch.toRadixString(36),
      name: nameOf(n),
      look: slot.lookId,
      amount: state.intensity,
      grain: state.grain,
      faceEffect: state.faceEffect?.id,
    );
    if (made.isEmpty) return null;
    final same = mine.where(made.sameAs).firstOrNull;
    if (same == null) {
      _analytics.myEffectSave(hasLook: made.look != null, hasEffect: made.faceEffect != null);
      await ref.read(myEffectsProvider.notifier).add(made);
    }
    if (!ref.mounted) return null;
    final id = FilterSlot.savedSlotId((same ?? made).id);
    _setSaved(ref.read(myEffectsProvider).value ?? const []);
    await selectIndex(state.order.indexOf(id));
    return same ?? made;
  }

  /// 만드는 중인 효과를 화면에만 입혀 본다 (고른 것으로 치지 않는다).
  Future<void> tryFace(FaceEffectDef? effect) => _applyFace(effect);

  /// 만든 효과를 내 효과로 저장하고 그 칸으로 간다. 그 칸에서 나가면 만들기 전 얼굴([before])로 돌아간다.
  Future<SavedLook?> keepMade(
    FaceEffectDef made, {
    required FaceEffectDef? before,
    required String Function(int n) nameOf,
  }) async {
    await setFaceEffect(made);
    final look = await saveLook(nameOf);
    _faceBefore = before;
    return look;
  }

  /// 저장해 둔 내 효과의 얼굴 효과를 다시 만든 것으로 바꾼다 (이름·색·자리는 그대로).
  Future<void> remakeLook(SavedLook look, FaceEffectDef made) async {
    final now = [
      for (final m in await ref.read(myEffectsProvider.future))
        if (m.id == look.id) m,
    ].firstOrNull;
    if (now == null) return;
    await ref.read(myEffectsProvider.notifier).save(now.copyWith(faceEffect: made.id));
    if (!ref.mounted) return;
    _setSaved(ref.read(myEffectsProvider).value ?? const []);
    if (state.slot.saved?.id == look.id) await _applyFace(made);
  }

  /// 내 효과를 지운다. 지금 쓰고 있던 것이면 먼저 원본으로 나온다 (쓰던 얼굴 효과도 돌아온다).
  /// 돌려준 함수를 부르면 되살아난다.
  Future<Future<void> Function()> deleteLook(String id) async {
    if (state.slot.saved?.id == id) await selectIndex(state.order.originalIndex);
    return await ref.read(myEffectsProvider.notifier).delete(id);
  }

  Future<void> _applyFace(FaceEffectDef? effect) async {
    state = state.copyWith(faceEffect: () => effect);
    if (state.status == CameraStatus.ready) {
      await _engine.setFaceEffect(effect).catchError((Object _) {});
      // 효과가 같이 켜는 매끈·눈 크기.
      await _pushBeauty();
    }
  }

  /// [review] false = 확인 화면을 띄우지 않는다 (네컷은 네 장을 다 찍고 콜라주에서 본다).
  Future<CaptureResult?> capture({bool review = true}) async {
    if (state.status != CameraStatus.ready || state.capturing || state.recording != null) {
      return null;
    }
    state = state.copyWith(capturing: true);
    try {
      final f = state.filter;
      final layer = state.layerAt(state.index);
      final amount = layer.intensity;
      final engine = _engine;
      final live = switch (engine) {
        final LiveCameraView v when v.liveLook != null => v,
        _ => null,
      };
      // 찍는 순간의 얼굴·효과 (파일을 만드는 동안 폰을 내리면 얼굴이 사라진다 → PRO 효과가 든 사진이 무료로 저장됐다).
      final worn = state.faces.isEmpty ? null : state.faceEffect;
      var r = await engine.capture();
      if (!ref.mounted) {
        _drop(r);
        return null;
      }
      // 셔터음 안내는 소리 나는 사진을 처음 찍을 때까지만 (ADR 0073).
      if (!r.silent && !ref.read(appSettingsProvider).shutterHintSeen) {
        ref.read(appSettingsProvider.notifier).update((s) => s.copyWith(shutterHintSeen: true));
      }
      // 엔진이 어떤 필터를 입혔는지 모르면(원본을 못 남기는 엔진) 찍는 순간의 카메라 필터로 채운다 →
      // 저장 판정(PRO 필터)이 빠지지 않게.
      if (r.filterId == null && f != null && amount > 0) {
        r = CaptureResult(
          path: r.path,
          width: r.width,
          height: r.height,
          lens: r.lens,
          silent: r.silent,
          rawPath: r.rawPath,
          filterId: f.id,
          filterAmount: amount,
          ops: layer.ops,
        );
      }
      _analytics.cameraCapture(
        captureMode: r.silent ? EvCaptureMode.silent : EvCaptureMode.highQuality,
        lens: EvCameraCaptureLens.values.byName(r.lens.name),
        // 설정 스위치가 아니라 실제로 엔진에 건 보정이 있었나 (막대가 다 0 이면 켜져 있어도 보정 없음).
        beautyOn: _beautyApplied,
        filterId: state.slot.trackId,
      );
      if (!review) {
        state = state.copyWith(capturing: false);
        return r;
      }
      // 실시간 엔진은 무엇을 그려 넣었는지 안다.
      final fx = live == null ? worn : live.drawnFaceEffect;
      _cover(on: true);
      state = state.copyWith(capturing: false, lastCapture: () => r, capturedFaceEffect: () => fx);
      return r;
    } on Object catch (e) {
      // 저장기 둘을 같이 돌려서 오류가 묶여 올 때도 있다 → 무엇이든 셔터는 되살린다.
      if (!ref.mounted) return null;
      state = state.copyWith(
        capturing: false,
        error: () => e is EngineException ? e.code : EngineErrorCode.unknown,
      );
      return null;
    }
  }

  // ---- 동영상 (ADR 0048) ----

  Timer? _keepTimer;
  Timer? _limitTimer;

  /// [videoKeepFrom] 을 넘겼나. 그 전에 손을 떼면 동영상이 아니라 사진으로 본다.
  bool _longEnough = false;
  final Stopwatch _since = Stopwatch();
  Future<void>? _finishing;

  /// 이보다 짧으면 사진. 눌렀다 바로 뗀 사람은 사진을 찍으려던 것이다.
  static const videoKeepFrom = Duration(seconds: 1);

  /// 이 엔진이 동영상을 찍을 수 있나 (셔터 꾹 누르기·안내를 보일지).
  bool get canRecord => switch (_engine) {
    final VideoCameraEngine v => v.canRecord,
    _ => false,
  };

  /// 최대 길이 (다 차면 저절로 끝난다).
  Duration get videoLimit =>
      Duration(seconds: ref.read(remoteConfigProvider).videoMaxSeconds.clamp(3, 600));

  /// 찍기 시작. 못 시작했으면 false.
  Future<bool> startVideo({required bool sound}) async {
    if (state.status != CameraStatus.ready ||
        state.capturing ||
        state.recording != null ||
        state.lastCapture != null ||
        state.lastVideo != null ||
        _finishing != null ||
        !canRecord) {
      return false;
    }
    _longEnough = false;
    _since
      ..reset()
      ..start();
    state = state.copyWith(
      recording: () => Recording(sound: sound),
      error: () => null,
    );
    _keepTimer = Timer(videoKeepFrom, () => _longEnough = true);
    _limitTimer = Timer(videoLimit, () => unawaited(finishVideo()));
    try {
      await (_engine as VideoCameraEngine).startVideo();
      return true;
    } on EngineException catch (e) {
      _stopTimers();
      state = state.copyWith(recording: () => null, error: () => e.code);
      return false;
    }
  }

  void _stopTimers() {
    _keepTimer?.cancel();
    _limitTimer?.cancel();
  }

  /// 손을 떼도 계속 찍는다.
  void lockVideo() {
    final r = state.recording;
    if (r == null || r.locked) return;
    state = state.copyWith(recording: () => Recording(locked: true, sound: r.sound));
  }

  /// 그만 찍는다 (손 떼기·다시 누르기·시간 다 참·앱이 뒤로 감 — 겹쳐 불려도 한 번만).
  Future<void> finishVideo() => _finishing ??= _finishOnce().whenComplete(() => _finishing = null);

  Future<void> _finishOnce() async {
    final r = state.recording;
    if (r == null || r.loop) return;
    _stopTimers();
    final keep = _longEnough;
    final started = _since;
    try {
      final shot = await (_engine as VideoCameraEngine).stopVideo();
      if (!keep) {
        // 너무 짧다 → 동영상은 버리고 사진 한 장.
        unawaited(File(shot.path).delete().then((_) {}, onError: (Object _) {}));
        state = state.copyWith(recording: () => null);
        await capture();
        return;
      }
      _analytics.cameraVideo(
        lens: EvCameraVideoLens.values.byName(shot.lens.name),
        seconds: started.elapsed.inSeconds,
        sound: shot.hasSound,
        locked: r.locked,
        loop: false,
        filterId: state.slot.trackId,
      );
      _cover(on: true);
      state = state.copyWith(recording: () => null, lastVideo: () => shot);
    } on EngineException catch (e) {
      state = state.copyWith(recording: () => null, error: () => e.code);
    }
  }

  /// 이 엔진이 왔다갔다를 찍을 수 있나.
  bool get canLoop => switch (_engine) {
    final LoopCameraEngine v => v.canLoop,
    _ => false,
  };

  /// 셔터에서 손을 뗐다 → 그만 모으고 묶는다.
  void endLoop() {
    if (_engine case final LoopCameraEngine v) v.endLoop();
  }

  /// 왔다갔다: [most] 까지(또는 [endLoop] 까지) 모아 앞뒤로 도는 영상으로 만들고 동영상 확인 화면을 띄운다 (ADR 0063).
  /// 못 찍으면 false.
  Future<bool> shootLoop({Duration most = loopTake}) async {
    if (state.status != CameraStatus.ready ||
        state.capturing ||
        state.recording != null ||
        state.lastCapture != null ||
        state.lastVideo != null ||
        !canLoop) {
      return false;
    }
    state = state.copyWith(
      recording: () => Recording(loop: true, most: most),
      error: () => null,
    );
    void idle() => state = state.copyWith(recording: () => null, capturing: false);
    try {
      final shot = await (_engine as LoopCameraEngine).takeLoop(
        most: most,
        // 다 모았다: 고리를 내리고 묶는 동안 화면을 살짝 어둡게.
        onTaken: () {
          if (ref.mounted) state = state.copyWith(recording: () => null, capturing: true);
        },
      );
      if (!ref.mounted) return false;
      _analytics.cameraVideo(
        lens: EvCameraVideoLens.values.byName(shot.lens.name),
        seconds: 1,
        sound: false,
        locked: false,
        loop: true,
        filterId: state.slot.trackId,
      );
      idle();
      _cover(on: true);
      state = state.copyWith(lastVideo: () => shot);
      return true;
    } on EngineException {
      if (ref.mounted) idle();
      return false;
    }
  }

  /// 네컷은 저장한 파일을 콜라주가 쓴다 → 찍기 전에 막는다: 무료로 못 내보내는 얼굴 효과가 켜져 있나.
  bool get lookNeedsPro =>
      state.faceEffect?.tier == ToolTier.pro && !ref.read(entitlementsProvider).isPro;

  /// 확인 화면을 닫는다. 구운 파일·원본 파일도 지운다 (저장한 것은 앨범에 따로 있다).
  void clearVideo() {
    final shot = state.lastVideo;
    if (shot == null) return;
    state = state.copyWith(lastVideo: () => null);
    _cover(on: false);
    for (final path in [shot.path, ?_baked?.path]) {
      unawaited(File(path).delete().then((_) {}, onError: (Object _) {}));
    }
    _baked = null;
  }

  /// 마지막으로 구운 것 (저장한 뒤 공유하면 다시 굽지 않는다).
  ({String path, VideoShot shot, bool sound, int width, int height})? _baked;

  /// 확인 화면 [저장]·[공유]. 사진 저장과 같은 판정 → 굽기 → 보관함 순서.
  Future<SaveOutcome> saveVideo({
    required Size file,
    required Duration length,
    required bool toLibrary,
    required bool sound,
    required String album,
    void Function(double value)? onProgress,
  }) async {
    final shot = state.lastVideo;
    if (shot == null) return const SaveFailed(EngineErrorCode.decode);
    final rights = ref.read(entitlementsProvider);
    // PRO 얼굴 효과는 빼면 다른 영상이 된다 → 사진과 같은 규칙 (PRO 로만).
    if (shot.faceEffect?.tier == ToolTier.pro && !rights.isPro) {
      return const SaveNeedsPro({proFaceEffectLock}, canSaveWithout: false);
    }
    final plan = capturePlan(shot.layer, beauty: shot.beauty);
    final decision = ref.read(paywallGateProvider).export(plan, rights);
    final watch = Stopwatch()..start();
    void log(EvEnding ending) => _analytics.cameraVideoSave(
      seconds: length.inSeconds,
      waitMs: watch.elapsedMilliseconds,
      ending: ending,
    );
    try {
      var baked = _baked;
      if (baked == null || !identical(baked.shot, shot) || baked.sound != sound) {
        final dirs = await ref.read(appDirsProvider.future);
        final out =
            '${(await dirs.exports).path}/video_${DateTime.now().microsecondsSinceEpoch}.mp4';
        final made = await ref
            .read(videoRendererProvider)
            .render(
              await videoJobOf(
                shot,
                file: file,
                length: length,
                outPath: out,
                sound: sound && shot.hasSound,
                watermark: decision.watermark,
              ),
              onProgress: onProgress,
            );
        _baked = baked = (
          path: made.path,
          shot: shot,
          sound: sound,
          width: made.width,
          height: made.height,
        );
      }
      final result = ExportResult(
        path: baked.path,
        width: baked.width,
        height: baked.height,
        renderHash: plan.hash,
      );
      final saved = toLibrary && await _toLibrary(baked.path, album);
      log(toLibrary ? (saved ? EvEnding.saved : EvEnding.failed) : EvEnding.shared);
      return SaveDone(result, inLibrary: saved);
    } on EngineException catch (e) {
      log(e.code == EngineErrorCode.cancelled ? EvEnding.cancelled : EvEnding.failed);
      return SaveFailed(e.code);
    }
  }

  Future<void> cancelVideoSave() =>
      ref.read(videoRendererProvider).cancel().catchError((Object _) {});

  /// 두 손가락 확대. 1 ~ 렌즈 최대 배율로 자른다. 엔진이 확대를 못 하면(최대 1배) 아무것도 안 한다.
  Future<void> setZoom(double ratio) async {
    if (state.status != CameraStatus.ready) return;
    final z = ratio.clamp(1.0, state.maxZoom);
    if (z == _zoom) return;
    _zoom = z;
    // 화면에는 소수 한 자리까지만 보인다 → 그 글자가 바뀔 때만 화면을 다시 짓는다 (손가락을 움직일 때마다가 아니라).
    if (z == 1 || z.toStringAsFixed(1) != state.zoom.toStringAsFixed(1) || state.zoom == 1) {
      state = state.copyWith(zoom: z);
    }
    await _engine.setZoom(z).catchError((Object _) {});
  }

  /// 지금 진짜 배율 ([CameraViewState.zoom] 은 화면에 보이는 만큼만 바뀐다).
  double get zoom => _zoom;
  double _zoom = 1;

  /// 셔터에 손이 닿았다 → 프레임을 미리 받아 둔다.
  void readyToShoot() {
    if (state.status != CameraStatus.ready) return;
    if (_engine case final LiveCameraView v when v.liveLook != null) v.readyToShoot();
  }

  /// 탭한 곳에 초점. [x]·[y] 는 프리뷰 기준 0~1.
  Future<void> focusAt(double x, double y) async {
    if (state.status != CameraStatus.ready) return;
    await _engine.setFocusPoint(x.clamp(0.0, 1.0), y.clamp(0.0, 1.0)).catchError((Object _) {});
  }

  /// 확인 화면이 미리보기를 가렸다·걷혔다.
  void _cover({required bool on}) {
    if (_engine case final LiveCameraView v) v.setCovered(covered: on);
  }

  /// 확인 화면을 닫는다. 찍은 파일도 지운다 (저장한 것은 앨범에 따로 있다). [keep] = 아직 쓰는 파일 (편집기가 연다·저장 중이다).
  void clearCapture({Set<String?> keep = const {}}) {
    final shot = state.lastCapture;
    state = state.copyWith(lastCapture: () => null, capturedFaceEffect: () => null);
    _cover(on: false);
    if (shot != null) _drop(shot, keep: keep);
  }

  static void _drop(CaptureResult shot, {Set<String?> keep = const {}}) {
    for (final path in {shot.path, ?shot.rawPath}.difference(keep)) {
      unawaited(File(path).delete().then((_) {}, onError: (Object _) {}));
    }
  }

  /// 확인 화면 [저장]. 편집기 저장과 같은 판정(PaywallGate.export)·같은 저장기·같은 보관함 순서.
  /// 입히기 전 사진([CaptureResult.rawPath])이 있으면 그 위에 필터를 다시 입혀 저장한다.
  Future<SaveOutcome> saveCapture({
    required bool toLibrary,
    required String album,
    int turns = 0,
  }) async {
    final shot = state.lastCapture;
    if (shot == null) return const SaveFailed(EngineErrorCode.decode);
    // PRO 얼굴 효과는 사진에 같이 그려져 뺄 수 없다 → PRO 로만 저장 (무료 효과로 다시 찍을 수 있다).
    final fx = state.capturedFaceEffect;
    if (fx != null && fx.tier == ToolTier.pro && !ref.read(entitlementsProvider).isPro) {
      return const SaveNeedsPro({proFaceEffectLock}, canSaveWithout: false);
    }
    final raw = shot.rawPath;
    final id = shot.filterId;
    // 원본이 있으면 그 필터를 원본 위에 다시 입혀 저장(미리보기와 같은 계산).
    final plan = RenderPlan.build(
      _captureStack(turns: turns, filterId: id, amount: shot.filterAmount, ops: shot.ops),
    );
    final decision = ref.read(paywallGateProvider).export(plan, ref.read(entitlementsProvider));
    final source = raw != null && id != null ? raw : shot.path;
    try {
      final dirs = await ref.read(appDirsProvider.future);
      final out =
          '${(await dirs.exports).path}/camera_${DateTime.now().microsecondsSinceEpoch}.jpg';
      final settings = ref.read(appSettingsProvider);
      final result = await ref
          .read(renderEngineProvider)
          .export(
            ExportRequest(
              sourcePath: source,
              // 이미 필터가 들어간 사진(원본 없음)엔 다시 입히지 않는다. 돌린 방향은 어느 쪽이든 넣는다.
              plan: source == shot.path ? RenderPlan.build(_captureStack(turns: turns)) : plan,
              outPath: out,
              maxLongEdge: decision.maxLongEdge ?? 0,
              watermark: decision.watermark,
              keepLocation: settings.keepLocation,
              retouchedLabel: settings.retouchedLabel,
            ),
          );
      // 보관함에 못 넣었으면(권한 없음·실패) '저장했어요'를 띄우지 않게 inLibrary false.
      return SaveDone(result, inLibrary: toLibrary && await _toLibrary(result.path, album));
    } on EngineException catch (e) {
      return SaveFailed(e.code);
    }
  }

  /// 찍은 사진 저장 계획: 확인 화면에서 돌린 방향(편집기로 넘길 때와 같은 회전 한 줄) + 필터·카메라 묶음.
  static EditStack _captureStack({
    required int turns,
    String? filterId,
    int amount = 0,
    Map<String, Map<String, Object>> ops = const {},
  }) {
    var stack = EditStack.empty;
    final q = turns % 4;
    if (q != 0) {
      stack = stack.apply(
        EditOp(
          id: 'cam.rotate',
          type: 'edit.rotate',
          params: {'angle': q * 90, 'flipH': false, 'flipV': false},
          createdAt: DateTime.utc(2026),
        ),
      );
    }
    if (filterId != null) {
      for (final op in lookOps(filterId, amount, ops, at: DateTime.utc(2026))) {
        stack = stack.apply(op);
      }
    }
    return stack;
  }

  Future<bool> _toLibrary(String path, String album) async {
    try {
      await ref.read(mediaLibraryProvider).save(path, album: album);
      return true;
    } on EngineException {
      return false;
    }
  }

  /// 비율을 바꾼다. 실시간 엔진은 찍을 때 자르니 그대로 두고(깜빡임 없음), 네이티브 엔진은 세션을
  /// 다시 연다 (센서 출력 크기가 바뀐다).
  Future<void> setAspectRatio(double ratio) async {
    if (ratio == state.aspectRatio) return;
    final wasReady = state.status == CameraStatus.ready;
    state = state.copyWith(aspectRatio: ratio);
    if (!wasReady) return;
    if (_engine case final LiveCameraView v when v.setAspectRatio(ratio)) return;
    await _engine.close().catchError((Object _) {});
    await open();
  }

  /// 소리 끔 (ADR 0073): 켜면 셔터음 없이 장면을 저장(사진이 작다), 끄면 기기 사진(가장 큰 화소, 셔터음이 날 수 있다).
  Future<void> setQuiet({required bool quiet}) async {
    final settings = ref.read(appSettingsProvider);
    if (settings.quietCapture == quiet) return;
    ref.read(appSettingsProvider.notifier).update((s) => s.copyWith(quietCapture: quiet));
    if (state.status != CameraStatus.ready) return;
    if (_engine case final LiveCameraView v when v.setSilent(silent: quiet)) return;
    await _engine.close().catchError((Object _) {});
    await open();
  }

  Future<void> setBeautyOn({required bool on}) async {
    ref.read(appSettingsProvider.notifier).update((s) => s.copyWith(beautyOn: on));
    await _pushBeauty();
  }

  /// 카메라 보정 판에서 막대 하나로 고치는 값 (도구마다 하나). 피부톤은 밝기.
  static const _mainParam = {'skin.tone': 'brightness'};

  static ParamDef? mainParam(ToolDef t) {
    final want = _mainParam[t.id];
    for (final p in t.params) {
      if (p.type != ParamType.int) continue;
      if (want == null || p.name == want) return p;
    }
    return null;
  }

  /// 카메라 보정 판에 보일 도구: 이 기기 등급([tier])에서 실시간으로 그릴 수 있는 무료 피부·얼굴형 도구.
  /// 만 14세 미만에게 숨기는 도구는 뺀다.
  List<ToolDef> cameraBeautyTools(QualityTier tier) {
    final policy = ref.read(policyContextProvider);
    return [
      for (final t in ref.read(toolRegistryProvider).all)
        if ((t.category == ToolCategory.beauty || t.category == ToolCategory.reshape) &&
            t.cameraTier != null &&
            tier.allows(t.cameraTier!) &&
            t.tier == ToolTier.free &&
            !t.macro &&
            !(policy.isUnder14 && t.minorHidden) &&
            mainParam(t) != null &&
            _engineDraws(t))
          t,
    ];
  }

  /// 지금 엔진이 그 도구를 미리보기에 그릴 수 있나. 실시간 카메라 엔진(네이티브 엔진이 없는 빌드)은 피부 단계만.
  bool _engineDraws(ToolDef t) {
    final live = switch (_engine) {
      final LiveCameraView v => v.liveLook,
      _ => null,
    };
    return live == null ||
        (LiveCameraEngine.drawsTool(t) && (t.id != eyeTool || live.canDrawFaces));
  }

  /// 이 기기의 카메라 보정 등급 (모르면 q1).
  QualityTier get cameraTier => ref.read(cameraTierProvider).value ?? QualityTier.q1;

  /// 도구의 카메라 보정 값: 사람이 정한 값 → 켜 둔 얼굴 효과가 같이 켜는 값 → 도구 기본값.
  int cameraBeautyValue(ToolDef t) =>
      ref.read(appSettingsProvider).cameraBeauty[t.id] ?? cameraBeautyDefault(t);

  /// 손대지 않았을 때 값. 얼굴 효과는 피부 매끈·눈 크기를 조금 같이 켠다 (값은 `design/effects`, ADR 0064) —
  /// 몰래 하지 않고 막대에 그대로 보여서, 싫으면 여기서 내리면 된다.
  int cameraBeautyDefault(ToolDef t) {
    final worn = _wornRecipe;
    final given = switch (t.id) {
      'skin.smooth' => worn?.skin?.$1,
      eyeTool => worn?.eyes,
      _ => null,
    };
    return given ?? (mainParam(t)!.defaultValue as int? ?? 0);
  }

  FxRecipe? get _wornRecipe => switch (state.faceEffect) {
    final e? => faceFxOf(e)?.recipe,
    _ => null,
  };

  Future<void> setCameraBeauty(String toolId, int value) async {
    ref
        .read(appSettingsProvider.notifier)
        .update(
          (s) => s.copyWith(cameraBeauty: {...s.cameraBeauty, toolId: value}, beautyOn: true),
        );
    await _pushBeauty();
  }

  /// 카메라 보정 값을 도구 기본값으로.
  Future<void> resetCameraBeauty() async {
    ref.read(appSettingsProvider.notifier).update((s) => s.copyWith(cameraBeauty: const {}));
    await _pushBeauty();
  }

  /// 카메라 실시간 보정: 이 기기 등급에서 그릴 수 있는 도구를 저장한 값으로 건다 (0 은 뺀다).
  /// 끄면 빈 계획을 보내 필터만 남긴다. 얼굴형은 엔진이 얼굴을 찾아 그린다 (설계서 15.1).
  Future<void> _pushBeauty() async {
    if (state.status != CameraStatus.ready) return;
    final on = ref.read(appSettingsProvider).beautyOn;
    final registry = ref.read(toolRegistryProvider);
    var stack = EditStack.empty;
    if (on) {
      final now = DateTime.now();
      final saved = ref.read(appSettingsProvider).cameraBeauty;
      for (final t in cameraBeautyTools(cameraTier)) {
        final p = mainParam(t)!;
        final v = cameraBeautyValue(t);
        if (v == 0) continue;
        // 효과가 준 매끈이면 살결 살리는 정도도 효과 것으로.
        final texture = t.id == 'skin.smooth' && !saved.containsKey(t.id)
            ? _wornRecipe?.skin?.$2
            : null;
        stack = stack.apply(
          EditOp(
            id: 'cam.${t.id}',
            type: t.id,
            params: {...t.defaults, p.name: v, 'texture': ?texture},
            createdAt: now,
          ),
        );
      }
    }
    final plan = RenderPlan.build(
      stack,
      registry: registry,
      policy: ref.read(policyContextProvider),
    );
    _beautyApplied = plan.steps.isNotEmpty;
    await _engine.setBeautyPlan(plan).catchError((Object _) {});
  }

  /// 마지막으로 엔진에 건 보정 계획에 단계가 있었나 (촬영 분석의 beautyOn).
  bool _beautyApplied = false;

  Future<void> _pushFilter() async {
    if (state.status != CameraStatus.ready) return;
    await _engine.setFilter(state.layerAt(state.index)).catchError((Object _) {});
  }

  void _onEvent(EngineEvent e) {
    switch (e) {
      case FacesDetected(:final faces):
        // 얼굴은 1초에 서른 번까지 온다. 화면이 보는 건 얼굴이 있나·안경을 썼나뿐이라 그게 바뀔 때만 알린다
        // (자리는 미리보기가 LiveLook.faces 로 따로 받는다).
        final glasses = faces.any((f) => f.wearsGlasses);
        if (faces.isEmpty == state.faces.isEmpty && glasses == state.anyFaceWearsGlasses) return;
        state = state.copyWith(faces: faces);
        // 실제 안경을 쓴 얼굴에는 가상 안경을 겹치지 않는다 (설계서 19.9).
        if (state.faceEffect?.isGlasses ?? false) {
          if (state.anyFaceWearsGlasses) {
            // 직접 만든 효과면 안경 조각만 뺀다.
            final rest = state.faceEffect!.mix?.put(MixSlot.glasses, null);
            unawaited(
              setFaceEffect(rest == null ? null : ref.read(faceEffectCatalogProvider).ofMix(rest)),
            );
          }
        }
      case ThermalChanged(:final level):
        if (level != state.thermalLevel) {
          _analytics.thermalState(level: EvLevel.values[level.clamp(0, EvLevel.values.length - 1)]);
        }
        state = state.copyWith(thermalLevel: level);
        // 위험할 만큼 뜨거우면 거기까지 찍고 끝낸다 (폰이 스스로 꺼지면 다 잃는다).
        if (level >= 3 && state.recording != null) unawaited(finishVideo());
      case EngineFault(:final code):
        state = state.copyWith(status: CameraStatus.failed, error: () => code);
    }
  }
}

final NotifierProvider<CameraController, CameraViewState> cameraControllerProvider =
    NotifierProvider.autoDispose<CameraController, CameraViewState>(CameraController.new);
