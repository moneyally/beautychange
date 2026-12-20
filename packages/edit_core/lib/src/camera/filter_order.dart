import 'package:edit_core/src/catalog/filter_def.dart';
import 'package:edit_core/src/gen/filters.g.dart';
import 'package:meta/meta.dart';

/// 스와이프 순서의 한 칸. [filter] 가 null 이면 '원본'.
@immutable
class FilterSlot {
  const new _(this.filter, {required this.favorite});

  static const original = FilterSlot._(null, favorite: false);

  final FilterDef? filter;
  final bool favorite;

  bool get isOriginal => filter == null;
  String? get id => filter?.id;

  @override
  bool operator ==(Object other) => other is FilterSlot && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// 카메라·에디터 필터 스와이프 순서 (설계서 19.5).
///
/// 원본 → 즐겨찾기(사용자 순서) → 카테고리 순서. 즐겨찾기한 필터는 카테고리 쪽에서 빼서
/// 같은 필터가 두 번 나오지 않게 한다. PRO 필터도 순서에 넣는다 (미리보기 가능, 저장 시 안내).
@immutable
class FilterOrder {
  const new _(this.slots);

  factory build({
    required List<FilterDef> filters,
    required List<FilterCategory> categories,
    List<String> favorites = const [],
  }) {
    final byId = {for (final f in filters) f.id: f};
    final favs = <FilterDef>[
      for (final id in favorites.toSet())
        if (byId[id] != null) byId[id]!,
    ];
    final favIds = {for (final f in favs) f.id};
    final rest = <FilterDef>[
      for (final c in categories)
        for (final f in filters)
          if (f.category == c.id && !favIds.contains(f.id)) f,
    ];
    return FilterOrder._(
      List.unmodifiable([
        FilterSlot.original,
        for (final f in favs) FilterSlot._(f, favorite: true),
        for (final f in rest) FilterSlot._(f, favorite: false),
      ]),
    );
  }

  final List<FilterSlot> slots;

  int get length => slots.length;

  FilterSlot operator [](int index) => slots[index];

  /// 필터 id 의 위치. null 은 원본(0). 없는 id 도 원본으로 본다.
  int indexOf(String? filterId) {
    if (filterId == null) return 0;
    final i = slots.indexWhere((s) => s.id == filterId);
    return i < 0 ? 0 : i;
  }

  /// 끝에서 다음으로 넘어가지 않는다 (순환 없음).
  bool hasNext(int index) => index < slots.length - 1;
  bool hasPrevious(int index) => index > 0;

  /// 카테고리 칩을 눌렀을 때 이동할 첫 칸.
  int firstIndexOfCategory(String categoryId) {
    final i = slots.indexWhere((s) => !s.favorite && s.filter?.category == categoryId);
    return i < 0 ? 0 : i;
  }
}

/// 필터별·렌즈별 마지막 강도 (설계서 19.5). 앱은 [toJson] 을 그대로 저장한다.
@immutable
class FilterIntensityStore {
  new({Map<String, int> values = const {}, this.frontScale = filterFrontScale})
    : _values = Map.unmodifiable(values);

  factory fromJson(Map<String, Object?> json, {double frontScale = filterFrontScale}) => FilterIntensityStore(
    values: {
      for (final e in json.entries)
        if (e.value is int) e.key: (e.value! as int).clamp(0, 100),
    },
    frontScale: frontScale,
  );

  final Map<String, int> _values;
  final double frontScale;

  static String _key(String filterId, CameraLens lens) => '$filterId@${lens.name}';

  /// 사용자가 바꾼 값이 있으면 그 값, 없으면 필터 기본값.
  int intensityOf(FilterDef filter, CameraLens lens) =>
      _values[_key(filter.id, lens)] ?? filter.defaultIntensity(lens, frontScale: frontScale);

  FilterIntensityStore set(FilterDef filter, CameraLens lens, int value) => FilterIntensityStore(
    values: {..._values, _key(filter.id, lens): value.clamp(0, 100)},
    frontScale: frontScale,
  );

  /// 기본값으로 되돌린다 (강도 슬라이더 두 번 탭).
  FilterIntensityStore reset(FilterDef filter, CameraLens lens) => FilterIntensityStore(
    values: {..._values}..remove(_key(filter.id, lens)),
    frontScale: frontScale,
  );

  Map<String, int> toJson() => _values;
}
