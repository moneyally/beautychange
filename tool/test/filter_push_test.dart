import 'dart:convert';
import 'dart:io';

import 'package:bc_tool/bc_tool.dart';
import 'package:test/test.dart';

const _a = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const _b = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';

Map<String, Object?> _yaml(List<Map<String, Object?>> filters) => {
  'lut_size': 33,
  'front_scale': 0.8,
  'skin_protect_default': 40,
  'categories': [
    {'id': 'season', 'label': 'filterCatSeason'},
  ],
  'filters': filters,
};

Map<String, Object?> _server(String id, {Object? name, String? label, String sha = _a}) => {
  'id': id,
  'version': '1.0',
  'category': 'season',
  'ship': 'server',
  'name': ?name,
  'label': ?label,
  'intensity': {'rear': 70},
  'sha256': sha,
};

/// 서버 흉내: 요청을 적어 두고, 가진 색표·목록으로 답한다.
Future<(HttpServer, List<String>)> _fake({
  Map<String, Object?> manifest = const {'version': 0, 'filters': <Object?>[]},
  Set<String> luts = const {},
}) async {
  final log = <String>[];
  final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  s.listen((r) async {
    final body = await r.fold<List<int>>([], (a, b) => a..addAll(b));
    final auth = r.headers.value('authorization');
    log.add('${r.method} ${r.uri.path}${auth == null ? '' : ' $auth'}');
    if (r.method == 'GET' && r.uri.path == '/v1/filters') {
      r.response.write(jsonEncode(manifest));
    } else if (r.method == 'GET') {
      final sha = r.uri.pathSegments.last.replaceAll('.png', '');
      r.response.statusCode = luts.contains(sha) ? 200 : 404;
    } else if (r.uri.path == '/v1/admin/filters') {
      final j = jsonDecode(utf8.decode(body)) as Map<String, Object?>;
      log.last += ' v${j['version']} ${jsonEncode(j['filters'])}';
    } else {
      log.last += ' ${body.length}';
      r.response.statusCode = 204;
    }
    await r.response.close();
  });
  return (s, log);
}

void main() {
  group('서버 필터 (ship: server)', () {
    test('이름은 두 언어로, 문구 길이 안에, 앱 문구(label)는 쓰지 않는다', () {
      final errors = <String>[];
      final spec = FiltersSpec.parse(
        _yaml([
          _server('season_first_snow', name: {'ko': '첫눈', 'en': 'First Snow'}),
          _server('season_too_long', name: {'ko': '아주아주아주아주긴이름이에요', 'en': 'Long'}),
          _server('season_no_en', name: {'ko': '눈'}),
          _server('season_label', name: {'ko': '눈', 'en': 'S'}, label: 'filterX'),
          {
            ..._server('season_app'),
            'ship': 'app',
            'label': 'filterSeasonApp',
            'name': {'ko': 'x'},
          },
        ]),
        errors,
      );
      final text = errors.join('\n');
      expect(text, contains('season_too_long'));
      expect(text, contains('season_no_en'));
      expect(text, contains('season_label'));
      expect(text, contains('season_app'));
      expect(text, isNot(contains('season_first_snow')));
      final snow = spec.filters.first;
      expect(snow.server, isTrue);
      expect(snow.names, {'ko': '첫눈', 'en': 'First Snow'});
      expect(snow.lutFile, '$serverLutDir/season_first_snow_v1.0.png');
      expect(filterManifestItem(snow), {
        'id': 'season_first_snow',
        'version': '1.0',
        'category': 'season',
        'name': {'ko': '첫눈', 'en': 'First Snow'},
        'intensity': {'rear': 70},
        'sha256': _a,
        'skin_protect': 40,
      });
    });

    late Directory tmp;
    late Repo repo;
    setUp(() {
      tmp = Directory.systemTemp.createTempSync('bc_tool_filters');
      repo = Repo(tmp.path);
    });
    tearDown(() => tmp.deleteSync(recursive: true));

    List<FilterSpec> specs() {
      final spec = FiltersSpec.parse(
        _yaml([
          _server('season_a', name: {'ko': '가', 'en': 'A'}),
          _server('season_b', name: {'ko': '나', 'en': 'B'}, sha: _b),
        ]),
        [],
      );
      for (final f in spec.filters) {
        repo.writeBytes(f.lutFile, [1, 2, 3]);
      }
      return spec.filters;
    }

    test('없는 색표만 올리고 새 목록 판을 낸다', () async {
      final filters = specs();
      final (server, log) = await _fake(
        manifest: {'version': 4, 'filters': <Object?>[]},
        luts: {_a},
      );
      addTearDown(server.close);
      final r = await pushFilters(
        filters: filters,
        repo: repo,
        server: Uri.parse('http://127.0.0.1:${server.port}'),
        adminToken: 't',
      );
      expect(r, (luts: 1, version: 5, changed: true));
      expect(log.where((l) => l.startsWith('PUT /v1/admin/luts')), [
        'PUT /v1/admin/luts/$_b.png Bearer t 3',
      ]);
      expect(log.last, startsWith('PUT /v1/admin/filters Bearer t v5 '));
    });

    test('목록이 같으면 새 판을 내지 않고, 서버가 숨긴 표시는 지키는 것으로 본다', () async {
      final filters = specs();
      final items = [for (final f in filters) filterManifestItem(f)];
      items.last['hidden'] = true;
      final (server, log) = await _fake(manifest: {'version': 7, 'filters': items}, luts: {_a, _b});
      addTearDown(server.close);
      final r = await pushFilters(
        filters: filters,
        repo: repo,
        server: Uri.parse('http://127.0.0.1:${server.port}'),
        adminToken: 't',
      );
      expect(r, (luts: 0, version: 7, changed: false));
      expect(log.where((l) => l.startsWith('PUT')), isEmpty);
    });
  });
}
