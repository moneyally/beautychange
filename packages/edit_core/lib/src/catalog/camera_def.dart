import 'package:meta/meta.dart';

/// 카메라 하나 = 필터 + 입자 + 빛 + 날짜 + 프레임 한 벌 (ADR 0045). 원본 ssot/cameras.yaml.
///
/// 그림 엔진은 카메라를 모른다. 찍거나 저장할 때 보통 편집 기록으로 풀어 넣어서,
/// 편집기에서 하나씩 다시 고칠 수 있고 이 목록이 나중에 바뀌어도 옛 작업은 그대로다.
@immutable
class CameraDef {
  const new({
    required this.id,
    required this.label,
    required this.note,
    required this.sample,
    required this.ops,
  });

  final String id;

  /// ARB 키.
  final String label;

  /// 무엇이 들었는지 한 줄 (ARB 키).
  final String note;

  /// 홈 카드에 입혀 보여 줄 견본 id (ssot/samples.yaml).
  final String sample;

  /// 도구 id → 값.
  final Map<String, Map<String, Object>> ops;

  String get filterId => ops['filter.lut']!['filter']! as String;

  /// '진하기'가 움직이는 값: 색·빛·흐림의 세기. 입자는 따로, 날짜·프레임·크기 값은 그대로.
  static const _strengthOf = {
    'filter.lut',
    'effect.flash',
    'effect.soft',
    'effect.bloom',
    'effect.vignette',
  };

  /// [strength]·[grain] 은 0~100, 50 이 만든 사람이 정한 값 그대로. 0 이면 없음, 100 이면 두 배(도구 상한까지).
  /// 필터 색은 100 이 상한이라 50 위에서는 빛·흐림만 더 세진다.
  Map<String, Map<String, Object>> values({int strength = 50, int grain = 50}) => {
    for (final MapEntry(key: id, value: v) in ops.entries)
      id: switch (v['amount']) {
        final int amount when id == 'effect.grain' => {...v, 'amount': _scaled(amount, grain)},
        final int amount when _strengthOf.contains(id) => {
          ...v,
          'amount': _scaled(amount, strength),
        },
        _ => v,
      },
  };

  static int _scaled(int amount, int at) => (amount * at / 50).round().clamp(-100, 100);
}
