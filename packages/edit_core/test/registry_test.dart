import 'package:edit_core/edit_core.dart';
import 'package:test/test.dart';

void main() {
  group('ToolRegistry.builtIn', () {
    final reg = ToolRegistry.builtIn;

    test('id 가 겹치지 않고 모든 카테고리에 도구가 있다', () {
      expect(reg.all.map((t) => t.id).toSet().length, builtInTools.length);
      for (final c in ToolCategory.values) {
        expect(reg.byCategory(c), isNotEmpty, reason: c.name);
      }
    });

    test('cloud 도구는 크레딧 등급이고 카메라에 없다', () {
      for (final t in reg.all.where((t) => t.isCloud)) {
        expect(t.tier, ToolTier.credit, reason: t.id);
        expect(t.credits, greaterThan(0), reason: t.id);
        expect(t.cameraTier, isNull, reason: t.id);
      }
    });

    test('쌓이는 도구는 프리셋에 담기지 않는다', () {
      for (final t in reg.all.where((t) => t.accumulate)) {
        expect(t.presetable, isFalse, reason: t.id);
      }
    });

    test('반짝이·글리터·얼굴 스티커·가상 안경이 카메라에서 동작한다', () {
      for (final id in [
        'effect.sparkle',
        'makeup.glitter',
        'overlay.face_sticker',
        'overlay.glasses',
      ]) {
        expect(reg[id]?.cameraTier, isNotNull, reason: id);
      }
      expect(reg['effect.sparkle']!.param('source')!.values, contains('glasses'));
    });
  });

  group('ParamDef.normalize', () {
    const slider = ParamDef(
      name: 'amount',
      type: ParamType.int,
      min: 0,
      max: 100,
      defaultValue: 40,
    );
    const bipolar = ParamDef(name: 'v', type: ParamType.int, min: -50, max: 50, defaultValue: 0);
    const angle = ParamDef(name: 'a', type: ParamType.angle, defaultValue: 0);
    const choice = ParamDef(
      name: 'mode',
      type: ParamType.enumeration,
      values: ['push', 'pinch'],
      defaultValue: 'push',
    );
    const color = ParamDef(name: 'c', type: ParamType.color, defaultValue: '#FFFFFF');

    test('정수는 범위로 자르고 반올림한다', () {
      expect(slider.normalize(140), 100);
      expect(slider.normalize(-3), 0);
      expect(slider.normalize(12.6), 13);
      expect(slider.normalize(null), 40);
      expect(slider.normalize('x'), 40);
      expect(bipolar.isBipolar, isTrue);
      expect(bipolar.normalize(-80), -50);
    });

    test('각도는 0~359 로 감는다', () {
      expect(angle.normalize(370), 10);
      expect(angle.normalize(-90), 270);
    });

    test('enum·색은 틀리면 기본값', () {
      expect(choice.normalize('bloat'), 'push');
      expect(choice.normalize('pinch'), 'pinch');
      expect(color.normalize('#c8506a'), '#C8506A');
      expect(color.normalize('red'), '#FFFFFF');
    });
  });
}
