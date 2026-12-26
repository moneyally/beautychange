import 'dart:convert';
import 'dart:math' as math;

/// 얼굴 효과를 이루는 자리. 자리마다 조각을 하나씩 골라 섞는다 (ADR 0066). 순서 = 그리는 순서 (안경이 맨 위).
enum MixSlot { blush, glitter, gems, charm, falling, glasses }

/// 효과 값 묶음(`design/effects/<id>.json`)을 자리별 조각으로 나누는 규칙 (ADR 0066).
///
/// 이 파일은 생성물을 하나도 안 부른다 (생성기가 이 파일을 쓰니, 생성물이 깨져도 생성기는 돌아야 한다).
/// 앱(만들기 판)과 bc_tool(서버가 읽는 조각 목록, ADR 0068)이 같이 쓴다 → 말로 고른 조각과 손으로 고르는 조각이 늘 같다.
abstract final class MixParts {
  /// 재료를 자리별로.
  static Map<MixSlot, List<Map<String, Object?>>> split(Map<String, Object?> recipe) {
    final out = <MixSlot, List<Map<String, Object?>>>{};
    for (final l in (recipe['layers'] as List<Object?>?) ?? const []) {
      if (l is! Map<String, Object?>) continue;
      final v = l.values.first! as Map<String, Object?>;
      final slot = switch (l.keys.first) {
        'glasses' => MixSlot.glasses,
        'gems' => MixSlot.gems,
        'tint' => MixSlot.blush,
        'art' => MixSlot.charm,
        // 귀·날개 모양 안에 뿌린 반짝이는 그 귀의 결이다.
        'scatter' when v.containsKey('path') => MixSlot.charm,
        'scatter' when v['air'] == true => MixSlot.falling,
        'scatter' => MixSlot.glitter,
        _ => null,
      };
      if (slot != null) (out[slot] ??= []).add(l);
    }
    return out;
  }

  /// 이 자리에 놓을 수 있는 조각들 (그 조각을 가진 효과 id, 넣은 차례대로). 같은 조각은 한 번만, 혼자서 티가 안 나는 것은 뺀다.
  static List<String> choices(
    MixSlot slot,
    Map<String, Map<MixSlot, List<Map<String, Object?>>>> split,
  ) {
    final seen = <String>{};
    return [
      for (final MapEntry(key: id, value: p) in split.entries)
        if (p[slot] case final layers? when _leads(slot, p))
          if (seen.add(_look(slot, layers))) id,
    ];
  }

  /// 혼자 골라도 티가 나는 조각인가. 귀·보석에 곁들인 몇 알짜리 반짝이나 깨알만 한 보석은 고르나 마나다.
  static bool _leads(MixSlot slot, Map<MixSlot, List<Map<String, Object?>>> p) => switch (slot) {
    MixSlot.glitter =>
      p[MixSlot.charm] == null &&
          p[MixSlot.falling] == null &&
          p[slot]!.fold<double>(0, (n, l) => n + _nums(_of(l)['per']).first) >= 500,
    MixSlot.gems => p[slot]!.any((l) => _nums(_of(l)['size']).reduce(math.max) > 0.055),
    _ => true,
  };

  /// 같은 조각인지 보는 열쇠. 볼터치는 색을 바꿀 수 있으니 자리만 본다.
  static String _look(MixSlot slot, List<Map<String, Object?>> layers) => slot == MixSlot.blush
      ? _nums(_of(layers.first)['y']).first.toStringAsFixed(1)
      : jsonEncode(layers);

  static Map<String, Object?> _of(Map<String, Object?> layer) =>
      layer.values.first! as Map<String, Object?>;

  static List<double> _nums(Object? v) => switch (v) {
    final num n => [n.toDouble()],
    final List<Object?> l when l.isNotEmpty => [
      for (final x in l)
        if (x is num) x.toDouble() else 0,
    ],
    _ => const [0],
  };
}
