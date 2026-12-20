import 'package:edit_core/src/registry/tool_def.dart';
import 'package:meta/meta.dart';

/// 얼굴 효과가 그려지는 방식 (설계서 19.9).
enum FaceEffectRender {
  /// 머리 변환 행렬에 붙는 3D 모델 (귀·왕관·안경). 얼굴 메시 깊이로 가린다.
  anchored3d,

  /// 랜드마크에 붙는 평면 스프라이트 (코·볼 스티커).
  anchored2d,

  /// 얼굴 메시 UV 에 입히는 텍스처 (주근깨·볼 하트·글리터).
  faceTexture,
}

/// 효과가 붙는 얼굴 자리. 엔진이 랜드마크 묶음으로 바꾼다.
enum FaceAnchor { headTop, forehead, eyes, noseBridge, noseTip, cheeks, lips, chin, ears }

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
/// 자산은 `assets/face_effects/{id}/` (manifest.json + glb 또는 PNG). 효과 자체는 얼굴형을 바꾸지 않는다.
@immutable
class FaceEffectDef {
  const new({
    required this.id,
    required this.group,
    required this.render,
    required this.anchors,
    required this.faceMeshOcclusion,
    required this.glitter,
    required this.sparkle,
    required this.tier,
    required this.label,
  });

  final String id;
  final String group;
  final FaceEffectRender render;
  final List<FaceAnchor> anchors;

  /// true 면 얼굴 메시 깊이로 효과 뒤쪽을 가린다 (안경 다리·귀 뒤).
  final bool faceMeshOcclusion;

  /// 0~100 글리터 재질 기본 세기.
  final int glitter;

  /// true 면 효과 주변에 effect.sparkle 반짝이를 함께 켠다.
  final bool sparkle;
  final ToolTier tier;

  /// ARB 키.
  final String label;

  /// 안경 묶음 효과. 실제 안경을 쓴 얼굴에는 겹쳐 그리지 않는다.
  bool get isGlasses => group == 'glasses';

  String get assetDir => 'assets/face_effects/$id';
}

/// 얼굴 효과 목록 조회.
class FaceEffectCatalog {
  new(this.groups, this.effects) : _byId = {for (final e in effects) e.id: e};

  final List<FaceEffectGroup> groups;
  final List<FaceEffectDef> effects;
  final Map<String, FaceEffectDef> _byId;

  FaceEffectDef? byId(String id) => _byId[id];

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
