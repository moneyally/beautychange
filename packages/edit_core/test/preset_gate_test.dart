import 'package:edit_core/edit_core.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  group('BeautyPreset', () {
    final stack = stackOf([
      op('skin.smooth', {'amount': 55}, face0),
      op('skin.smooth', {'amount': 20}, face1),
      op('face.shape.slim', {'amount': 35}, face0),
      op('filter.lut', {'filter': 'portrait_cream', 'amount': 70}),
      op('skin.blemish.manual', {'radius': 12}),
      op('edit.crop', {'aspect': 'r4_5'}),
    ]);

    test('위치에 종속되지 않는 도구의 실제 값만 담는다', () {
      final p = BeautyPreset.fromStack(stack, id: 'p1', name: '내 얼굴', faceId: 0);
      expect(p.values.keys, unorderedEquals(['skin.smooth', 'face.shape.slim', 'filter.lut']));
      expect(p.values['skin.smooth']!['amount'], 55);
    });

    test('여러 얼굴에 적용하면 얼굴 도구가 얼굴마다 생긴다', () {
      final p = BeautyPreset.fromStack(stack, id: 'p1', name: '내 얼굴', faceId: 0);
      var n = 0;
      final applied = p.applyTo(EditStack.empty, faceIds: [0, 1], newId: () => 'n${n++}', now: t0);
      expect(applied.ops.where((o) => o.type == 'skin.smooth').map((o) => o.target.faceId), [0, 1]);
      expect(applied.ops.where((o) => o.type == 'filter.lut').length, 1);
    });

    test('카메라 값은 품질 단계에서 되는 도구만', () {
      final p = BeautyPreset.fromStack(stack, id: 'p1', name: '내 얼굴', faceId: 0);
      expect(p.cameraParams(QualityTier.q1).keys, unorderedEquals(['skin.smooth', 'filter.lut']));
      expect(p.cameraParams(QualityTier.q2).keys, contains('face.shape.slim'));
      final minor = p.cameraParams(
        QualityTier.q3,
        policy: const PolicyContext(ageBand: AgeBand.under14),
      );
      expect(minor['face.shape.slim']!['amount'], lessThanOrEqualTo(toolPolicy.minorReshapeCap));
    });

    test('JSON 왕복과 예전 프리셋의 없는 도구 건너뛰기', () {
      final p = BeautyPreset.fromJson(const {
        'v': 1,
        'id': 'p2',
        'name': '옛 프리셋',
        'values': {
          'skin.smooth': {'amount': 30},
          'removed.tool': {'amount': 10},
        },
      });
      expect(BeautyPreset.fromJson(p.toJson()).values, p.values);
      final applied = p.applyTo(EditStack.empty, faceIds: [0], newId: () => 'x', now: t0);
      expect(applied.ops.map((o) => o.type), ['skin.smooth']);
    });
  });

  group('PaywallGate', () {
    const gate = PaywallGate();
    final reg = ToolRegistry.builtIn;

    test('도구 이용 판정', () {
      expect(gate.toolAccess(reg['skin.smooth']!, Entitlements.free), isA<ToolAllowed>());
      expect(gate.toolAccess(reg['skin.wrinkle']!, Entitlements.free), isA<ToolPreviewOnly>());
      expect(
        gate.toolAccess(reg['skin.wrinkle']!, const Entitlements(isPro: true)),
        isA<ToolAllowed>(),
      );
      final credits = gate.toolAccess(reg['ai.outfit']!, const Entitlements(credits: 1));
      expect(credits, isA<ToolNeedsCredits>().having((c) => c.required, 'required', 2));
      expect(
        gate.toolAccess(
          reg['body.waist']!,
          Entitlements.free,
          policy: const PolicyContext(ageBand: AgeBand.under14),
        ),
        isA<ToolHidden>(),
      );
    });

    test('무료 저장은 PRO 도구가 없을 때만, 해상도 상한과 워터마크', () {
      final plan = RenderPlan.build(
        stackOf([
          op('skin.wrinkle', {}, face0),
          op('filter.lut', {'filter': 'portrait_rosy'}),
        ]),
      );
      final free = gate.export(plan, Entitlements.free);
      expect(free.allowed, isFalse);
      expect(free.lockedProTools, {'skin.wrinkle', 'portrait_rosy'});
      expect(free.maxLongEdge, 2048);
      expect(free.watermark, isTrue);
      final pro = gate.export(plan, const Entitlements(isPro: true));
      expect(pro.allowed, isTrue);
      expect(pro.maxLongEdge, isNull);
      expect(pro.watermark, isFalse);
    });

    test('AI 결과에 구워진 PRO 도구·필터도 무료 저장을 막는다', () {
      final plan = RenderPlan.build(
        stackOf([
          op('skin.wrinkle', {}, face0),
          op('filter.lut', {'filter': 'portrait_rosy'}),
          op('ai.restore', {}, OpTarget.none, null, 'asset1'),
        ]),
      );
      expect(plan.steps, isEmpty, reason: 'AI 앞 단계는 그리지 않는다');
      final free = gate.export(plan, Entitlements.free);
      expect(free.lockedProTools, {'skin.wrinkle', 'portrait_rosy'});
      expect(gate.export(plan, const Entitlements(isPro: true)).allowed, isTrue);
    });

    test('꺼 둔 op 는 AI 앞이어도 결제 검사에 안 들어간다', () {
      final s = stackOf([op('skin.wrinkle', {}, face0)]);
      final off = s
          .toggle(s.active.single.id)
          .apply(op('ai.restore', {}, OpTarget.none, null, 'a'));
      expect(gate.export(RenderPlan.build(off), Entitlements.free).allowed, isTrue);
    });
  });
}
