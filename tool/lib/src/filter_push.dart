import 'dart:convert';
import 'dart:io';

import 'package:bc_tool/src/lut/lut3d.dart';
import 'package:bc_tool/src/lut/lut_commands.dart';
import 'package:bc_tool/src/lut/verify.dart';
import 'package:bc_tool/src/repo.dart';
import 'package:bc_tool/src/ssot.dart';
import 'package:crypto/crypto.dart';

/// 서버로 내는 필터(ship: server)의 목록 한 줄 (ADR 0071). 앱 parseFilterDrop 이 읽는 모양.
Map<String, Object?> filterManifestItem(FilterSpec f) => {
  'id': f.id,
  'version': f.version,
  'category': f.category,
  'name': f.names,
  'intensity': {'rear': f.rear, 'front': ?f.front},
  'sha256': f.sha256,
  'front_sha256': ?f.frontSha256,
  if (f.effects.isNotEmpty) 'effects': f.effects,
  'sparkle_style': ?f.sparkleStyle,
  'sparkle_source': ?f.sparkleSource,
  if (f.tonal) 'tonal': true,
  'skin_protect': f.skinProtect,
  if (f.hidden) 'hidden': true,
};

/// 올리기 전에 막을 것: 지문이 없거나 파일과 다르거나, 원본과 다르거나, 승인 기준을 못 넘는 색표.
List<String> filterPushProblems(Ssot s) {
  final problems = <String>[];
  final server = s.filters.filters.where((f) => f.server).toList();
  final gates = FilterGates.fromYaml(s.gates);
  final stale = staleLuts(s).toSet();
  for (final f in server) {
    for (final l in s.filters.lutsOf(f)) {
      if (!s.repo.exists(l.path)) {
        problems.add('${l.id}: ${l.path} 이 없어요 (bc_tool lut bake)');
        continue;
      }
      final bytes = s.repo.readBytes(l.path);
      if (l.sha256 != sha256.convert(bytes).toString()) {
        problems.add('${l.id}: 지문이 파일과 달라요 (bc_tool lut pack)');
      }
      if (stale.contains(l.id)) problems.add('${l.id}: 원본과 색표가 달라요 (bc_tool lut bake · pack)');
      for (final failure in verifyFilterLut(f, gates, Lut3D.fromPng(bytes), l.intensity).failures) {
        problems.add('${l.id}: 승인 기준 $failure');
      }
    }
  }
  return problems;
}

/// 서버 필터를 우리 서버에 맞춘다: 없는 색표를 올리고, 목록이 달라졌으면 새 판을 낸다.
///
/// 판 번호는 서버 것 + 1. 전에 낸 필터를 ssot 에서 지웠으면 서버가 거절한다(숨기려면 그대로 두고 서버에서 hidden).
Future<({int luts, int version, bool changed})> pushFilters({
  required List<FilterSpec> filters,
  required Repo repo,
  required Uri server,
  required String adminToken,
  HttpClient? client,
}) async {
  final http = client ?? HttpClient();
  Future<(int, String)> send(String method, String path, {List<int>? bytes, Object? json}) async {
    final req = await http.openUrl(method, server.resolve(path));
    if (method != 'GET') req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $adminToken');
    if (bytes != null) {
      req.headers.contentType = ContentType('image', 'png');
      req.add(bytes);
    } else if (json != null) {
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode(json)));
    }
    final res = await req.close();
    final text = await utf8.decodeStream(res);
    return (res.statusCode, text);
  }

  Never fail(String what, int code, String text) => throw HttpException('$what → $code $text');

  try {
    final (code, text) = await send('GET', '/v1/filters');
    if (code != 200) fail('GET /v1/filters', code, text);
    final now = jsonDecode(text) as Map<String, Object?>;
    final nowVersion = now['version']! as int;

    final mine = filters.where((f) => f.server).toList();
    var luts = 0;
    for (final f in mine) {
      final paths = [f.lutFile, ?f.frontLutFile];
      final hashes = [f.sha256, ?f.frontSha256];
      for (final (i, path) in paths.indexed) {
        final file = '/v1/luts/${hashes[i]}.png';
        final (got, _) = await send('GET', file);
        if (got == 200) continue;
        final (put, body) = await send(
          'PUT',
          '/v1/admin/luts/${hashes[i]}.png',
          bytes: repo.readBytes(path),
        );
        if (put ~/ 100 != 2) fail('PUT $file', put, body);
        luts++;
      }
    }

    final items = [for (final f in mine) filterManifestItem(f)];
    // 서버가 숨긴 표시(hidden)는 서버의 것을 그대로 둔다.
    final hidden = {
      for (final f in (now['filters']! as List<Object?>).cast<Map<String, Object?>>())
        if (f['hidden'] == true) f['id'],
    };
    for (final item in items) {
      if (hidden.contains(item['id'])) item['hidden'] = true;
    }
    if (jsonEncode(items) == jsonEncode(now['filters'])) {
      return (luts: luts, version: nowVersion, changed: false);
    }
    final version = nowVersion + 1;
    final (put, body) = await send(
      'PUT',
      '/v1/admin/filters',
      json: {'version': version, 'filters': items},
    );
    if (put ~/ 100 != 2) fail('PUT /v1/admin/filters', put, body);
    return (luts: luts, version: version, changed: true);
  } finally {
    if (client == null) http.close();
  }
}
