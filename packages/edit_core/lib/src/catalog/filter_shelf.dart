import 'package:edit_core/src/catalog/filter_def.dart';
import 'package:edit_core/src/gen/filters.g.dart';
import 'package:meta/meta.dart';

/// 앱이 쓰는 필터 목록 = 앱 안 필터 + 서버에서 받은 필터 (ADR 0071).
///
/// 앱을 켤 때 [install] 로 한 번 정하고 그 뒤로는 바뀌지 않는다. 그래서 필터 띠·편집기·저장이
/// 같은 목록을 보고, 쓰는 중에 필터가 사라지거나 순서가 바뀌지 않는다. 새로 받은 필터는 다음에 켤 때 보인다.
abstract final class FilterShelf {
  static List<FilterDef> _all = builtInFilters;
  static List<FilterDef> _shown = builtInFilters;
  static Map<String, FilterDef> _byId = {for (final f in builtInFilters) f.id: f};

  /// 숨긴 것까지 전부. 예전 작업을 다시 그릴 때 쓴다.
  static List<FilterDef> get all => _all;

  /// 새로 고를 수 있는 필터 (띠·고르는 판).
  static List<FilterDef> get shown => _shown;

  static FilterDef? byId(String? id) => id == null ? null : _byId[id];

  /// 받은 필터의 [lang] 이름. 앱 안 필터나 모르는 id 면 null.
  static String? nameOf(String id, String lang) => _byId[id]?.nameIn(lang);

  /// 받은 필터를 앱 안 필터에 끼운다. 같은 카테고리 맨 앞에 둔다(새 필터가 눈에 띄게).
  ///
  /// 앱 안 필터와 id 가 겹치거나 없는 카테고리면 넣지 않는다 (parseFilterDrop 이 이미 거른다).
  static void install(Iterable<FilterDef> downloaded) {
    final builtIn = {for (final f in builtInFilters) f.id};
    final cats = {for (final c in builtInFilterCategories) c.id};
    final byCat = <String, List<FilterDef>>{};
    final seen = <String>{};
    for (final d in downloaded) {
      if (!d.downloaded || builtIn.contains(d.id) || !cats.contains(d.category)) continue;
      if (!seen.add(d.id)) continue;
      (byCat[d.category] ??= []).add(d);
    }
    final all = <FilterDef>[];
    for (final f in builtInFilters) {
      final mine = byCat.remove(f.category);
      if (mine != null) all.addAll(mine);
      all.add(f);
    }
    _all = List.unmodifiable(all);
    _shown = List.unmodifiable(all.where((f) => !f.hidden));
    _byId = {for (final f in all) f.id: f};
  }

  /// 시험이 앞 시험에서 넣은 필터를 지운다.
  @visibleForTesting
  static void reset() => install(const []);
}

/// 서버 필터 목록 한 장 (GET /v1/filters).
typedef FilterDrop = ({int version, List<FilterDef> filters, List<String> skipped});

final _idPattern = RegExp(r'^[a-z]+_[a-z0-9_]+$');
final _versionPattern = RegExp(r'^\d+\.\d+$');
final _shaPattern = RegExp(r'^[0-9a-f]{64}$');

/// 받은 필터 목록을 읽는다. 틀린 항목은 그 하나만 빼고 skipped 에 이유를 남긴다.
///
/// 앱이 그릴 수 없는 값(모르는 효과·카테고리·반짝이, 앱 안 필터와 같은 id)은 받지 않는다 —
/// 서버가 앱보다 새 값을 보내도 앱이 깨지지 않게.
FilterDrop parseFilterDrop(Object? json) {
  if (json is! Map<String, Object?>) throw const FormatException('필터 목록이 맵이 아니에요');
  final version = json['version'];
  final list = json['filters'];
  if (version is! int || version < 0) throw const FormatException('version 이 없어요');
  if (list is! List<Object?>) throw const FormatException('filters 가 목록이 아니에요');
  final builtIn = {for (final f in builtInFilters) f.id};
  final cats = {for (final c in builtInFilterCategories) c.id};
  final out = <FilterDef>[];
  final skipped = <String>[];
  final seen = <String>{};
  for (final item in list) {
    try {
      final f = _parseOne(item, cats);
      if (builtIn.contains(f.id)) throw FormatException('${f.id}: 앱 안 필터와 id 가 같아요');
      if (!seen.add(f.id)) throw FormatException('${f.id}: id 가 두 번 나와요');
      out.add(f);
    } on FormatException catch (e) {
      skipped.add(e.message);
    }
  }
  return (version: version, filters: out, skipped: skipped);
}

FilterDef _parseOne(Object? item, Set<String> cats) {
  if (item is! Map<String, Object?>) throw const FormatException('항목이 맵이 아니에요');
  final id = item['id'];
  if (id is! String || !_idPattern.hasMatch(id)) throw FormatException('id 가 이상해요: $id');
  Never bad(String what) => throw FormatException('$id: $what');
  String str(String k, RegExp p) {
    final v = item[k];
    if (v is! String || !p.hasMatch(v)) bad('$k 가 이상해요');
    return v;
  }

  int pct(Object? v, String k) {
    if (v is! int || v < 0 || v > 100) bad('$k 는 0~100');
    return v;
  }

  final version = str('version', _versionPattern);
  final category = item['category'];
  if (category is! String || !cats.contains(category)) bad('모르는 카테고리 $category');
  if (!id.startsWith('${category}_')) bad('id 가 카테고리 이름으로 시작하지 않아요');

  final rawNames = item['name'];
  if (rawNames is! Map<String, Object?>) bad('name 이 없어요');
  final names = <String, String>{};
  for (final e in rawNames.entries) {
    final v = e.value;
    if (v is! String || v.trim().isEmpty || v.runes.length > 20) bad('name.${e.key} 가 이상해요');
    names[e.key] = v;
  }
  if (!names.containsKey('ko')) bad('한국어 이름이 없어요');

  final intensity = item['intensity'];
  if (intensity is! Map<String, Object?>) bad('intensity 가 없어요');
  final rear = pct(intensity['rear'], 'intensity.rear');
  final front = intensity['front'] == null ? null : pct(intensity['front'], 'intensity.front');

  final sha = str('sha256', _shaPattern);
  final frontSha = item['front_sha256'] == null ? null : str('front_sha256', _shaPattern);

  final effects = <String, int>{};
  final rawEffects = item['effects'] ?? const <String, Object?>{};
  if (rawEffects is! Map<String, Object?>) bad('effects 가 맵이 아니에요');
  for (final e in rawEffects.entries) {
    if (!filterEffectNames.contains(e.key)) bad('모르는 효과 ${e.key}');
    effects[e.key] = pct(e.value, 'effects.${e.key}');
  }
  String? oneOf(String k, List<String> values) {
    final v = item[k];
    if (v == null) return null;
    if (v is! String || !values.contains(v)) bad('모르는 $k $v');
    if (!effects.containsKey('sparkle')) bad('$k 는 sparkle 효과와 함께 써요');
    return v;
  }

  final tonal = item['tonal'] ?? false;
  final hidden = item['hidden'] ?? false;
  if (tonal is! bool || hidden is! bool) bad('tonal·hidden 은 true/false');
  final skin = pct(item['skin_protect'] ?? 0, 'skin_protect');
  if (tonal && skin != 0) bad('흑백 필터는 skin_protect 0');

  return FilterDef(
    id: id,
    version: version,
    category: category,
    label: '',
    rearIntensity: rear,
    frontIntensity: front,
    skinProtect: skin,
    effects: effects,
    sparkleStyle: oneOf('sparkle_style', filterSparkleStyles),
    sparkleSource: oneOf('sparkle_source', filterSparkleSources),
    tonal: tonal,
    sha256: sha,
    frontSha256: frontSha,
    names: names,
    downloaded: true,
    hidden: hidden,
  );
}
