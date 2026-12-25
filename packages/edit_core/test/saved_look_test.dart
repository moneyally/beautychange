import 'package:edit_core/edit_core.dart';
import 'package:test/test.dart';

void main() {
  const a = SavedLook(id: 'a', name: '가', look: 'nope', faceEffect: 'cat', amount: 40);
  final film = builtInFilters.first;
  final b = SavedLook(id: 'b', name: '나', look: film.id, amount: 70);

  test('저장한 것은 원본 왼쪽, 새것(앞)이 원본 바로 옆', () {
    final o = FilterOrder.build(
      categories: builtInFilterCategories,
      filters: builtInFilters,
      saved: [b, a],
    );
    expect([for (final s in o.slots.take(3)) s.saved?.id], ['a', 'b', null]);
    expect(o.originalIndex, 2);
    expect(o.slots[2].isOriginal, isTrue);
    expect(o.slots[0].isOriginal, isFalse, reason: '색이 없어도 원본이 아니다');
    expect(o.slots[1].filter?.id, film.id);
    expect(o.indexOf(FilterSlot.savedSlotId('b')), 1);
    expect(o.indexOf(null), 2);
  });

  test('통계에는 이름이 아니라 종류만 간다', () {
    final o = FilterOrder.build(
      categories: builtInFilterCategories,
      filters: builtInFilters,
      saved: const [a],
    );
    expect(o.slots.first.trackId, isNot(contains('a가')));
    expect(o.slots.first.trackId, isNot(contains('saved:a')));
  });

  test('값 범위를 벗어나면 자르고, 모르는 판은 거절한다', () {
    final x = SavedLook.fromJson(const {'v': 1, 'amount': 900, 'grain': -3}, id: 'x', name: '');
    expect((x.amount, x.grain, x.isEmpty), (100, 0, true));
    expect(() => SavedLook.fromJson(const {'v': 2}, id: 'x', name: ''), throwsFormatException);
    expect(SavedLook.fromJson(b.toJson(), id: 'b', name: '나'), b);
  });
}
