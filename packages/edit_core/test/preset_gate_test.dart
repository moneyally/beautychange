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

  group('내 보정 저장·입히기', () {
    BeautyPreset preset() => BeautyPreset(
      id: 'p',
      name: '내 보정',
      values: const {
        'skin.smooth': {'amount': 40},
        'face.midface.length': {'amount': -20},
        'filter.lut': {'filter': 'film_gray', 'amount': 60},
      },
    );

    test('모두에게 건 값 + 그 사람 값을 담고, 그 사람만 0 으로 내린 도구는 뺀다', () {
      final stack = stackOf([
        op('skin.smooth', {'amount': 30}),
        op('face.shape.slim', {'amount': 50}),
        op('skin.smooth', {'amount': 60}, face0),
        op('face.shape.slim', {'amount': 0}, face0),
        op('face.nose.size', {'amount': -10}, face1),
      ]);
      final mine = BeautyPreset.fromStack(stack, id: 'a', name: 'a', faceId: 0);
      expect(mine.values.keys, ['skin.smooth']);
      expect(mine.values['skin.smooth']!['amount'], 60);
      final all = BeautyPreset.fromStack(stack, id: 'a', name: 'a');
      expect(all.values.keys, unorderedEquals(['skin.smooth', 'face.shape.slim']));
      expect(all.values['skin.smooth']!['amount'], 30, reason: '남의 값이 섞이지 않는다');
    });

    test('필터·색을 빼고 얼굴 보정만 담을 수 있다', () {
      final stack = stackOf([
        op('skin.smooth', {'amount': 30}),
        op('filter.lut', {'filter': 'film_gray', 'amount': 60}),
        op('adjust.basic', {'brightness': 10}),
      ]);
      final face = BeautyPreset.fromStack(stack, id: 'a', name: 'a', withImage: false);
      expect(face.values.keys, ['skin.smooth']);
      expect((face.hasFaceTools(), face.hasImageTools()), (true, false));
      expect(BeautyPreset.fromStack(stack, id: 'a', name: 'a').hasImageTools(), isTrue);
    });

    test('모두에게 / 고른 사람에게만 / 얼굴 없는 사진엔 필터만', () {
      var n = 0;
      EditStack on(List<int>? faces) =>
          preset().applyTo(EditStack.empty, faceIds: faces, newId: () => 'n${n++}', now: t0);
      expect(on(null).ops.map((o) => o.target), everyElement(OpTarget.none));
      final one = on([7]);
      expect(
        [for (final o in one.ops) (o.type, o.target.faceId)],
        [('skin.smooth', 7), ('face.midface.length', 7), ('filter.lut', null)],
      );
      expect(on([]).ops.map((o) => o.type), ['filter.lut']);
    });

    test('되돌리기 한 번에 통째로 빠지고, 다시 실행도 한 번에 돌아온다', () {
      var n = 0;
      final before = stackOf([
        op('adjust.basic', {'brightness': 10}),
      ]);
      final after = preset().applyTo(
        before,
        faceIds: null,
        newId: () => 'n${n++}',
        now: t0,
        sessionId: 'preset:p:1',
      );
      expect(after.active, hasLength(4));
      expect(after.undo().active, hasLength(1));
      expect(after.undo().redo().active, hasLength(4));
      // 두 번 입힌 것은 두 번의 조작이다.
      final twice = preset().applyTo(
        after,
        faceIds: null,
        newId: () => 'n${n++}',
        now: t0,
        sessionId: 'preset:p:2',
      );
      expect(twice.undo().active, hasLength(4));
      // 묶음 번호가 없는 옛 기록은 예전처럼 하나씩.
      expect(
        stackOf([
          op('skin.smooth', {'amount': 1}),
          op('skin.tone', {}),
        ]).undo().active,
        hasLength(1),
      );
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
      expect(free.lockedProTools, {'skin.wrinkle'});
      expect(free.maxLongEdge, isNull, reason: '무료도 원본 크기로 저장 (ADR 0073)');
      expect(free.watermark, isTrue);
      final pro = gate.export(plan, const Entitlements(isPro: true));
      expect(pro.allowed, isTrue);
      expect(pro.maxLongEdge, isNull);
      expect(pro.watermark, isFalse);
    });

    test('필터는 무엇을 골라도 무료로 저장된다 (오너 2026-12-26)', () {
      for (final f in builtInFilters) {
        final plan = RenderPlan.build(
          stackOf([
            op('filter.lut', {'filter': f.id}),
          ]),
        );
        expect(gate.export(plan, Entitlements.free).allowed, isTrue, reason: f.id);
      }
    });

    test('AI 결과에 구워진 PRO 도구도 무료 저장을 막는다', () {
      final plan = RenderPlan.build(
        stackOf([
          op('skin.wrinkle', {}, face0),
          op('filter.lut', {'filter': 'portrait_rosy'}),
          op('ai.restore', {}, OpTarget.none, null, 'asset1'),
        ]),
      );
      expect(plan.steps, isEmpty, reason: 'AI 앞 단계는 그리지 않는다');
      final free = gate.export(plan, Entitlements.free);
      expect(free.lockedProTools, {'skin.wrinkle'});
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
