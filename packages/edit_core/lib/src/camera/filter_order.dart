import 'package:edit_core/src/camera/saved_look.dart';
import 'package:edit_core/src/catalog/camera_def.dart';
import 'package:edit_core/src/catalog/filter_def.dart';
import 'package:edit_core/src/gen/filters.g.dart';
import 'package:meta/meta.dart';

/// 스와이프 순서의 한 칸: 원본, 카메라 묶음 하나, 필터 하나, 또는 저장한 내 효과 하나.
@immutable
class FilterSlot {
  const new _(this.filter, {required this.favorite, this.camera, this.saved});

  static const original = FilterSlot._(null, favorite: false);

  /// 칠할 색. 카메라 칸이면 그 묶음의 필터, null 이면 원본.
  final FilterDef? filter;
  final bool favorite;

  /// 카메라 칸이면 그 묶음 (ADR 0045).
  final CameraDef? camera;

  /// 저장한 내 효과면 그 한 벌 (ADR 0059). 이때 [filter]·[camera] 는 그 안에 든 색이다 (없으면 null).
  final SavedLook? saved;

  bool get isOriginal => filter == null && saved == null;

  /// 칸 이름. 카메라는 필터 id 와 겹치지 않게 앞에 표시를 붙인다 (분석·최근 쓴 것에도 이 이름).
  String? get id => saved == null ? lookId : savedSlotId(saved!.id);

  /// 색만의 이름 (저장한 효과 안에 든 카메라·필터). 견본 그림을 찾을 때 쓴다.
  String? get lookId => camera == null ? filter?.id : cameraSlotId(camera!.id);

  /// 이용 통계에 남기는 이름. 내 효과는 누구 것인지 모르게 하나로 센다.
  String get trackId => saved != null ? 'saved' : lookId ?? 'original';

  static String savedSlotId(String id) => 'saved:$id';

  static String cameraSlotId(String cameraId) => 'camera:$cameraId';

  @override
  bool operator ==(Object other) => other is FilterSlot && other.id == id && other.saved == saved;

  @override
  int get hashCode => Object.hash(id, saved);
}

/// 카메라·에디터 필터 스와이프 순서 (설계서 19.5).
///
/// 저장한 내 효과(오래된 것부터) ← 원본 → 카메라 묶음 → 즐겨찾기(사용자 순서) → 카테고리 순서.
/// 내 효과는 원본 왼쪽이라 필터 자리가 밀리지 않고, 방금 저장한 것이 원본 바로 옆이다. 즐겨찾기한 필터는 카테고리 쪽에서 빼서
/// 같은 필터가 두 번 나오지 않게 한다. PRO 필터도 순서에 넣는다 (미리보기 가능, 저장 시 안내).
@immutable
class FilterOrder {
  const new _(this.slots, this.originalIndex);

  factory build({
    required List<FilterDef> filters,
    required List<FilterCategory> categories,
    List<String> favorites = const [],
    List<CameraDef> cameras = const [],
    List<SavedLook> saved = const [],
  }) {
    final byId = {for (final f in filters) f.id: f};
    final byCamera = {for (final c in cameras) FilterSlot.cameraSlotId(c.id): c};
    final mine = [
      for (final s in saved.reversed)
        // 담긴 필터가 앱에서 빠졌어도 얼굴 효과가 있으면 그것만으로 남긴다. 남는 게 없으면 안 보인다.
        if (s.faceEffect != null || byCamera[s.look] != null || byId[s.look] != null)
          FilterSlot._(
            byCamera[s.look] == null ? byId[s.look] : byId[byCamera[s.look]!.filterId],
            favorite: false,
            camera: byCamera[s.look],
            saved: s,
          ),
    ];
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
        ...mine,
        FilterSlot.original,
        for (final c in cameras) FilterSlot._(byId[c.filterId], favorite: false, camera: c),
        for (final f in favs) FilterSlot._(f, favorite: true),
        for (final f in rest) FilterSlot._(f, favorite: false),
      ]),
      mine.length,
    );
  }

  final List<FilterSlot> slots;

  /// 원본 칸의 자리 (= 저장한 내 효과 수).
  final int originalIndex;

  int get length => slots.length;

  FilterSlot operator [](int index) => slots[index];

  /// 칸 id([FilterSlot.id])의 위치. null 은 원본. 없는 id 도 원본으로 본다.
  int indexOf(String? filterId) {
    if (filterId == null) return originalIndex;
    final i = slots.indexWhere((s) => s.id == filterId);
    return i < 0 ? originalIndex : i;
  }

  /// 끝에서 다음으로 넘어가지 않는다 (순환 없음).
  bool hasNext(int index) => index < slots.length - 1;
  bool hasPrevious(int index) => index > 0;

  /// 카테고리 칩을 눌렀을 때 이동할 첫 칸.
  int firstIndexOfCategory(String categoryId) {
    final i = slots.indexWhere(
      (s) => s.saved == null && s.camera == null && !s.favorite && s.filter?.category == categoryId,
    );
    return i < 0 ? originalIndex : i;
  }
}

/// 필터별·렌즈별 마지막 강도 (설계서 19.5). 앱은 [toJson] 을 그대로 저장한다.
@immutable
class FilterIntensityStore {
  new({Map<String, int> values = const {}, this.frontScale = filterFrontScale})
    : _values = Map.unmodifiable(values);

  factory fromJson(Map<String, Object?> json, {double frontScale = filterFrontScale}) =>
      FilterIntensityStore(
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

  /// 카메라 묶음의 진하기·입자 (0~100, 50 = 정해 둔 값 그대로). 렌즈와 상관없이 하나.
  ({int strength, int grain}) cameraOf(CameraDef camera) => (
    strength: _values[_cameraKey(camera, 'strength')] ?? 50,
    grain: _values[_cameraKey(camera, 'grain')] ?? 50,
  );

  static String _cameraKey(CameraDef c, String what) => '${FilterSlot.cameraSlotId(c.id)}@$what';

  FilterIntensityStore setCamera(CameraDef camera, {int? strength, int? grain}) =>
      FilterIntensityStore(
        values: {
          ..._values,
          _cameraKey(camera, 'strength'): ?strength?.clamp(0, 100),
          _cameraKey(camera, 'grain'): ?grain?.clamp(0, 100),
        },
        frontScale: frontScale,
      );

  FilterIntensityStore resetCamera(CameraDef camera) => FilterIntensityStore(
    values: {..._values}
      ..remove(_cameraKey(camera, 'strength'))
      ..remove(_cameraKey(camera, 'grain')),
    frontScale: frontScale,
  );

  Map<String, int> toJson() => _values;
}
