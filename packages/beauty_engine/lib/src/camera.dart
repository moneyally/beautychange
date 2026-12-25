import 'dart:async';
import 'dart:convert';

import 'package:beauty_engine/src/engine_error.dart';
import 'package:beauty_engine/src/gen/engine_api.g.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 카메라를 열 때의 설정 (설계서 4장).
@immutable
class CameraConfig {
  const new({
    required this.lens,
    this.aspectRatio = 3 / 4,
    this.mirrorFront = true,
    this.silent = true,
    this.targetFps = 30,
  });

  final CameraLens lens;

  /// 가로 ÷ 세로.
  final double aspectRatio;

  /// 전면 결과를 보이는 그대로(거울) 저장한다.
  final bool mirrorFront;

  /// true 면 프리뷰 프레임을 저장해 셔터음이 없다 (설계서 4.3).
  final bool silent;
  final int targetFps;
}

@immutable
class CameraSession {
  const new({
    required this.textureId,
    required this.width,
    required this.height,
    required this.lens,
    required this.hasFlash,
    this.maxZoom = 1,
  });

  final int textureId;
  final int width;
  final int height;
  final CameraLens lens;
  final bool hasFlash;

  /// 최대 확대 배율 (1 = 확대 없음).
  final double maxZoom;

  double get aspectRatio => height == 0 ? 3 / 4 : width / height;
}

/// 프리뷰에 거는 필터 한 장. [FilterDef] 와 강도로 만든다.
@immutable
class FilterLayer {
  const new({
    required this.lutAsset,
    required this.intensity,
    required this.skinProtect,
    this.effects = const {},
    this.sparkleStyle,
    this.sparkleSource,
    this.ops = const {},
  });

  /// 카메라 묶음 한 벌 (ADR 0045): 필터 한 장 + 나머지 도구 값 그대로.
  factory camera(
    CameraDef camera,
    FilterDef filter,
    CameraLens lens, {
    int strength = 50,
    int grain = 50,
  }) {
    final values = camera.values(strength: strength, grain: grain);
    return FilterLayer(
      lutAsset: filter.lutAsset(lens),
      intensity: values['filter.lut']!['amount']! as int,
      skinProtect: filter.skinProtect,
      effects: filter.effects,
      sparkleStyle: filter.sparkleStyle,
      sparkleSource: filter.sparkleSource,
      ops: {...values}..remove('filter.lut'),
    );
  }

  factory of(FilterDef? filter, CameraLens lens, int intensity) => filter == null
      ? original
      : FilterLayer(
          lutAsset: filter.lutAsset(lens),
          intensity: intensity,
          skinProtect: filter.skinProtect,
          effects: filter.effects,
          sparkleStyle: filter.sparkleStyle,
          sparkleSource: filter.sparkleSource,
        );

  static const original = FilterLayer(lutAsset: null, intensity: 0, skinProtect: 0);

  final String? lutAsset;
  final int intensity;
  final int skinProtect;
  final Map<String, int> effects;
  final String? sparkleStyle;
  final String? sparkleSource;

  /// 필터 말고 같이 거는 도구 값 (도구 id → 값). 편집 기록에 그대로 한 줄씩 들어간다.
  final Map<String, Map<String, Object>> ops;

  String get effectsJson =>
      jsonEncode({...effects, 'sparkle_style': ?sparkleStyle, 'sparkle_source': ?sparkleSource});
}

@immutable
class CaptureResult {
  const new({
    required this.path,
    required this.width,
    required this.height,
    required this.lens,
    required this.silent,
    this.rawPath,
    this.filterId,
    this.filterAmount = 0,
    this.ops = const {},
  });

  /// 필터·효과까지 입힌 사진.
  final String path;
  final int width;
  final int height;
  final CameraLens lens;
  final bool silent;

  /// 필터를 입히기 전 사진 (같은 방향·거울·비율). 엔진이 남길 수 있을 때만.
  /// 있으면 편집기는 이 사진 + 필터 한 줄로 열고, 저장 때 PRO 필터를 뺄 수 있다 (ADR 0019 보탬, 오너 2026-12-22).
  final String? rawPath;

  /// [path] 에 입힌 필터 id 와 강도 (0~100, 편집기 filter.lut amount 와 같은 단위). 필터 없이 찍었으면 null.
  /// 엔진이 모르면 null — 앱이 찍는 순간의 카메라 상태로 채운다.
  final String? filterId;
  final int filterAmount;

  /// 필터 말고 같이 입힌 도구 값 (카메라 묶음). 편집기·저장이 필터 뒤에 이어 넣는다.
  final Map<String, Map<String, Object>> ops;
}

@immutable
class FaceBox {
  const new({
    required this.trackId,
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
    required this.wearsGlasses,
  });

  final int trackId;
  final double left;
  final double top;
  final double right;
  final double bottom;
  final bool wearsGlasses;

  double get area => (right - left) * (bottom - top);
}

sealed class EngineEvent {
  const new();
}

class FacesDetected extends EngineEvent {
  const new(this.faces);
  final List<FaceBox> faces;
}

/// 0 정상 ~ 3 위험.
class ThermalChanged extends EngineEvent {
  const new(this.level);
  final int level;
}

class EngineFault extends EngineEvent {
  const new(this.code);
  final EngineErrorCode code;
}

abstract interface class CameraEngine {
  Future<CameraSession> open(CameraConfig config);
  Future<CameraSession> switchLens(CameraLens lens);

  /// 스와이프 중에는 [right] 와 [split] (0~1, 화면 가로 기준 경계)을 함께 준다.
  Future<void> setFilter(FilterLayer left, {FilterLayer? right, double split = 1});

  /// 카메라 실시간 단계만 담은 계획.
  Future<void> setBeautyPlan(RenderPlan plan);
  Future<void> setFaceEffect(FaceEffectDef? effect, {int? glitter});
  Future<CaptureResult> capture();

  /// 1 ~ [CameraSession.maxZoom].
  Future<void> setZoom(double ratio);

  /// 프리뷰 기준 0~1 좌표에 초점·밝기를 맞춘다.
  Future<void> setFocusPoint(double x, double y);

  Future<void> close();
  Stream<EngineEvent> get events;
}

class PigeonCameraEngine implements CameraEngine {
  new([CameraHostApi? api]) : _api = api ?? CameraHostApi();

  final CameraHostApi _api;
  CameraConfig? _config;

  @override
  Future<CameraSession> open(CameraConfig config) => guardEngine(() async {
    _config = config;
    return _session(
      await _api.open(
        CameraConfigMsg(
          lens: _lens(config.lens),
          aspectRatio: config.aspectRatio,
          mirrorFront: config.mirrorFront,
          captureMode: config.silent ? CaptureModeMsg.silentFrame : CaptureModeMsg.platformPhoto,
          targetFps: config.targetFps,
        ),
      ),
    );
  });

  @override
  Future<CameraSession> switchLens(CameraLens lens) =>
      guardEngine(() async => _session(await _api.switchLens(_lens(lens))));

  @override
  Future<void> setFilter(FilterLayer left, {FilterLayer? right, double split = 1}) => guardEngine(
    () => _api.setFilter(
      FilterBlendMsg(left: _slot(left), right: right == null ? null : _slot(right), split: split),
    ),
  );

  @override
  Future<void> setBeautyPlan(RenderPlan plan) =>
      guardEngine(() => _api.setBeautyPlan(jsonEncode(plan.toEngineJson())));

  @override
  Future<void> setFaceEffect(FaceEffectDef? effect, {int? glitter}) =>
      guardEngine(() => _api.setFaceEffect(effect?.id, glitter ?? effect?.glitter ?? 0));

  @override
  Future<CaptureResult> capture() => guardEngine(() async {
    final r = await _api.capture();
    return CaptureResult(
      path: r.path,
      width: r.width,
      height: r.height,
      lens: r.lens == LensMsg.front ? CameraLens.front : CameraLens.rear,
      silent: r.captureMode == CaptureModeMsg.silentFrame,
    );
  });

  @override
  Future<void> setZoom(double ratio) => guardEngine(() => _api.setZoom(ratio));

  @override
  Future<void> setFocusPoint(double x, double y) => guardEngine(() => _api.setFocusPoint(x, y));

  @override
  Future<void> close() => guardEngine(_api.close);

  @override
  Stream<EngineEvent> get events => _api.events().transform(
    StreamTransformer<EngineEventMsg, EngineEvent>.fromHandlers(
      handleData: (m, sink) => sink.add(_event(m)),
      handleError: (e, st, sink) =>
          sink.addError(e is PlatformException ? EngineException.from(e) : e, st),
    ),
  );

  CameraConfig? get config => _config;

  static LensMsg _lens(CameraLens l) => l == CameraLens.front ? LensMsg.front : LensMsg.rear;

  static CameraSession _session(CameraSessionMsg m) => CameraSession(
    textureId: m.textureId,
    width: m.width,
    height: m.height,
    lens: m.lens == LensMsg.front ? CameraLens.front : CameraLens.rear,
    hasFlash: m.hasFlash,
    maxZoom: m.maxZoom < 1 ? 1 : m.maxZoom,
  );

  static FilterSlotMsg _slot(FilterLayer l) => FilterSlotMsg(
    lutAsset: l.lutAsset,
    intensity: l.intensity,
    skinProtect: l.skinProtect,
    effectsJson: l.effectsJson,
  );

  static EngineEvent _event(EngineEventMsg m) => switch (m) {
    FacesEventMsg(:final faces) => FacesDetected([
      for (final f in faces)
        FaceBox(
          trackId: f.trackId,
          left: f.left,
          top: f.top,
          right: f.right,
          bottom: f.bottom,
          wearsGlasses: f.wearsGlasses,
        ),
    ]),
    ThermalEventMsg(:final level) => ThermalChanged(level),
    ErrorEventMsg(:final code) => EngineFault(EngineErrorCode.fromWire(code)),
  };
}
