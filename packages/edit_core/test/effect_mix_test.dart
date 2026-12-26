import 'package:edit_core/edit_core.dart';
import 'package:test/test.dart';

void main() {
  final catalog = FaceEffectCatalog(builtInFaceEffectGroups, builtInFaceEffects);
  const mix = EffectMix({
    MixSlot.glitter: MixPiece('silver_dew', color: '#FF8FC4', amount: 80),
    MixSlot.glasses: MixPiece('clear_frame', lens: '#8FCBFF', size: 20),
  });

  test('id 만 있으면 그대로 다시 읽힌다 · 고른 순서가 달라도 같은 내용이면 같은 id', () {
    expect(EffectMix.tryParse(mix.id), mix);
    final other = const EffectMix({})
        .put(MixSlot.glasses, mix.pieces[MixSlot.glasses])
        .put(MixSlot.glitter, mix.pieces[MixSlot.glitter]);
    expect(other.id, mix.id);
  });

  test('모르는 자리·판·색이 든 것은 반쪽으로 읽지 않는다', () {
    for (final id in [
      'silver_dew',
      'mix1:{',
      'mix1:{"wings":{"from":"bear"}}',
      'mix2:{"glitter":{"from":"silver_dew"}}',
      'mix1:{"glitter":{"from":"silver_dew","color":"red"}}',
      'mix1:{"glitter":{}}',
    ]) {
      expect(EffectMix.tryParse(id), isNull, reason: id);
      if (id != 'silver_dew') expect(catalog.byId(id), isNull, reason: id);
    }
  });

  test('목록에서 id 로 찾으면 앱에 든 효과처럼 나온다 · PRO 조각이 하나라도 있으면 PRO', () {
    final e = catalog.byId(mix.id)!;
    expect(e.mix, mix);
    expect(e.tier, ToolTier.free);
    expect(e.isGlasses, isTrue, reason: '진짜 안경을 쓴 얼굴에선 겹치지 않는다');
    final pro = builtInFaceEffects.firstWhere((e) => e.tier == ToolTier.pro);
    expect(catalog.ofMix(mix.put(MixSlot.charm, MixPiece(pro.id)))!.tier, ToolTier.pro);
  });

  test('빈 것, 이 앱에 없는 효과에서 온 조각은 효과가 아니다', () {
    expect(catalog.ofMix(const EffectMix({})), isNull);
    expect(catalog.ofMix(const EffectMix({MixSlot.gems: MixPiece('no_such')})), isNull);
  });

  test('내 효과에 담았다가 꺼내도 조각이 그대로다', () {
    final look = SavedLook(id: 'a', name: '내가 만든 효과', faceEffect: mix.id);
    final back = SavedLook.fromJson(look.toJson(), id: 'a', name: look.name);
    expect(catalog.byId(back.faceEffect!)!.mix, mix);
    expect(look.copyWith(faceEffect: 'bear').faceEffect, 'bear');
    expect(look.copyWith(name: '새 이름').faceEffect, mix.id);
  });
}
