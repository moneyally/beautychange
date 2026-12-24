import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 아이폰 앱 묶는 설정: ML Kit 이 요구하는 두 가지 (빠지면 빌드는 되고 실행 중에 얼굴이 0개거나 앱이 꺼진다).
/// 2026-12-24 아이폰 시뮬레이터에서 얼굴 찾기를 부르는 순간 앱이 꺼진 일로 넣었다.
void main() {
  final script = File('ios/mlkit_models.sh').readAsStringSync();

  test('연결 옵션 -ObjC -all_load 가 디버그·출시 설정에 다 있다', () {
    for (final f in ['Debug', 'Release']) {
      final flags = File('ios/Flutter/$f.xcconfig')
          .readAsLinesSync()
          .firstWhere((l) => l.startsWith('OTHER_LDFLAGS'), orElse: () => '');
      expect(
        flags,
        allOf(contains(r'$(inherited)'), contains('-ObjC'), contains('-all_load')),
        reason: f,
      );
    }
    expect(
      File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync(),
      isNot(contains('OTHER_LDFLAGS')),
      reason: '프로젝트 파일이 덮어쓰지 않는다',
    );
  });

  test('앱 타깃이 모델 넣기를 부르고, 얼굴·사람 가르기 모델이 다 있다', () {
    final project = File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();
    expect(project, contains('mlkit_models.sh'));
    final runner = project.substring(
      project.indexOf('/* Runner */ = {\n\t\t\tisa = PBXNativeTarget'),
    );
    final phases = runner.substring(0, runner.indexOf('buildRules'));
    expect(phases.indexOf('ML Kit Models'), greaterThan(phases.indexOf('/* Resources */')));
    for (final m in [
      'GoogleMVFaceDetectorResources',
      'MLKitSegmentationSelfieResources',
      'MLKitSegmentationCommonResources',
      'MLKitXenoResources',
    ]) {
      expect(script, matches(RegExp('^model $m [0-9a-f]{64}\$', multiLine: true)), reason: m);
    }
  });

  test('모델 버전이 플러그인이 쓰는 ML Kit 묶음 버전과 같다', () {
    final version = RegExp(r'^VERSION=(\S+)$', multiLine: true).firstMatch(script)!.group(1);
    // pub workspace: 패키지 자리 표는 저장소 뿌리에 있다.
    final config = jsonDecode(
      File('../../.dart_tool/package_config.json').readAsStringSync(),
    ) as Map<String, Object?>;
    final roots = {
      for (final p in (config['packages']! as List).cast<Map<String, Object?>>())
        p['name']! as String: p['rootUri']! as String,
    };
    for (final name in ['google_mlkit_face_detection', 'google_mlkit_selfie_segmentation']) {
      final manifest = File.fromUri(Uri.parse('${roots[name]}/ios/$name/Package.swift'));
      final pinned = RegExp(r'google-mlkit-swiftpm",\s*exact: "([^"]+)"')
          .firstMatch(manifest.readAsStringSync())!
          .group(1);
      expect(version, pinned, reason: '$name 을 올렸으면 ios/mlkit_models.sh 의 버전·지문도 같이');
    }
  });
}
