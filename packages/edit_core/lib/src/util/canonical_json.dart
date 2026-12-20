import 'dart:convert';

/// 키를 정렬한 결정적 JSON. 해시 입력으로만 쓴다.
String canonicalJson(Object? value) => jsonEncode(_sort(value));

Object? _sort(Object? value) {
  if (value is Map) {
    final keys = value.keys.map((k) => k.toString()).toList()..sort();
    return {for (final k in keys) k: _sort(value[k])};
  }
  if (value is List) return [for (final v in value) _sort(v)];
  if (value is double && value == value.roundToDouble()) return value.toInt();
  return value;
}
