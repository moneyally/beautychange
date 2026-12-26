import 'package:edit_core/edit_core.dart';
import 'package:test/test.dart';

import 'helpers.dart';

const _sha = '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
const _sha2 = 'fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210';

Map<String, Object?> _item(String id, {String category = 'season', Object? extra}) => {
  'id': id,
  'version': '1.0',
  'category': category,
  'name': {'ko': '첫눈', 'en': 'First Snow'},
  'intensity': {'rear': 70, 'front': 55},
  'sha256': _sha,
  'skin_protect': 40,
  if (extra is Map<String, Object?>) ...extra,
};

void main() {
  tearDown(FilterShelf.reset);

  group('받은 필터 목록 읽기', () {
    test('맞는 항목은 받은 필터가 되고 LUT 경로는 해시로 가리킨다', () {
      final drop = parseFilterDrop({
        'version': 3,
        'filters': [
          _item('season_first_snow', extra: {'front_sha256': _sha2}),
        ],
      });
      expect(drop.version, 3);
      expect(drop.skipped, isEmpty);
      final f = drop.filters.single;
      expect(f.downloaded, isTrue);
      expect(f.nameIn('ko'), '첫눈');
      expect(f.nameIn('ja'), '첫눈');
      expect(f.lutAsset(CameraLens.rear), 'dl:$_sha');
      expect(f.lutAsset(CameraLens.front), 'dl:$_sha2');
      expect(downloadedLutSha(f.lutAsset(CameraLens.rear)), _sha);
      expect(downloadedLutSha('assets/luts/a_v1.0.png'), isNull);
    });

    test('앱이 그릴 수 없는 항목은 그 하나만 빼고 이유를 남긴다', () {
      final drop = parseFilterDrop({
        'version': 1,
        'filters': [
          _item('season_ok'),
          _item(
            'season_bad_fx',
            extra: {
              'effects': {'laser': 30},
            },
          ),
          _item('nope_cat', category: 'nope'),
          _item('season_bad_sha', extra: {'sha256': 'abc'}),
          _item(builtInFilters.first.id, category: builtInFilters.first.category),
          _item('season_ok'),
          _item('season_mono', extra: {'tonal': true}),
          _item('season_glit', extra: {'sparkle_style': 'star'}),
          'not a map',
        ],
      });
      expect(drop.filters.map((f) => f.id), ['season_ok']);
      expect(drop.skipped, hasLength(8));
    });

    test('목록 모양이 틀리면 통째로 거절한다', () {
      expect(() => parseFilterDrop([]), throwsFormatException);
      expect(() => parseFilterDrop({'version': 'x', 'filters': <Object?>[]}), throwsFormatException);
      expect(() => parseFilterDrop({'version': 1}), throwsFormatException);
    });
  });

  group('필터 선반', () {
    test('아무것도 안 받으면 앱 안 필터 그대로다', () {
      expect(FilterShelf.all, builtInFilters);
      expect(FilterShelf.shown, builtInFilters);
      expect(FilterShelf.byId(builtInFilters.first.id), builtInFilters.first);
      expect(FilterShelf.byId(null), isNull);
    });

    test('받은 필터는 같은 카테고리 맨 앞에 들어가고 숨긴 것은 고르는 목록에서만 빠진다', () {
      final drop = parseFilterDrop({
        'version': 2,
        'filters': [
          _item('season_first_snow'),
          _item('season_old', extra: {'hidden': true}),
        ],
      });
      FilterShelf.install(drop.filters);
      final firstSeason = FilterShelf.all.indexWhere((f) => f.category == 'season');
      expect(FilterShelf.all[firstSeason].id, 'season_first_snow');
      expect(FilterShelf.all[firstSeason + 1].id, 'season_old');
      expect(FilterShelf.all.length, builtInFilters.length + 2);
      expect(FilterShelf.shown.map((f) => f.id), isNot(contains('season_old')));
      expect(FilterShelf.shown.map((f) => f.id), contains('season_first_snow'));
      expect(FilterShelf.byId('season_old')?.hidden, isTrue);
      expect(FilterShelf.nameOf('season_first_snow', 'en'), 'First Snow');
      expect(FilterShelf.nameOf(builtInFilters.first.id, 'ko'), isNull);
    });

    test('숨긴 받은 필터로 만든 작업도 계속 그린다', () {
      final f = parseFilterDrop({
        'version': 1,
        'filters': [
          _item('season_old', extra: {'hidden': true}),
        ],
      }).filters.single;
      final stack = stackOf([
        op('filter.lut', {'filter': 'season_old'}),
      ]);
      final before = RenderPlan.build(stack, sourceId: 'src').hash;
      FilterShelf.install([f]);
      // 받은 필터를 알게 되면 색 지문이 해시에 들어간다 = 그 필터로 그린다.
      expect(RenderPlan.build(stack, sourceId: 'src').hash, isNot(before));
    });
  });
}
