import 'package:edit_core/src/registry/tool_def.dart';
import 'package:meta/meta.dart';

/// 카메라 렌즈 방향.
enum CameraLens { front, rear }

/// 필터 묶음 (설계서 19.2).
@immutable
class FilterCategory {
  const new({required this.id, required this.label});

  final String id;

  /// ARB 키.
  final String label;
}

/// 필터 하나. 원본은 ssot/filters.yaml, 인스턴스는 생성 코드가 만든다.
///
/// 필터 = 33³ LUT 1장 + 기본 강도 + 선택 효과. 셰이더 코드를 필터마다 따로 두지 않는다.
@immutable
class FilterDef {
  const new({
    required this.id,
    required this.version,
    required this.category,
    required this.label,
    required this.tier,
    required this.rearIntensity,
    required this.skinProtect,
    this.frontIntensity,
    this.frontLut,
    this.effects = const {},
    this.sparkleStyle,
    this.sparkleSource,
    this.lowresPass = false,
    this.tonal = false,
    this.sha256,
  });

  final String id;

  /// major.minor. 사진 메타데이터에 함께 남겨 같은 룩을 다시 만들 수 있게 한다.
  final String version;
  final String category;
  final String label;

  /// free 또는 pro (credit 은 쓰지 않는다).
  final ToolTier tier;
  final int rearIntensity;

  /// 0~100. 엔진이 피부 마스크 위에서 결과의 색상·채도를 원래 피부 쪽으로 되돌리는 정도.
  final int skinProtect;

  /// 지정하지 않으면 rear × frontScale.
  final int? frontIntensity;

  /// 전면 전용 LUT id. 피부가 민감한 룩만 따로 둔다.
  final String? frontLut;

  /// LUT 뒤에 켜는 효과 기본값 (grain, vignette, halation, dust, sparkle).
  final Map<String, int> effects;

  /// 반짝이 모양 (effects 에 sparkle 이 있을 때). effect.sparkle 의 style 값.
  final String? sparkleStyle;

  /// 반짝이가 생기는 곳 (기본 highlights). effect.sparkle 의 source 값.
  final String? sparkleSource;

  /// 저해상도 패스 (옛날 폰 느낌).
  final bool lowresPass;

  /// 흑백 계열 (skinProtect 0).
  final bool tonal;

  /// 팩에 넣은 LUT PNG 해시. null 이면 아직 만들지 않음.
  final String? sha256;

  bool get isPro => tier == ToolTier.pro;

  /// 렌즈별 기본 강도.
  int defaultIntensity(CameraLens lens, {required double frontScale}) => switch (lens) {
    CameraLens.rear => rearIntensity,
    CameraLens.front => frontIntensity ?? (rearIntensity * frontScale).round(),
  };

  /// 렌즈별 LUT 자산 경로.
  String lutAsset(CameraLens lens) {
    final lut = lens == CameraLens.front && frontLut != null ? frontLut! : id;
    return 'assets/luts/${lut}_v$version.png';
  }

  /// 사진 메타데이터·분석 이벤트에 남기는 식별자.
  String get ref => '$id@$version';
}
