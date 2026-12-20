import 'dart:io';

import 'package:edit_core/edit_core.dart';
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

/// 코드 기본값이 ssot/ 와 어긋나지 않는지 본다 (생성하지 않는 값만).
void main() {
  final root = Directory.current.path.endsWith('edit_core') ? '../..' : '.';
  YamlMap load(String name) => loadYaml(File('$root/ssot/$name').readAsStringSync()) as YamlMap;

  test('스와이프 판정 기본값 = remote_config.yaml 기본값', () {
    final keys = {
      for (final k in (load('remote_config.yaml')['keys'] as YamlList).cast<YamlMap>())
        k['key']: k['default'],
    };
    const c = FilterSwipeConfig();
    expect(c.commitProgress, keys['filter_swipe_commit_progress']);
    expect(c.commitVelocity, keys['filter_swipe_commit_velocity']);
  });

  test('스와이프 가장자리 = design_tokens edgeGestureInset', () {
    final tokens = File('$root/ssot/design_tokens.json').readAsStringSync();
    expect(tokens, contains('"edgeGestureInset": ${const FilterSwipeConfig().edgeGuard.toInt()}'));
  });

  test('전면 배율 = filters.yaml front_scale', () {
    expect(filterFrontScale, load('filters.yaml')['front_scale']);
    expect(FilterIntensityStore().frontScale, filterFrontScale);
  });
}
