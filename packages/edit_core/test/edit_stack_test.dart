import 'package:edit_core/edit_core.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  group('EditStack', () {
    test('적용·되돌리기·다시 실행', () {
      final a = op('skin.smooth', {'amount': 40}, face0);
      final b = op('filter.lut', {'filter': 'film_warm'});
      var s = stackOf([a, b]);
      expect(s.active, [a, b]);
      s = s.undo();
      expect(s.active, [a]);
      expect(s.canRedo, isTrue);
      s = s.redo();
      expect(s.active, [a, b]);
    });

    test('되돌린 뒤 새 op 를 적용하면 다시 실행 목록을 버린다', () {
      final s = stackOf([op('skin.smooth'), op('filter.lut')]).undo().apply(op('adjust.basic'));
      expect(s.ops.map((o) => o.type), ['skin.smooth', 'adjust.basic']);
      expect(s.canRedo, isFalse);
    });

    test('같은 세션·같은 도구·같은 대상의 연속 op 는 하나로 합친다', () {
      final s = stackOf([
        op('skin.smooth', {'amount': 10}, face0, 's1'),
        op('skin.smooth', {'amount': 30}, face0, 's1'),
        op('skin.smooth', {'amount': 50}, face1, 's1'),
      ]);
      expect(s.ops.length, 2);
      expect(s.ops.first.params['amount'], 30);
    });

    test('끄기·값 바꾸기·지우기는 다시 실행 목록을 유지한다', () {
      final a = op('skin.smooth', {'amount': 40}, face0);
      final b = op('filter.lut');
      final c = op('adjust.basic');
      final s = stackOf([a, b, c]).undo();
      expect(s.toggle(a.id).active.first.enabled, isFalse);
      expect(s.updateParams(a.id, {'amount': 70}).active.first.params['amount'], 70);
      final removed = s.remove(a.id);
      expect(removed.active.map((o) => o.id), [b.id]);
      expect(removed.ops.length, 2);
      expect(removed.canRedo, isTrue);
      expect(() => s.toggle(c.id), throwsArgumentError);
    });

    test('JSON 왕복', () {
      final s = stackOf([
        op('skin.smooth', {'amount': 40}, face0),
        op('ai.restore', {'scale': 'x2'}, OpTarget.none, null, 'asset1'),
      ]).undo();
      final back = EditStack.fromJson(s.toJson());
      expect(back.toJson(), s.toJson());
      expect(back.cursor, 1);
    });

    test('형식 1 의 인물·배경 빛은 부분 보정의 사람·배경 밝기로 옮겨진다 (ADR 0079)', () {
      final back = EditStack.fromJson(const {
        'schemaVersion': 1,
        'cursor': 2,
        'ops': [
          {
            'id': 'a',
            'type': 'light.split',
            'params': {'subject': 30, 'background': -20},
            'enabled': false,
            'createdAt': 1798400000000,
          },
          {
            'id': 'b',
            'type': 'light.split',
            'params': {'subject': 0, 'background': 15},
            'createdAt': 1798400001000,
          },
          {
            'id': 'c',
            'type': 'adjust.basic',
            'params': {'subject': 9},
            'createdAt': 1798400002000,
          },
        ],
      });
      expect(back.cursor, 2);
      final [a, b, c] = back.ops;
      expect((a.id, a.type, a.enabled), ('a', 'adjust.region', false));
      expect(a.params, {'personBrightness': 30, 'backgroundBrightness': -20});
      expect(a.createdAt, DateTime.fromMillisecondsSinceEpoch(1798400000000, isUtc: true));
      expect(b.params, {'backgroundBrightness': 15}, reason: '0 인 칸은 넣지 않는다');
      expect(c.type, 'adjust.basic', reason: '다른 도구는 그대로');
      expect(c.params, {'subject': 9});
      expect(back.toJson()['schemaVersion'], EditStack.schemaVersion);
      expect(ToolRegistry.builtIn['light.split'], isNull, reason: '옛 도구는 없앤다');
      expect(ToolRegistry.builtIn['adjust.region'], isNotNull);
    });

    test('더 새로운 형식은 읽지 않는다', () {
      expect(
        () => EditStack.fromJson(const {
          'schemaVersion': EditStack.schemaVersion + 1,
          'ops': <Object>[],
        }),
        throwsA(isA<EditStackFormatException>()),
      );
    });
  });
}
