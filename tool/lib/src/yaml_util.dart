import 'package:yaml/yaml.dart';

/// YAML 을 일반 Dart 값(`Map<String, Object?>`, `List<Object?>`)으로 바꾼다.
Object? plain(Object? node) {
  if (node is YamlMap) {
    return <String, Object?>{for (final e in node.entries) e.key.toString(): plain(e.value)};
  }
  if (node is YamlList) return [for (final v in node) plain(v)];
  return node;
}

Map<String, Object?> loadYamlMap(String source, {String? sourceUrl}) {
  final doc = loadYaml(source, sourceUrl: sourceUrl == null ? null : Uri.parse(sourceUrl));
  final value = plain(doc);
  if (value is! Map<String, Object?>) {
    throw FormatException('최상위가 맵이 아니에요', sourceUrl);
  }
  return value;
}

/// 스키마 검사 도우미. 틀린 값은 [errors] 에 쌓고 안전한 기본값을 돌려준다.
class Fields {
  new(this.where, this.map, this.errors);

  final String where;
  final Map<String, Object?> map;
  final List<String> errors;

  void _err(String key, String message) => errors.add('$where.$key: $message');

  void onlyKeys(Set<String> allowed) {
    for (final k in map.keys) {
      if (!allowed.contains(k)) errors.add('$where: 모르는 필드 "$k"');
    }
  }

  String str(String key, {RegExp? pattern}) {
    final v = map[key];
    if (v is! String || v.isEmpty) {
      _err(key, '문자열이 필요해요');
      return '';
    }
    if (pattern != null && !pattern.hasMatch(v)) _err(key, '"$v" 형식이 맞지 않아요 (${pattern.pattern})');
    return v;
  }

  String? optStr(String key, {RegExp? pattern}) {
    if (map[key] == null) return null;
    return str(key, pattern: pattern);
  }

  String oneOf(String key, Iterable<String> values, {String? fallback}) {
    final v = map[key];
    if (v == null && fallback != null) return fallback;
    if (v is! String || !values.contains(v)) {
      _err(key, '${values.join(' | ')} 중 하나여야 해요 (지금: $v)');
      return fallback ?? values.first;
    }
    return v;
  }

  bool flag(String key, {bool? fallback}) {
    final v = map[key];
    if (v == null && fallback != null) return fallback;
    if (v is! bool) {
      _err(key, 'true 또는 false 가 필요해요');
      return fallback ?? false;
    }
    return v;
  }

  int integer(String key, {int? min, int? max, int? fallback}) {
    final v = map[key];
    if (v == null && fallback != null) return fallback;
    if (v is! int) {
      _err(key, '정수가 필요해요');
      return fallback ?? 0;
    }
    if ((min != null && v < min) || (max != null && v > max)) {
      _err(key, '$v 는 ${min ?? '-∞'}~${max ?? '∞'} 범위 밖이에요');
    }
    return v;
  }

  int? optInt(String key, {int? min, int? max}) =>
      map[key] == null ? null : integer(key, min: min, max: max);

  double number(String key) {
    final v = map[key];
    if (v is! num) {
      _err(key, '숫자가 필요해요');
      return 0;
    }
    return v.toDouble();
  }

  Map<String, Object?> obj(String key, {bool optional = false}) {
    final v = map[key];
    if (v == null && optional) return const {};
    if (v is! Map<String, Object?>) {
      _err(key, '맵이 필요해요');
      return const {};
    }
    return v;
  }

  Map<String, Object?>? optObj(String key) => map[key] == null ? null : obj(key);

  List<Object?> list(String key, {bool optional = false}) {
    final v = map[key];
    if (v == null && optional) return const [];
    if (v is! List<Object?>) {
      _err(key, '목록이 필요해요');
      return const [];
    }
    return v;
  }

  List<String> strings(String key, {bool optional = false}) => [
    for (final v in list(key, optional: optional))
      if (v is String) v else '${v ?? ''}',
  ];

  List<Map<String, Object?>> objects(String key, {bool optional = false}) {
    final out = <Map<String, Object?>>[];
    final items = list(key, optional: optional);
    for (var i = 0; i < items.length; i++) {
      final v = items[i];
      if (v is Map<String, Object?>) {
        out.add(v);
      } else {
        _err('$key[$i]', '맵이 필요해요');
      }
    }
    return out;
  }
}

/// snake_case / dotted.id → lowerCamelCase.
String camel(String s) {
  final parts = s.split(RegExp(r'[_.\-]')).where((e) => e.isNotEmpty).toList();
  if (parts.isEmpty) return s;
  return parts.first + parts.skip(1).map(pascalWord).join();
}

String pascal(String s) {
  final c = camel(s);
  return c.isEmpty ? c : c[0].toUpperCase() + c.substring(1);
}

String pascalWord(String w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1);

const dartReserved = {
  'abstract',
  'as',
  'assert',
  'async',
  'await',
  'base',
  'break',
  'case',
  'catch',
  'class',
  'const',
  'continue',
  'covariant',
  'default',
  'deferred',
  'do',
  'dynamic',
  'else',
  'enum',
  'export',
  'extends',
  'extension',
  'external',
  'factory',
  'false',
  'final',
  'finally',
  'for',
  'Function',
  'get',
  'hide',
  'if',
  'implements',
  'import',
  'in',
  'interface',
  'is',
  'late',
  'library',
  'mixin',
  'new',
  'null',
  'of',
  'on',
  'operator',
  'part',
  'required',
  'rethrow',
  'return',
  'sealed',
  'set',
  'show',
  'static',
  'super',
  'switch',
  'sync',
  'this',
  'throw',
  'true',
  'try',
  'type',
  'typedef',
  'var',
  'void',
  'when',
  'while',
  'with',
  'yield',
};

/// Dart 식별자로 안전한 이름. 예약어와 숫자 시작을 피한다.
String safeIdent(String s) {
  var c = camel(s);
  if (RegExp('^[0-9]').hasMatch(c)) c = 'v$c';
  return dartReserved.contains(c) ? '${c}Value' : c;
}

/// Dart 문자열 리터럴 (작은따옴표).
String dartStr(String s) =>
    "'${s.replaceAll(r'\', r'\\').replaceAll("'", r"\'").replaceAll(r'$', r'\$').replaceAll('\n', r'\n')}'";

/// Dart 값 리터럴 (int, double, bool, String, null).
String dartLit(Object? v) => switch (v) {
  null => 'null',
  final String s => dartStr(s),
  final bool b => '$b',
  final int i => '$i',
  final double d => d == d.roundToDouble() ? '${d.toInt()}.0' : '$d',
  _ => throw ArgumentError('리터럴로 쓸 수 없는 값: $v'),
};
