import 'dart:convert';
import 'dart:io';

import 'package:bc_tool/src/gen/output.dart';
import 'package:bc_tool/src/repo.dart';
import 'package:bc_tool/src/yaml_util.dart';
import 'package:crypto/crypto.dart';
import 'package:image/image.dart' as img;

/// 견본 사진 한 장. 원본 ssot/samples.yaml.
class SampleSpec {
  const new({
    required this.id,
    required this.license,
    required this.tags,
    required this.filters,
    this.person,
    this.source,
    this.author,
  });

  final String id;
  final String license;
  final List<String> tags;
  final List<String> filters;
  final String? person;
  final String? source;
  final String? author;

  /// 서버에 올려도 되는 허락인가 (따로 나눠 주는 것까지 허락된 것만).
  bool get servable => license != 'pexels';

  String get path => '$sampleDir/$id.webp';
}

const sampleDir = 'apps/mobile/assets/samples';
const sampleSide = 360;
final _slug = RegExp(r'^[a-z0-9_]{1,60}$');

List<SampleSpec> parseSamples(Map<String, Object?> doc, List<String> errors) {
  const where = 'samples.yaml';
  final out = <SampleSpec>[];
  final seen = <String>{};
  for (final (i, raw) in Fields(where, doc, errors).objects('samples').indexed) {
    final f = Fields('$where.samples[${raw['id'] ?? i}]', raw, errors)
      ..onlyKeys({'id', 'license', 'tags', 'filters', 'person', 'source', 'author', 'note'});
    final s = SampleSpec(
      id: f.str('id', pattern: _slug),
      license: f.oneOf('license', const ['cc0', 'own', 'pexels']),
      tags: f.strings('tags', optional: true),
      filters: f.strings('filters', optional: true),
      person: f.optStr('person', pattern: _slug),
      source: f.optStr('source', pattern: RegExp('^https://')),
      author: f.optStr('author'),
    );
    if (!seen.add(s.id)) errors.add('${f.where}: 같은 id 가 또 있어요');
    if (s.tags.isEmpty && s.filters.isEmpty) errors.add('${f.where}: tags 나 filters 가 필요해요');
    if (s.license != 'own') {
      if (s.source == null) errors.add('${f.where}.source: 남의 사진은 출처가 필요해요');
      if (s.author == null) errors.add('${f.where}.author: 남의 사진은 찍은 사람이 필요해요');
      if (s.person != null) errors.add('${f.where}.person: 얼굴이 알아보이는 남의 사진은 쓰지 않아요');
    }
    out.add(s);
  }
  return out;
}

/// 목록과 파일이 맞는지: 모르는 필터·분류, 빠지거나 남은 파일, 크기, 촬영 정보.
List<String> sampleErrors(
  List<SampleSpec> samples,
  Repo repo, {
  required Set<String> filterIds,
  required Set<String> categories,
}) {
  if (samples.isEmpty) return const [];
  final errors = <String>[];
  for (final s in samples) {
    for (final t in s.tags.where((t) => !categories.contains(t))) {
      errors.add('samples.yaml.samples[${s.id}]: 없는 필터 분류 $t');
    }
    for (final f in s.filters.where((f) => !filterIds.contains(f))) {
      errors.add('samples.yaml.samples[${s.id}]: 없는 필터 $f');
    }
    if (!repo.exists(s.path)) {
      errors.add('samples.yaml.samples[${s.id}]: 파일이 없어요 (${s.path})');
      continue;
    }
    final bytes = repo.readBytes(s.path);
    final head = String.fromCharCodes(bytes.take(16));
    if (head.endsWith('VP8X') && bytes[20] & 0x0C != 0) {
      errors.add('${s.path}: 촬영 정보(EXIF·XMP)가 들어 있어요');
    }
    final im = img.WebPDecoder().startDecode(bytes);
    if (im?.width != sampleSide || im?.height != sampleSide) {
      errors.add('${s.path}: $sampleSide 정사각 WebP 여야 해요 (${im?.width}×${im?.height})');
    }
  }
  final known = {for (final s in samples) '${s.id}.webp'};
  for (final path in repo.list(sampleDir)) {
    final name = path.split('/').last;
    if (!known.contains(name)) errors.add('$sampleDir/$name: samples.yaml 에 없는 사진이에요');
  }
  return errors;
}

List<GenFile> sampleFiles(List<SampleSpec> samples) {
  if (samples.isEmpty) return const [];
  final src = ['ssot/samples.yaml'];
  String list(List<String> v) => '[${v.map(dartStr).join(', ')}]';
  final b = StringBuffer(dartHeader(src))
    ..writeln("import 'package:beautychange/features/samples/sample.dart';")
    ..writeln()
    ..writeln('/// 앱 안에 든 견본. 파일 = `assets/samples/<id>.webp`.')
    ..writeln('const bundledSamples = <Sample>[');
  for (final s in samples) {
    final args = [
      'id: ${dartStr(s.id)}',
      if (s.tags.isNotEmpty) 'tags: ${list(s.tags)}',
      if (s.filters.isNotEmpty) 'filters: ${list(s.filters)}',
      if (s.person != null) 'person: ${dartStr(s.person!)}',
    ];
    b.writeln('  Sample(${args.join(', ')}),');
  }
  b.writeln('];');
  return [GenFile('apps/mobile/lib/features/samples/samples.g.dart', '$b', sources: src)];
}

/// 서버에 올릴 것과 지울 것. 이미 같은 사진·같은 정보면 다시 올리지 않는다.
/// 한 장이라도 실패하면 멈춘다 (지우기는 다 올린 뒤에만).
Future<({int put, int removed, int same})> pushSamples({
  required List<SampleSpec> samples,
  required Repo repo,
  required Uri server,
  required String adminToken,
  HttpClient? client,
}) async {
  final http = client ?? HttpClient();
  Future<String> send(String method, String path, {Object? body}) async {
    final req = await http.openUrl(method, server.resolve(path));
    if (method != 'GET') req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $adminToken');
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode(body)));
    }
    final res = await req.close();
    final text = await utf8.decodeStream(res);
    if (res.statusCode ~/ 100 != 2) throw HttpException('$method $path → ${res.statusCode} $text');
    return text;
  }

  try {
    final now = {
      for (final j
          in (jsonDecode(await send('GET', '/v1/samples')) as Map<String, Object?>)['items']!
              as List<Object?>)
        if (j case {'id': final String id}) id: j as Map<String, Object?>,
    };
    var put = 0;
    var same = 0;
    final want = samples.where((s) => s.servable).toList();
    for (final (i, s) in want.indexed) {
      final bytes = repo.readBytes(s.path);
      final old = now.remove(s.id);
      final unchanged =
          old != null &&
          old['sha256'] == sha256.convert(bytes).toString() &&
          jsonEncode([old['tags'], old['filters'], old['person']]) ==
              jsonEncode([s.tags, s.filters, s.person]);
      if (unchanged) {
        same++;
        continue;
      }
      await send(
        'PUT',
        '/v1/admin/samples/${s.id}',
        body: {
          'image': base64Encode(bytes),
          'tags': s.tags,
          'filters': s.filters,
          'person': s.person,
          'license': s.license,
          'source_url': s.source,
          'author': s.author,
          'sort': i,
        },
      );
      put++;
    }
    for (final id in now.keys) {
      await send('DELETE', '/v1/admin/samples/$id');
    }
    return (put: put, removed: now.length, same: same);
  } finally {
    if (client == null) http.close();
  }
}
