import 'package:edit_core/src/catalog/effect_mix.dart';
import 'package:edit_core/src/catalog/mix_parts.dart';
import 'package:edit_core/src/registry/tool_def.dart';
import 'package:meta/meta.dart';

/// 카메라 효과 트레이의 묶음.
@immutable
class FaceEffectGroup {
  const new({required this.id, required this.label});

  final String id;

  /// ARB 키.
  final String label;
}

/// AR 얼굴 효과 하나. 원본은 ssot/face_effects.yaml, 인스턴스는 생성 코드가 만든다.
///
/// 생김새는 `design/effects/<id>.json` 의 값이고 앱이 그린다 (ADR 0062). 효과 자체는 얼굴형을 바꾸지 않는다.
@immutable
class FaceEffectDef {
  const new({
    required this.id,
    required this.group,
    required this.glitter,
    required this.tier,
    required this.label,
    this.mix,
  });

  final String id;
  final String group;

  /// 사람이 직접 섞은 효과면 그 조각들 (앱에 든 효과면 null).
  final EffectMix? mix;

  /// 반짝이 양의 처음 값 (0 = 양을 못 바꾸는 효과). 70 이 만든 모습 그대로.
  final int glitter;
  final ToolTier tier;

  /// ARB 키.
  final String label;

  /// 안경 묶음 효과. 실제 안경을 쓴 얼굴에는 겹쳐 그리지 않는다.
  bool get isGlasses => group == 'glasses' || (mix?.pieces.containsKey(MixSlot.glasses) ?? false);
}

/// 얼굴 효과 목록 조회.
class FaceEffectCatalog {
  new(this.groups, this.effects) : _byId = {for (final e in effects) e.id: e};

  final List<FaceEffectGroup> groups;
  final List<FaceEffectDef> effects;
  final Map<String, FaceEffectDef> _byId;

  /// 앱에 든 효과이거나, 직접 섞은 효과([EffectMix.id]).
  FaceEffectDef? byId(String id) =>
      _byId[id] ??
      switch (EffectMix.tryParse(id)) {
        final mix? => ofMix(mix),
        null => null,
      };

  List<FaceEffectDef> inGroup(String groupId) => [
    for (final e in effects)
      if (e.group == groupId) e,
  ];

  /// 이 얼굴에 고를 수 있는 효과. 실제 안경을 쓴 얼굴에는 가상 안경을 겹치지 않는다.
  List<FaceEffectDef> forFace({required bool wearsGlasses}) => [
    for (final e in effects)
      if (!(wearsGlasses && e.isGlasses)) e,
  ];
}
