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
    required this.rearIntensity,
    required this.skinProtect,
    this.frontIntensity,
    this.frontLut,
    this.effects = const {},
    this.sparkleStyle,
    this.sparkleSource,
    this.tonal = false,
    this.sha256,
    this.frontSha256,
    this.names = const {},
    this.downloaded = false,
    this.hidden = false,
  });

  final String id;

  /// major.minor. 사진 메타데이터에 함께 남겨 같은 룩을 다시 만들 수 있게 한다.
  final String version;
  final String category;
  final String label;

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

  /// 흑백 계열 (skinProtect 0).
  final bool tonal;

  /// 팩에 넣은 LUT PNG 해시. null 이면 아직 만들지 않음.
  final String? sha256;

  /// 전면 전용 LUT 의 해시 (받은 필터가 전면 색표를 따로 가질 때).
  final String? frontSha256;

  /// 받은 필터의 이름 {언어: 이름}. 앱 안 필터는 비어 있고 [label] 의 ARB 를 쓴다.
  final Map<String, String> names;

  /// 서버에서 받은 필터 (ADR 0071). LUT 는 앱 폴더에 있다.
  final bool downloaded;

  /// 받았지만 새로 고르지는 못하는 필터 (서버가 숨겼거나 목록에서 빠짐). 이미 쓴 작업은 계속 그린다.
  final bool hidden;

  /// 렌즈별 기본 강도.
  int defaultIntensity(CameraLens lens, {required double frontScale}) => switch (lens) {
    CameraLens.rear => rearIntensity,
    CameraLens.front => frontIntensity ?? (rearIntensity * frontScale).round(),
  };

  /// 렌즈별 LUT 자리. 앱 안 필터 = `lut:<색표 이름>` (폰이 레시피로 굽는다, [builtInLutName] 으로 푼다),
  /// 받은 필터 = `dl:<해시>` ([downloadedLutSha] 로 푼다).
  String lutAsset(CameraLens lens) {
    if (downloaded) {
      return '$downloadedLutPrefix${lens == CameraLens.front && frontSha256 != null ? frontSha256 : sha256}';
    }
    final lut = lens == CameraLens.front && frontLut != null ? frontLut! : id;
    return '$builtInLutPrefix$lut';
  }

  /// [lang] 으로 쓴 이름 (받은 필터만). 없으면 한국어, 그것도 없으면 null.
  String? nameIn(String lang) => names[lang] ?? names['ko'];

  /// 사진 메타데이터·분석 이벤트에 남기는 식별자.
  String get ref => '$id@$version';
}

/// 앱 안 필터의 LUT 자리 앞머리. 뒤는 색표 이름 (design/filters/{이름}.yaml).
const builtInLutPrefix = 'lut:';

/// `lut:<이름>` 이면 그 이름, 아니면 null.
String? builtInLutName(String path) =>
    path.startsWith(builtInLutPrefix) ? path.substring(builtInLutPrefix.length) : null;

/// 받은 필터의 LUT 경로 앞머리.
const downloadedLutPrefix = 'dl:';

/// `dl:<해시>` 면 그 해시, 아니면 null.
String? downloadedLutSha(String path) =>
    path.startsWith(downloadedLutPrefix) ? path.substring(downloadedLutPrefix.length) : null;
