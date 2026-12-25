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

    test('카메라 묶음은 원본 바로 다음, 필터는 하나도 안 빠진다', () {
      final all = FilterOrder.build(
        filters: builtInFilters,
        categories: builtInFilterCategories,
        cameras: builtInCameras,
        favorites: const ['film_warm'],
      );
      final n = builtInCameras.length;
      expect(
        [for (final s in all.slots.skip(1).take(n)) s.camera?.id],
        [for (final c in builtInCameras) c.id],
      );
      expect(all[n + 1].id, 'film_warm');
      expect(all.length, 1 + n + builtInFilters.length);
      // 카메라가 쓰는 색 필터도 필터 칸으로 따로 남아 있다 (이름이 겹치지 않는다).
      final digicam = builtInCameras.firstWhere((c) => c.id == 'digicam');
      expect(all.indexOf('camera:digicam'), lessThan(all.indexOf(digicam.filterId)));
      expect(all[all.indexOf(digicam.filterId)].camera, isNull);
      expect(all[all.firstIndexOfCategory('digicam')].camera, isNull);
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

  group('카메라 묶음', () {
    final c = builtInCameras.firstWhere((c) => c.id == 'digicam');

    test('50 이 정해 둔 값 그대로, 진하기·입자가 각각 제 것만 움직인다', () {
      expect(c.values(), c.ops);
      int amount(Map<String, Map<String, Object>> v, String id) => v[id]!['amount']! as int;
      final soft = amount(c.ops, 'effect.soft');
      final grain = amount(c.ops, 'effect.grain');
      final weak = c.values(strength: 25);
      expect(amount(weak, 'filter.lut'), 50);
      expect(amount(weak, 'effect.soft'), soft ~/ 2);
      expect(amount(weak, 'effect.grain'), grain);
      final rough = c.values(grain: 100);
      expect(amount(rough, 'effect.grain'), grain * 2);
      expect(rough['effect.grain']!['chroma'], c.ops['effect.grain']!['chroma']);
      expect(amount(rough, 'effect.soft'), soft);
      expect(amount(c.values(strength: 100), 'filter.lut'), 100, reason: '필터 색은 100 이 끝');
      expect(c.values(strength: 0)['overlay.datestamp'], c.ops['overlay.datestamp']);
    });

    test('진하기·입자는 카메라마다 기억하고, 저장했다 읽어도 그대로다', () {
      var s = FilterIntensityStore();
      expect(s.cameraOf(c), (strength: 50, grain: 50));
      s = s.setCamera(c, strength: 80).setCamera(c, grain: 120);
      expect(FilterIntensityStore.fromJson(s.toJson()).cameraOf(c), (strength: 80, grain: 100));
      final other = builtInCameras.firstWhere((o) => o.id != c.id);
      expect(s.cameraOf(other), (strength: 50, grain: 50));
      expect(s.resetCamera(c).cameraOf(c), (strength: 50, grain: 50));
    });

    test('풀어 넣은 묶음은 되돌리기 한 번에 통째로 풀린다', () {
      final now = DateTime.utc(2026);
      var stack = EditStack.empty;
      for (final op in lookOps(c.filterId, 100, {...c.ops}..remove('filter.lut'), at: now)) {
        stack = stack.apply(op);
      }
      expect(stack.active.map((o) => o.type).toSet(), c.ops.keys.toSet());
      expect(stack.undo().active, isEmpty);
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
