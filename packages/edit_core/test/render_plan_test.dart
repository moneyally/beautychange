import 'package:edit_core/edit_core.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  group('RenderPlan', () {
    test('적용 순서와 상관없이 고정 단계 순서로 그린다', () {
      final plan = RenderPlan.build(
        stackOf([
          op('edit.crop', {'aspect': 'r4_5'}),
          op('filter.lut', {'filter': 'film_warm'}),
          op('face.shape.slim', {'amount': 30}, face0),
          op('skin.smooth', {'amount': 40}, face0),
          op('edit.rotate', {'angle': 90}),
        ]),
      );
      expect(plan.steps.map((s) => s.stage), [
        RenderStage.geometry,
        RenderStage.warp,
        RenderStage.skin,
        RenderStage.color,
        RenderStage.crop,
      ]);
    });

    test('슬라이더 도구는 같은 대상의 마지막 값만, 쌓이는 도구는 모두', () {
      final first = op('skin.smooth', {'amount': 10}, face0);
      final plan = RenderPlan.build(
        stackOf([
          first,
          op('skin.smooth', {'amount': 60}, face0),
          op('skin.smooth', {'amount': 20}, face1),
          op('skin.blemish.manual', {'radius': 10}, face0),
          op('skin.blemish.manual', {'radius': 20}, face0),
        ]),
      );
      final smooth = plan.steps.where((s) => s.tool.id == 'skin.smooth').toList();
      expect(smooth.map((s) => s.params['amount']), [60, 20]);
      expect(plan.steps.where((s) => s.tool.id == 'skin.blemish.manual').length, 2);
      expect(plan.dropped[first.id], DropReason.superseded);
    });

    test('기본값을 채우고 범위를 맞춘다', () {
      final plan = RenderPlan.build(
        stackOf([
          op('skin.smooth', {'amount': 400}, face0),
        ]),
      );
      expect(plan.steps.single.params, {'amount': 100, 'texture': 35});
    });

    test('매크로·모르는 도구·끈 op 는 그리지 않는다', () {
      final macro = op('adjust.auto');
      final unknown = op('future.tool');
      final off = op('adjust.basic', {'brightness': 10});
      final s = stackOf([macro, unknown, off]).toggle(off.id);
      final plan = RenderPlan.build(s);
      expect(plan.steps, isEmpty);
      expect(plan.dropped, {
        macro.id: DropReason.macroOp,
        unknown.id: DropReason.unknownTool,
        off.id: DropReason.disabled,
      });
    });

    test('AI 결과가 새 기준 이미지가 되고 앞의 op 는 구워진 것으로 본다', () {
      final before = op('skin.smooth', {'amount': 40}, face0);
      final ai = op('ai.restore', {'scale': 'x2'}, OpTarget.none, null, 'gen-1');
      final after = op('filter.lut', {'filter': 'film_warm'});
      final plan = RenderPlan.build(stackOf([before, ai, after]));
      expect(plan.baseImageRef, 'gen-1');
      expect(plan.steps.map((s) => s.tool.id), ['filter.lut']);
      expect(plan.isBakedIntoAi(before.id), isTrue);
    });

    test('결과를 기다리는 AI op 는 기준이 되지 않는다', () {
      final ai = op('ai.hair', {'style': 'wave'});
      final plan = RenderPlan.build(stackOf([op('skin.smooth', {}, face0), ai]));
      expect(plan.baseImageRef, isNull);
      expect(plan.pendingAiOpIds, [ai.id]);
      expect(plan.steps.single.tool.id, 'skin.smooth');
    });

    test('만 14세 미만: 몸매 도구는 숨기고 얼굴형은 상한을 둔다', () {
      final plan = RenderPlan.build(
        stackOf([
          op('body.waist', {'amount': 80}),
          op('face.shape.slim', {'amount': 90}, face0),
        ]),
        policy: const PolicyContext(ageBand: AgeBand.under14),
      );
      expect(plan.steps.single.tool.id, 'face.shape.slim');
      expect(plan.steps.single.params['amount'], toolPolicy.minorReshapeCap);
    });

    test('안경을 쓴 얼굴은 눈 크기 상한을 둔다', () {
      final plan = RenderPlan.build(
        stackOf([
          op('face.eyes.size', {'amount': 90}, face0),
          op('face.eyes.size', {'amount': 90}, face1),
        ]),
        policy: const PolicyContext(glassesFaceIds: {1}),
      );
      expect(plan.steps.map((s) => s.params['amount']), [90, toolPolicy.glassesEyeCap]);
    });

    test('모두에게 건 눈 크기도, 안경 쓴 얼굴이 하나라도 있으면 상한을 둔다', () {
      final all = stackOf([
        op('face.eyes.size', {'amount': 90}),
      ]);
      Object? eyes(Set<int> glasses) => RenderPlan.build(
        all,
        policy: PolicyContext(glassesFaceIds: glasses),
      ).steps.single.params['amount'];
      expect(eyes({1}), toolPolicy.glassesEyeCap);
      expect(eyes({}), 90);
    });

    test('해시는 물을 때만 만든다 (막대를 끄는 동안 붓 획을 다 훑지 않게)', () {
      final plan = RenderPlan.build(
        stackOf([
          op('overlay.draw', {
            'strokes': [_Trap()],
          }),
        ]),
      );
      expect(plan.steps.single.tool.id, 'overlay.draw');
      expect(() => plan.hash, throwsA(anything), reason: '획을 읽는 건 해시뿐이다');
    });

    test('해시 값은 저장된 작업과 이어진다 (식을 바꾸면 이미 저장한 사진을 새것으로 본다)', () {
      final s = stackOf([
        op('skin.smooth', {'amount': 40}, face0),
        op('overlay.draw', {
          'strokes': [
            {
              'm': 'push',
              'r': 0.0213,
              'k': 1.0,
              'p': [0.1, 0.25, 0.5, 1.0],
            },
          ],
        }),
      ]);
      expect(
        RenderPlan.build(s, sourceId: 'src').hash,
        '8e4eb2da448844a5aa38920f20d5359a34864132c2570da67676464ae62f0627',
      );
    });

    test('해시는 실제로 그리는 내용만 본다', () {
      final a = stackOf([
        op('skin.smooth', {'amount': 40}, face0),
        op('filter.lut', {'filter': 'film_warm'}),
      ]);
      final b = stackOf([
        op('filter.lut', {'filter': 'film_warm'}),
        op('skin.smooth', {'amount': 40}, face0),
      ]);
      final c = stackOf([
        op('skin.smooth', {'amount': 41}, face0),
        op('filter.lut', {'filter': 'film_warm'}),
      ]);
      final ha = RenderPlan.build(a, sourceId: 'src').hash;
      expect(RenderPlan.build(b, sourceId: 'src').hash, ha, reason: '적용 순서만 다르면 같은 결과');
      expect(RenderPlan.build(c, sourceId: 'src').hash, isNot(ha));
      expect(RenderPlan.build(a, sourceId: 'other').hash, isNot(ha));
      final withOff = a.apply(op('adjust.basic', {'brightness': 20}));
      final offId = withOff.active.last.id;
      expect(RenderPlan.build(withOff.toggle(offId), sourceId: 'src').hash, ha);
    });

    test('한글 텍스트도 해시가 안정적이다', () {
      final s = stackOf([
        op('overlay.text', {
          'layers': [
            {'n': 1, 'x': 0.5, 'y': 0.5, 's': 0.1, 't': '오늘의 셀피'},
          ],
        }),
      ]);
      expect(RenderPlan.build(s).hash, RenderPlan.build(s).hash);
      expect(RenderPlan.build(s).hash, hasLength(64));
    });

    test('PRO 도구 목록', () {
      final plan = RenderPlan.build(
        stackOf([op('skin.wrinkle', {}, face0), op('skin.smooth', {}, face0)]),
      );
      expect(plan.proToolIds, {'skin.wrinkle'});
    });

    test('필터 색 버전이나 LUT 지문이 바뀌면 해시도 바뀐다', () {
      final s = stackOf([
        op('filter.lut', {'filter': 'portrait_cream'}),
      ]);
      final v1 = builtInFilters.firstWhere((f) => f.id == 'portrait_cream');
      final v2 = FilterDef(
        id: v1.id,
        version: '2.0',
        category: v1.category,
        label: v1.label,
        rearIntensity: v1.rearIntensity,
        skinProtect: v1.skinProtect,
      );
      final plan = RenderPlan.build(s, sourceId: 'src');
      expect(RenderPlan.build(s, sourceId: 'src', filters: [v1]).hash, plan.hash);
      expect(RenderPlan.build(s, sourceId: 'src', filters: [v2]).hash, isNot(plan.hash));
      // 같은 버전이라도 LUT 를 다시 구워 지문이 바뀌면 다른 결과.
      final rebaked = FilterDef(
        id: v1.id,
        version: v1.version,
        category: v1.category,
        label: v1.label,
        rearIntensity: v1.rearIntensity,
        skinProtect: v1.skinProtect,
        sha256: 'f' * 64,
      );
      expect(RenderPlan.build(s, sourceId: 'src', filters: [rebaked]).hash, isNot(plan.hash));
    });
  });
}

/// JSON 으로 바꾸려 하면 터지는 값.
class _Trap {
  Object? toJson() => throw StateError('해시를 만들었다');
}
