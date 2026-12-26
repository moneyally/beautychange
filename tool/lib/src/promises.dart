import 'package:bc_tool/src/ssot.dart';
import 'package:bc_tool/src/yaml_util.dart';

/// 약속 하나의 자리: 이름 → 지금 등급 (`free`·`pro`·`credit`).
typedef TierTable = Map<String, String>;

/// SSOT 에서 지금 등급을 읽은 것 (약속 파일의 묶음 이름과 같다).
Map<String, TierTable> tiersNow(Ssot s) => {
  'tools': {for (final t in s.tools.tools) t.id: t.tier},
  'filters': {for (final f in s.filters.filters) f.id: 'free'},
  'face_effects': {for (final e in s.faceEffects.effects) e.id: e.tier},
  // 증명사진 규격에는 등급 칸이 없다 = 전부 무료. 돈을 받으려면 여기부터 바뀌어야 한다.
  'id_photos': {for (final p in s.idPhotos.specs) p.id: 'free'},
  // 꾸미기 글꼴·스티커도 같다: 전부 무료.
  'decor_fonts': {for (final f in s.decor.fonts) f.id: 'free'},
  'stickers': {for (final k in s.decor.stickers) k.id: 'free'},
  // 카메라는 전부 무료 (오너 2026-12-25). 무료 도구·필터만 담는 것은 cameraErrors 가 본다.
  'cameras': {for (final c in s.cameras) c.id: 'free'},
};

/// 도구는 화면에 내보낸 것만 약속한다 (숨겨 둔 도구는 앱 시험이 내보낼 때 적게 한다).
const _mustList = {'filters', 'face_effects', 'id_photos', 'decor_fonts', 'stickers', 'cameras'};

/// 약속(ssot/promises.yaml)과 지금 등급을 맞춰 본다. 돌려주는 것 = 깨진 약속들 (ADR 0038).
List<String> brokenPromises(Map<String, Object?> promises, Map<String, TierTable> now) {
  final errors = <String>[];
  Fields('promises.yaml', promises, errors).onlyKeys(now.keys.toSet());
  for (final MapEntry(key: group, value: table) in now.entries) {
    final where = 'promises.yaml.$group';
    final f = Fields(where, Fields('promises.yaml', promises, errors).obj(group), errors)
      ..onlyKeys(const {'free', 'pro'});
    final free = f.strings('free', optional: true);
    final pro = f.strings('pro', optional: true);
    final seen = <String>{};
    for (final id in [...free, ...pro]) {
      if (!seen.add(id)) errors.add('$where: $id 가 두 번 있어요');
    }
    for (final id in free) {
      final tier = table[id];
      if (tier == null) {
        errors.add('$where: $id 가 없어졌어요. 쓰던 사람이 있는 것은 지우지 않아요');
      } else if (tier != 'free') {
        errors.add('$where: $id 는 무료로 약속했는데 $tier 가 됐어요');
      }
    }
    for (final id in pro) {
      final tier = table[id];
      if (tier == null) {
        errors.add('$where: $id 가 없어졌어요. 쓰던 사람이 있는 것은 지우지 않아요');
      } else if (tier == 'credit') {
        errors.add('$where: $id 는 PRO 로 약속했는데 크레딧이 됐어요');
      } else if (tier == 'free') {
        errors.add('$where: $id 는 이제 무료예요. free 목록으로 옮겨요');
      }
    }
    if (_mustList.contains(group)) {
      for (final id in table.keys) {
        if (!seen.contains(id)) errors.add('$where: 새로 내보낸 $id 를 적어요');
      }
    }
  }
  return errors;
}
