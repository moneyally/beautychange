import 'dart:convert';
import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:bc_tool/bc_tool.dart';

Future<void> main(List<String> args) async {
  final runner = CommandRunner<int>('bc_tool', '뷰티체인지 SSOT 생성·검사·LUT 도구')
    ..addCommand(GenCommand())
    ..addCommand(CheckCommand())
    ..addCommand(LutCommand())
    ..addCommand(SamplesCommand())
    ..addCommand(FiltersCommand());
  try {
    exitCode = await runner.run(args) ?? 0;
  } on UsageException catch (e) {
    stderr.writeln(e);
    exitCode = 64;
  }
}

void _report(Issues issues) {
  for (final w in issues.warnings) {
    stdout.writeln('경고  $w');
  }
  for (final e in issues.errors) {
    stderr.writeln('오류  $e');
  }
}

class GenCommand extends Command<int> {
  @override
  String get name => 'gen';

  @override
  String get description => 'ssot/ 에서 코드·플랫폼 설정을 다시 만든다';

  @override
  int run() {
    final s = Ssot.load(Repo.find());
    final issues = Issues();
    for (final e in s.schemaErrors) {
      issues.error('schema', e);
    }
    if (!issues.ok) {
      _report(issues);
      return 1;
    }
    final out = Materializer(s.repo, issues).materialize(allGenerated(s));
    var changed = 0;
    for (final e in out.entries) {
      if (s.repo.readOrNull(e.key) == e.value) continue;
      s.repo.write(e.key, e.value);
      stdout.writeln('생성  ${e.key}');
      changed++;
    }
    _report(issues);
    stdout.writeln(changed == 0 ? '바뀐 생성물 없음' : '생성물 $changed개 갱신');
    return issues.ok ? 0 : 1;
  }
}

class CheckCommand extends Command<int> {
  new() {
    argParser.addFlag('release', help: '출시 전 검사 (LUT 해시·필터 승인 기준 포함)');
  }

  @override
  String get name => 'check';

  @override
  String get description => 'SSOT·문구·권한·생성물 검사. 오류가 있으면 종료 코드 1';

  @override
  int run() {
    final s = Ssot.load(Repo.find());
    final issues = Issues();
    runChecks(s, issues, release: argResults!.flag('release'), generated: allGenerated(s));
    _report(issues);
    stdout.writeln(
      issues.ok ? '검사 통과 (경고 ${issues.warnings.length})' : '오류 ${issues.errors.length}개',
    );
    return issues.ok ? 0 : 1;
  }
}

class LutCommand extends Command<int> {
  new() {
    addSubcommand(_LutBake());
    addSubcommand(_LutPack());
    addSubcommand(_LutVerify());
    addSubcommand(_LutImport());
    addSubcommand(_LutIdentity());
  }

  @override
  String get name => 'lut';

  @override
  String get description => '필터 LUT 굽기·가져오기·검사';
}

class _LutBake extends Command<int> {
  new() {
    argParser.addOption('id', help: '이 필터만');
  }

  @override
  String get name => 'bake';

  @override
  String get description => 'design/filters 의 레시피·.cube 로 LUT PNG(16비트) 를 만든다';

  @override
  int run() {
    final files = bakeRecipes(Ssot.load(Repo.find()), only: argResults!.option('id'));
    for (final f in files) {
      stdout.writeln('구움  $f');
    }
    return 0;
  }
}

class _LutPack extends Command<int> {
  @override
  String get name => 'pack';

  @override
  String get description => 'LUT 해시를 ssot/filters.yaml 에 적는다';

  @override
  int run() {
    final changed = packHashes(Ssot.load(Repo.find()));
    stdout.writeln(changed.isEmpty ? '바뀐 해시 없음' : '해시 갱신: ${changed.join(', ')}');
    return 0;
  }
}

class _LutVerify extends Command<int> {
  new() {
    argParser.addOption('id', help: '이 필터만');
  }

  @override
  String get name => 'verify';

  @override
  String get description => '필터 승인 기준(설계서 19.4) 검사표';

  @override
  int run() {
    var failed = 0;
    final s = Ssot.load(Repo.find());
    final only = argResults!.option('id');
    for (final (id, r) in verifyAll(s, only: only)) {
      stdout.writeln('${r.ok ? '통과' : '실패'}  $id  ${r.summary()}');
      for (final f in r.failures) {
        stdout.writeln('      - $f');
      }
      if (!r.ok) failed++;
    }
    for (final id in staleLuts(s, only: only)) {
      stdout.writeln('실패  $id  원본(design/filters)과 색표가 달라요 → lut bake · lut pack');
      failed++;
    }
    return failed == 0 ? 0 : 1;
  }
}

class _LutImport extends Command<int> {
  new() {
    argParser.addOption('id', mandatory: true, help: '저장할 레시피 id (design/filters/{id}.cube)');
  }

  @override
  String get name => 'import';

  @override
  String get description => '.cube 파일을 design/filters/{id}.cube 로 복사한다. 이후 lut bake';

  @override
  int run() {
    final rest = argResults!.rest;
    if (rest.length != 1) throw UsageException('.cube 파일 경로를 하나 주세요', usage);
    final repo = Repo.find();
    final text = File(rest.single).readAsStringSync();
    parseCube(text); // 형식 검사
    repo.write('design/filters/${argResults!.option('id')}.cube', text);
    stdout.writeln('가져옴  design/filters/${argResults!.option('id')}.cube');
    return 0;
  }
}

class _LutIdentity extends Command<int> {
  new() {
    argParser
      ..addOption('out', mandatory: true)
      ..addOption('size', defaultsTo: '33');
  }

  @override
  String get name => 'identity';

  @override
  String get description => '색을 바꾸지 않는 LUT PNG (색보정 툴에서 시작점으로 쓴다)';

  @override
  int run() {
    writeIdentity(Repo.find(), argResults!.option('out')!, int.parse(argResults!.option('size')!));
    return 0;
  }
}

class SamplesCommand extends Command<int> {
  new() {
    addSubcommand(_SamplesPush());
  }

  @override
  String get name => 'samples';

  @override
  String get description => '견본 사진 (ssot/samples.yaml)';
}

class _SamplesPush extends Command<int> {
  new() {
    argParser.addOption('server', mandatory: true, help: '서버 주소, 예: https://api.example.com');
  }

  @override
  String get name => 'push';

  @override
  String get description => '견본을 우리 서버에 맞춘다. 운영자 토큰은 환경 변수 BC_ADMIN_TOKEN';

  @override
  Future<int> run() async {
    final token = Platform.environment['BC_ADMIN_TOKEN'] ?? '';
    if (token.isEmpty) {
      stderr.writeln('BC_ADMIN_TOKEN 이 없어요');
      return 64;
    }
    final server = Uri.parse(argResults!.option('server')!);
    final local = const {'localhost', '127.0.0.1'}.contains(server.host);
    if (server.scheme != 'https' && !local) {
      stderr.writeln('토큰이 새지 않게 https 주소만 받아요');
      return 64;
    }
    final s = Ssot.load(Repo.find());
    // 못 읽은 파일은 빈 목록이 된다 → 그대로 맞추면 서버의 견본을 다 지운다.
    if (s.schemaErrors.isNotEmpty || s.samples.isEmpty) {
      s.schemaErrors.forEach(stderr.writeln);
      stderr.writeln('ssot 가 틀렸거나 견본이 하나도 없어서 멈췄어요. 서버는 그대로예요');
      return 1;
    }
    final r = await pushSamples(
      samples: s.samples,
      repo: s.repo,
      server: server,
      adminToken: token,
    );
    stdout.writeln('올림 ${r.put} · 그대로 ${r.same} · 지움 ${r.removed}');
    return 0;
  }
}

class FiltersCommand extends Command<int> {
  new() {
    addSubcommand(_FiltersPush());
    addSubcommand(_FiltersDrop());
  }

  @override
  String get name => 'filters';

  @override
  String get description => '서버로 내는 필터 (ssot/filters.yaml 의 ship: server, ADR 0071)';
}

class _FiltersPush extends Command<int> {
  new() {
    argParser.addOption('server', mandatory: true, help: '서버 주소, 예: https://api.example.com');
  }

  @override
  String get name => 'push';

  @override
  String get description => '서버 필터의 색표와 목록을 우리 서버에 맞춘다. 운영자 토큰은 환경 변수 BC_ADMIN_TOKEN';

  @override
  Future<int> run() async {
    final token = Platform.environment['BC_ADMIN_TOKEN'] ?? '';
    if (token.isEmpty) {
      stderr.writeln('BC_ADMIN_TOKEN 이 없어요');
      return 64;
    }
    final server = Uri.parse(argResults!.option('server')!);
    final local = const {'localhost', '127.0.0.1'}.contains(server.host);
    if (server.scheme != 'https' && !local) {
      stderr.writeln('토큰이 새지 않게 https 주소만 받아요');
      return 64;
    }
    final s = Ssot.load(Repo.find());
    final problems = [...s.schemaErrors, ...filterPushProblems(s)];
    if (problems.isNotEmpty) {
      problems.forEach(stderr.writeln);
      stderr.writeln('고칠 것이 있어서 멈췄어요. 서버는 그대로예요');
      return 1;
    }
    final r = await pushFilters(
      filters: s.filters.filters,
      repo: s.repo,
      server: server,
      adminToken: token,
    );
    stdout.writeln(
      r.changed
          ? '새 목록 ${r.version}판 · 올린 색표 ${r.luts}'
          : '목록 그대로 (${r.version}판) · 올린 색표 ${r.luts}',
    );
    return 0;
  }
}

class _FiltersDrop extends Command<int> {
  @override
  String get name => 'drop';

  @override
  String get description => '서버 필터를 앱이 받은 모양 그대로 폴더에 쓴다 (list.json + {해시}.png). 눈으로 보기·시험용';

  @override
  int run() {
    final rest = argResults!.rest;
    if (rest.length != 1) {
      stderr.writeln('쓸 폴더를 하나 주세요');
      return 64;
    }
    final s = Ssot.load(Repo.find());
    final dir = Directory(rest.single)..createSync(recursive: true);
    final mine = s.filters.filters.where((f) => f.server).toList();
    for (final f in mine) {
      for (final l in s.filters.lutsOf(f)) {
        File('${dir.path}/${l.sha256}.png').writeAsBytesSync(s.repo.readBytes(l.path));
      }
    }
    File('${dir.path}/list.json').writeAsStringSync(
      jsonEncode({
        'version': 1,
        'filters': [for (final f in mine) filterManifestItem(f)],
      }),
    );
    stdout.writeln('서버 필터 ${mine.length}개 → ${dir.path}');
    return 0;
  }
}
