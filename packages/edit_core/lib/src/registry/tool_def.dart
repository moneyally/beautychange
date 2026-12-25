import 'package:edit_core/src/color/curve.dart';
import 'package:edit_core/src/decor/decor.dart';
import 'package:edit_core/src/gen/tools.g.dart';
import 'package:edit_core/src/geometry/crop.dart';
import 'package:edit_core/src/geometry/turn.dart';
import 'package:meta/meta.dart';

export 'package:edit_core/src/gen/tools.g.dart' show RenderStage, ToolCategory;

/// 도구를 그리는 엔진. cloud 는 서버 AI 작업이다.
enum EngineKind { gpu, warp, mask, cloud }

/// 이용 등급. credit 은 실행마다 크레딧을 쓴다.
enum ToolTier { free, pro, credit }

/// 도구가 작용하는 대상.
enum ToolScope { image, face, body, region, layer }

/// 설계서 1.4 출시 범위.
enum ReleaseScope { must, should, later }

/// 실시간 카메라 품질 단계 (설계서 15.1). 숫자가 클수록 고사양.
enum QualityTier {
  q1,
  q2,
  q3;

  bool allows(QualityTier required) => index >= required.index;
}

enum ParamType {
  int,
  bool,
  enumeration,
  color,
  asset,
  strokes,
  rect,
  text,
  curve,
  hsl8,
  angle,
  layers,
}

/// 도구 파라미터 정의. 값 검사는 [normalize] 한 곳에서만 한다.
@immutable
class ParamDef {
  const new({
    required this.name,
    required this.type,
    this.min,
    this.max,
    this.defaultValue,
    this.values = const [],
    this.assetKind,
  });

  final String name;
  final ParamType type;
  final int? min;
  final int? max;
  final Object? defaultValue;
  final List<String> values;
  final String? assetKind;

  /// 슬라이더 양방향 여부 (-50~50).
  bool get isBipolar => type == ParamType.int && (min ?? 0) < 0;

  /// 값을 정의에 맞춘다. 맞출 수 없으면 기본값, 기본값도 없으면 null.
  Object? normalize(Object? value) {
    switch (type) {
      case ParamType.int:
        final v = value is num ? value.round() : defaultValue as int?;
        if (v == null) return null;
        final lo = min ?? v;
        final hi = max ?? v;
        return v.clamp(lo, hi);
      case ParamType.angle:
        final v = value is num ? value : defaultValue as num?;
        return v == null ? null : cleanAngle(v);
      case ParamType.bool:
        return value is bool ? value : defaultValue;
      case ParamType.enumeration:
        return value is String && values.contains(value) ? value : defaultValue;
      case ParamType.color:
        final ok = value is String && _hexColor.hasMatch(value);
        return ok ? value.toUpperCase() : defaultValue;
      case ParamType.asset:
      case ParamType.text:
        return value is String ? value : defaultValue;
      case ParamType.rect:
        // {x, y, w, h} 0~1 — 그림 안으로·최소 크기·소수 넷째 자리 (geometry/crop.dart).
        return CropRect.tryParse(value)?.toJson() ?? defaultValue;
      case ParamType.curve:
        return ToneCurve.normalize(value);
      case ParamType.hsl8:
        return Hsl8.normalize(value);
      case ParamType.strokes:
        return value ?? defaultValue;
      case ParamType.layers:
        return DecorLayer.normalize(value);
    }
  }

  static final _hexColor = RegExp(r'^#[0-9A-Fa-f]{6}$');
}

/// 편집 도구 정의. 원본은 ssot/tools.yaml, 이 클래스의 인스턴스는 생성 코드가 만든다.
@immutable
class ToolDef {
  const new({
    required this.id,
    required this.category,
    required this.stage,
    required this.sub,
    required this.engine,
    required this.tier,
    required this.scope,
    required this.accumulate,
    required this.presetable,
    required this.minorHidden,
    required this.macro,
    required this.release,
    required this.label,
    required this.params,
    this.part,
    this.cameraTier,
    this.credits = 0,
  });

  final String id;
  final ToolCategory category;

  /// 묶음 안 작은 탭 (얼굴형: 얼굴·눈·코·입·눈썹). null 이면 나누지 않는다.
  final ToolPart? part;
  final RenderStage stage;
  final int sub;
  final EngineKind engine;
  final ToolTier tier;
  final ToolScope scope;
  final bool accumulate;
  final bool presetable;
  final bool minorHidden;

  /// 분석 결과로 다른 도구의 op 를 만드는 도구. 스택에는 만들어진 op 만 들어간다.
  final bool macro;
  final ReleaseScope release;

  /// ARB 키.
  final String label;
  final List<ParamDef> params;

  /// 카메라에서 실시간으로 쓸 수 있는 최소 품질 단계. null 이면 촬영 후에만.
  final QualityTier? cameraTier;
  final int credits;

  bool get isCloud => engine == EngineKind.cloud;

  ParamDef? param(String name) {
    for (final p in params) {
      if (p.name == name) return p;
    }
    return null;
  }

  /// 모든 파라미터의 기본값.
  Map<String, Object?> get defaults => {
    for (final p in params)
      if (p.defaultValue != null) p.name: p.defaultValue,
  };
}
