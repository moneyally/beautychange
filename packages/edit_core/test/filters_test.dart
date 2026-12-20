import 'package:edit_core/edit_core.dart';
import 'package:test/test.dart';

void main() {
  group('필터 카탈로그', () {
    test('수십 개 필터, 모든 카테고리에 필터가 있다', () {
      expect(builtInFilters.length, greaterThanOrEqualTo(60));
      for (final c in builtInFilterCategories) {
        expect(builtInFilters.where((f) => f.category == c.id), isNotEmpty, reason: c.id);
      }
      expect(builtInFilters.map((f) => f.id).toSet().length, builtInFilters.length);
    });

    test('흑백 필터는 피부 보호를 쓰지 않는다', () {
      for (final f in builtInFilters.where((f) => f.tonal)) {
        expect(f.skinProtect, 0, reason: f.id);
      }
    });

    test('안경 반짝이 필터는 안경에서 반짝인다', () {
      final f = builtInFilters.firstWhere((f) => f.id == 'sparkle_glasses');
      expect(f.sparkleSource, 'glasses');
      expect(f.effects['sparkle'], greaterThan(0));
    });

    test('전면 기본 강도와 전용 LUT', () {
      final cream = builtInFilters.firstWhere((f) => f.id == 'portrait_cream');
      expect(cream.defaultIntensity(CameraLens.front, frontScale: filterFrontScale), 60);
      expect(cream.lutAsset(CameraLens.front), 'assets/luts/portrait_cream_front_v1.0.png');
      expect(cream.lutAsset(CameraLens.rear), 'assets/luts/portrait_cream_v1.0.png');
      expect(cream.ref, 'portrait_cream@1.0');
    });
  });

  group('FilterOrder', () {
    final order = FilterOrder.build(
      filters: builtInFilters,
      categories: builtInFilterCategories,
      favorites: const ['film_warm', 'nope', 'bw_classic', 'film_warm'],
    );

    test('원본 → 즐겨찾기 → 카테고리, 중복 없음', () {
      expect(order[0].isOriginal, isTrue);
      expect([order[1].id, order[2].id], ['film_warm', 'bw_classic']);
      expect(order.slots.where((s) => s.id == 'film_warm').length, 1);
      expect(order.length, builtInFilters.length + 1);
    });

    test('끝에서 순환하지 않는다', () {
      expect(order.hasPrevious(0), isFalse);
      expect(order.hasNext(order.length - 1), isFalse);
    });

    test('카테고리 칩은 즐겨찾기가 아닌 첫 칸으로', () {
      final i = order.firstIndexOfCategory('film');
      expect(order[i].filter!.category, 'film');
      expect(order[i].favorite, isFalse);
      expect(order.indexOf(null), 0);
      expect(order.indexOf('없는필터'), 0);
    });
  });

  group('FilterIntensityStore', () {
    final f = builtInFilters.firstWhere((f) => f.id == 'film_warm');

    test('렌즈별로 기억하고 기본값으로 되돌린다', () {
      var s = FilterIntensityStore();
      expect(s.intensityOf(f, CameraLens.rear), 80);
      expect(s.intensityOf(f, CameraLens.front), 64);
      s = s.set(f, CameraLens.front, 120);
      expect(s.intensityOf(f, CameraLens.front), 100);
      expect(s.intensityOf(f, CameraLens.rear), 80);
      expect(FilterIntensityStore.fromJson(s.toJson()).intensityOf(f, CameraLens.front), 100);
      expect(s.reset(f, CameraLens.front).intensityOf(f, CameraLens.front), 64);
    });
  });
}
