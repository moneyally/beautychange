import 'dart:io';

import 'package:bc_tool/bc_tool.dart';
import 'package:crypto/crypto.dart';
import 'package:test/test.dart';

/// 필터 하나(전면 전용 색표 있음)만 든 작은 저장소.
void main() {
  late Directory tmp;
  late Repo repo;
  const rear = 'apps/mobile/assets/luts/portrait_a_v1.0.png';
  const front = 'apps/mobile/assets/luts/portrait_a_front_v1.0.png';

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('bc_tool_lut');
    repo = Repo(tmp.path)
      ..write('ssot/tools.yaml', '{}')
      ..write('ssot/quality_gates.yaml', Repo.find().read('ssot/quality_gates.yaml'))
      ..write('ssot/filters.yaml', '''
lut_size: 17
front_scale: 0.8
skin_protect_default: 90
categories:
  - {id: portrait, label: filterCatPortrait}
filters:
  - {id: portrait_a, version: "1.0", category: portrait, label: filterA, intensity: {rear: 70}, variants: {front_lut: portrait_a_front}, sha256: ~}
''')
      ..write('design/filters/portrait_a.yaml', 'ops:\n  - {contrast: 0.05}\n')
      ..write('design/filters/portrait_a_front.yaml', 'ops:\n  - {contrast: 0.02}\n');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Ssot load() => Ssot.load(repo);
  String shaOf(String path) => sha256.convert(repo.readBytes(path)).toString();

  test('굽고 적으면 뒷면·앞면 지문이 제자리에 들어가고, 한 번 더 적어도 그대로다', () {
    expect(bakeRecipes(load()), [rear, front]);
    expect(packHashes(load()), ['portrait_a', 'portrait_a_front']);
    final f = load().filters.filters.single;
    expect((f.sha256, f.frontSha256), (shaOf(rear), shaOf(front)));
    expect(packHashes(load()), isEmpty);
    // 앞면만 다시 구우면 앞면 지문만 바뀐다.
    repo.write('design/filters/portrait_a_front.yaml', 'ops:\n  - {contrast: 0.03}\n');
    bakeRecipes(load());
    expect(packHashes(load()), ['portrait_a_front']);
    final g = load().filters.filters.single;
    expect((g.sha256, g.frontSha256), (f.sha256, shaOf(front)));
  });

  test('앞면 전용 색표도 앱에서 쓰는 앞면 강도로 승인 기준을 본다', () {
    bakeRecipes(load());
    final s = load();
    expect([for (final l in s.filters.lutsOf(s.filters.filters.single)) l.intensity], [0.7, 0.56]);
    expect(
      [for (final (id, r) in verifyAll(s)) (id, r.ok)],
      [('portrait_a', true), ('portrait_a_front', true)],
    );
    // 앞면만 검정이 크게 뜬 것으로 바꿔 본다.
    repo.writeBytes(
      front,
      Lut3D.generate(
        17,
        (c) => (r: 0.3 + c.r * 0.7, g: 0.3 + c.g * 0.7, b: 0.3 + c.b * 0.7),
      ).toPng(),
    );
    expect(
      [for (final (id, r) in verifyAll(load())) (id, r.ok)],
      [('portrait_a', true), ('portrait_a_front', false)],
    );
  });

  test('레시피만 고치고 안 구우면 잡는다', () {
    bakeRecipes(load());
    expect(staleLuts(load()), isEmpty);
    repo.write('design/filters/portrait_a_front.yaml', 'ops:\n  - {contrast: 0.03}\n');
    expect(staleLuts(load()), ['portrait_a_front']);
  });

  test('지금 앱에 든 색표는 전부 design/filters 를 구운 그대로이고 앞면까지 지문이 맞다', () {
    final s = Ssot.load(Repo.find());
    expect(staleLuts(s), isEmpty);
    for (final f in s.filters.filters) {
      for (final l in s.filters.lutsOf(f)) {
        expect(l.sha256, sha256.convert(s.repo.readBytes(l.path)).toString(), reason: l.id);
      }
    }
  }, timeout: const Timeout(Duration(minutes: 5)));
}
