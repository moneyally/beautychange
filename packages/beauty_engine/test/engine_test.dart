import 'dart:convert';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/src/gen/engine_api.g.dart';
import 'package:beauty_engine/testing.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('PermissionKind 와 채널 enum 이름이 같다', () {
    for (final k in PermissionKind.values) {
      expect(PermissionKindMsg.values.byName(k.name).name, k.name);
    }
    expect(PermissionKindMsg.values.length, PermissionKind.values.length);
  });

  test('플러그인이 없는 빌드는 unsupported 로 바뀐다', () async {
    final gateway = PigeonPermissionGateway();
    await expectLater(
      gateway.status(PermissionKind.camera),
      throwsA(isA<EngineException>().having((e) => e.code, 'code', EngineErrorCode.unsupported)),
    );
  });

  test('오류 코드 매핑', () {
    expect(
      EngineException.from(PlatformException(code: 'camera_in_use')).code,
      EngineErrorCode.cameraInUse,
    );
    expect(EngineErrorCode.fromWire('???'), EngineErrorCode.unknown);
  });

  group('FilterLayer', () {
    test('원본은 LUT 가 없다', () {
      final l = FilterLayer.of(null, CameraLens.front, 50);
      expect(l.lutAsset, isNull);
      expect(l.intensity, 0);
    });

    test('전면 렌즈는 전면 LUT 와 피부 보호 값을 쓴다', () {
      final cream = builtInFilters.firstWhere((f) => f.id == 'portrait_cream');
      final l = FilterLayer.of(cream, CameraLens.front, 60);
      expect(l.lutAsset, 'assets/luts/portrait_cream_front_v1.0.png');
      expect(l.skinProtect, cream.skinProtect);
    });

    test('반짝이 설정이 효과 JSON 에 들어간다', () {
      final f = builtInFilters.firstWhere((f) => f.id == 'sparkle_glasses');
      final json = jsonDecode(FilterLayer.of(f, CameraLens.rear, 70).effectsJson) as Map;
      expect(json['sparkle_source'], 'glasses');
      expect(json['sparkle'], greaterThan(0));
    });
  });

  test('가짜 엔진의 내보내기는 계획 해시를 돌려준다', () async {
    final plan = RenderPlan.build(
      EditStack.empty,
      policy: const PolicyContext(ageBand: AgeBand.adult),
      sourceId: 'src',
    );
    final engine = FakeRenderEngine();
    final r = await engine.export(ExportRequest(sourcePath: 'a.jpg', plan: plan, outPath: 'b.jpg'));
    expect(r.renderHash, plan.hash);
  });
}
