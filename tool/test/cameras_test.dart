import 'package:bc_tool/bc_tool.dart';
import 'package:test/test.dart';

/// 진짜 도구·필터 목록에 대고 묶음 하나를 검사한다.
List<String> check(Map<String, Object?> ops, {String id = 'x'}) {
  final repo = Repo.find();
  final ssot = Ssot.load(repo);
  final errors = <String>[];
  final cameras = parseCameras({
    'cameras': [
      {'id': id, 'label': 'cameraX', 'note': 'cameraXNote', 'sample': 'cat_arm', 'ops': ops},
    ],
  }, errors);
  return [...errors, ...cameraErrors(cameras, ssot.tools, ssot.filters, ssot.samples)];
}

void main() {
  const lut = {'filter': 'digicam_ice', 'amount': 100};

  test('있는 무료 도구·범위 안 값이면 통과', () {
    expect(
      check({
        'filter.lut': lut,
        'effect.grain': {'amount': 20},
      }),
      isEmpty,
    );
  });

  test('색 필터가 없거나, 도구·값·필터가 틀리면 이유를 말한다', () {
    expect(
      check({
        'effect.grain': {'amount': 20},
      }).single,
      contains('filter.lut'),
    );
    expect(
      check({'filter.lut': lut, 'effect.nope': <String, Object?>{}}).single,
      contains('없는 도구'),
    );
    expect(
      check({
        'filter.lut': lut,
        'effect.grain': {'amount': 101},
      }).single,
      contains('밖'),
    );
    expect(
      check({
        'filter.lut': {'filter': 'nope', 'amount': 100},
      }).single,
      contains('없는 필터'),
    );
  });

  test('PRO 필터·PRO 도구는 묶음에 못 넣는다 (카메라는 전부 무료)', () {
    final ssot = Ssot.load(Repo.find());
    final proFilter = ssot.filters.filters.firstWhere((f) => f.tier == 'pro').id;
    final proTool = ssot.tools.tools.firstWhere((t) => t.tier == 'pro' && t.presetable).id;
    expect(
      check({
        'filter.lut': {'filter': proFilter, 'amount': 100},
      }).single,
      contains('무료 필터가 아님'),
    );
    expect(check({'filter.lut': lut, proTool: <String, Object?>{}}).single, contains('전부 무료'));
  });

  test('홈 카드 견본이 있어야 하고, 두 카메라가 같은 사진을 쓰면 막는다', () {
    final ssot = Ssot.load(Repo.find());
    CameraSpec cam(String id, String sample) => CameraSpec(
      id: id,
      label: 'cameraA',
      note: 'cameraANote',
      sample: sample,
      ops: const {'filter.lut': lut},
    );
    List<String> of(List<CameraSpec> c) => cameraErrors(c, ssot.tools, ssot.filters, ssot.samples);
    expect(of([cam('a', 'cat_arm'), cam('b', 'people_01')]), isEmpty);
    expect(of([cam('a', 'nope')]).single, contains('없는 견본'));
    expect(of([cam('a', 'cat_arm'), cam('b', 'cat_arm')]).single, contains('이미 써요'));
  });

  test('같은 id 를 두 번 쓰면 막는다', () {
    final errors = <String>[];
    const c = {
      'id': 'a',
      'label': 'cameraA',
      'note': 'cameraANote',
      'sample': 'cat_arm',
      'ops': <String, Object?>{},
    };
    parseCameras({
      'cameras': [c, c],
    }, errors);
    expect(errors.single, contains('같은 id'));
  });
}
