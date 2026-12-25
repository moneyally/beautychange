import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 애플 그래픽(Metal)은 셰이더가 받는 값 칸이 31개뿐이고, 따로 선언한 uniform 하나가 칸 하나를 쓴다 (배열은 통째로 하나).
/// 넘치면 오류 없이 빈 그림이 나온다 — 리눅스·안드로이드에서는 멀쩡해서 여기서만 미리 잡을 수 있다.
/// 근거: Apple 'Metal Feature Set Tables' buffer argument table 31, 실제 사고 2026-12-25 (85칸, gpu.yml 로 확인).
void main() {
  test('셰이더마다 값 칸이 애플 한도 안', () {
    final files = Directory('shaders')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.frag'));
    expect(files, isNotEmpty);
    for (final f in files) {
      final n = RegExp(
        r'^uniform\s+(?!sampler)',
        multiLine: true,
      ).allMatches(f.readAsStringSync()).length;
      // 엔진이 스스로 쓰는 칸을 위해 몇 개 비워 둔다.
      expect(n, lessThanOrEqualTo(24), reason: '${f.path}: $n칸 — vec4 배열로 묶는다');
    }
  });

  test('안드로이드에서만 위아래를 뒤집는 줄이 없다', () {
    // 플러터 3.47 부터 OpenGLES 도 그림이 위에서 아래로 놓인다. 옛 뒤집기가 남아 카메라 미리보기가 거꾸로였다 (2026-12-25).
    for (final f in Directory('shaders').listSync().whereType<File>()) {
      if (!f.path.endsWith('.frag')) continue;
      expect(f.readAsStringSync(), isNot(contains('IMPELLER_TARGET_OPENGLES')), reason: f.path);
    }
  });
}
