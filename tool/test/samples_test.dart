import 'dart:convert';
import 'dart:io';

import 'package:bc_tool/bc_tool.dart';
import 'package:crypto/crypto.dart';
import 'package:test/test.dart';

/// 서버 흉내: 요청을 적어 두고 목록만 돌려준다.
Future<(HttpServer, List<String>)> _server(
  List<Map<String, Object?>> items, {
  int put = 200,
}) async {
  final log = <String>[];
  final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  s.listen((r) async {
    final body = await utf8.decodeStream(r);
    final auth = r.headers.value('authorization');
    log.add('${r.method} ${r.uri.path}${auth == null ? '' : ' $auth'}');
    if (r.method == 'PUT') {
      final j = jsonDecode(body) as Map<String, Object?>;
      log.last += ' ${j['license']} ${j['sort']} ${base64Decode(j['image']! as String).length}';
      r.response.statusCode = put;
    }
    if (r.method == 'GET') r.response.write(jsonEncode({'items': items}));
    await r.response.close();
  });
  return (s, log);
}

void main() {
  late Directory tmp;
  late Repo repo;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('bc_tool_samples');
    repo = Repo(tmp.path);
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  List<SampleSpec> parse(List<Map<String, Object?>> items, [List<String>? errors]) =>
      parseSamples({'samples': items}, errors ?? []);

  test('남의 사진은 출처·찍은 사람이 있어야 하고, 얼굴 표시는 못 한다', () {
    final errors = <String>[];
    parse([
      {
        'id': 'a',
        'license': 'cc0',
        'tags': ['film'],
      },
      {
        'id': 'b',
        'license': 'cc0',
        'tags': ['film'],
        'source': 'https://x',
        'author': 'A',
        'person': 'p',
      },
      {'id': 'c', 'license': 'own'},
      {
        'id': 'c',
        'license': 'own',
        'tags': ['film'],
      },
    ], errors);
    expect(errors, hasLength(5));
    expect(errors.join('\n'), allOf(contains('출처'), contains('찍은 사람'), contains('알아보이는')));
    expect(errors.join('\n'), allOf(contains('tags 나 filters'), contains('같은 id')));
  });

  test('파일이 없거나, 목록에 없거나, 모르는 필터·분류면 오류', () {
    repo.writeBytes('$sampleDir/extra.webp', [1, 2, 3]);
    final e = sampleErrors(
      parse([
        {
          'id': 'a',
          'license': 'own',
          'tags': ['nope'],
          'filters': ['x'],
        },
      ]),
      repo,
      filterIds: {'film_warm'},
      categories: {'film'},
    ).join('\n');
    expect(e, allOf(contains('분류 nope'), contains('필터 x'), contains('파일이 없어요'), contains('extra')));
  });

  test('바뀐 것만 올리고, 앱 전용 사진은 안 올리고, 없앤 것은 지운다', () async {
    final samples = parse([
      {
        'id': 'same',
        'license': 'own',
        'tags': ['film'],
      },
      {
        'id': 'in_app',
        'license': 'pexels',
        'tags': ['film'],
        'source': 'https://x',
        'author': 'A',
      },
      {
        'id': 'moved',
        'license': 'cc0',
        'tags': ['mood'],
        'source': 'https://x',
        'author': 'A',
      },
    ]);
    for (final s in samples) {
      repo.writeBytes(s.path, utf8.encode(s.id));
    }
    String sha(String t) => sha256.convert(utf8.encode(t)).toString();
    Map<String, Object?> now(String id, List<String> tags) => {
      'id': id,
      'sha256': sha(id),
      'tags': tags,
      'filters': <String>[],
      'person': null,
    };
    final (server, log) = await _server([
      now('same', ['film']),
      now('moved', ['film']),
      now('gone', ['film']),
    ]);
    addTearDown(server.close);
    final r = await pushSamples(
      samples: samples,
      repo: repo,
      server: Uri.parse('http://127.0.0.1:${server.port}'),
      adminToken: 't',
    );
    expect(r, (put: 1, removed: 1, same: 1));
    expect(log, [
      'GET /v1/samples',
      'PUT /v1/admin/samples/moved Bearer t cc0 1 5',
      'DELETE /v1/admin/samples/gone Bearer t',
    ]);
  });

  test('올리다 실패하면 멈추고 아무것도 지우지 않는다', () async {
    final samples = parse([
      {
        'id': 'a',
        'license': 'own',
        'tags': ['film'],
      },
    ]);
    repo.writeBytes(samples.single.path, [1]);
    final (server, log) = await _server([
      {'id': 'old', 'sha256': 'x', 'tags': <String>[], 'filters': <String>[], 'person': null},
    ], put: 401);
    addTearDown(server.close);
    await expectLater(
      pushSamples(
        samples: samples,
        repo: repo,
        server: Uri.parse('http://127.0.0.1:${server.port}'),
        adminToken: 't',
      ),
      throwsA(isA<HttpException>()),
    );
    expect(log.where((l) => l.startsWith('DELETE')), isEmpty);
  });

  test('ssot 를 못 읽으면 서버의 견본을 지우지 않고 멈춘다', () async {
    final (server, log) = await _server([
      {'id': 'keep', 'sha256': 'x', 'tags': <String>[], 'filters': <String>[]},
    ]);
    addTearDown(() => server.close(force: true));
    repo
      ..write('ssot/tools.yaml', 'tools: []')
      ..write('ssot/samples.yaml', 'samples: [\n  - 깨진 {');
    final r = await Process.run(
      Platform.resolvedExecutable,
      [
        '--packages=${Repo.find().abs('.dart_tool/package_config.json')}',
        Repo.find().abs('tool/bin/bc_tool.dart'),
        ...['samples', 'push', '--server', 'http://127.0.0.1:${server.port}'],
      ],
      workingDirectory: tmp.path,
      environment: {'BC_ADMIN_TOKEN': 'x', 'no_proxy': '127.0.0.1'},
    );
    expect(r.exitCode, 1, reason: '${r.stdout}${r.stderr}');
    expect('${r.stderr}', contains('서버는 그대로'));
    expect(log, isEmpty, reason: '서버에 아무것도 안 보낸다');
  }, timeout: const Timeout(Duration(minutes: 3))); // 도구를 통째로 새로 켠다.
}
