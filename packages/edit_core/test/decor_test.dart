import 'dart:convert';

import 'package:edit_core/edit_core.dart';
import 'package:test/test.dart';

/// 꾸미기 값 (ADR 0042): 저장했다 다시 열어도 같고, 이상한 값은 들어오지 못한다.
void main() {
  const text = DecorLayer(
    n: 3,
    x: 0.25,
    y: 0.75,
    size: 0.08,
    turn: 0.5,
    opacity: 60,
    z: 4,
    color: '#FF4D7D',
    text: '오늘\n봄날',
    font: 'pen',
    style: DecorStyle.outline,
    align: DecorAlign.left,
  );
  const sticker = DecorLayer(n: 1, x: 0.5, y: 0.5, size: 0.2, sticker: 'doodle_heart', flip: true);

  test('글자·스티커를 저장했다 다시 읽으면 그대로다', () {
    for (final l in [text, sticker]) {
      expect(DecorLayer.parse(jsonDecode(jsonEncode(l.toJson()))), l);
    }
  });

  test('그릴 수 없는 것은 버리고, 벗어난 값은 안으로 맞춘다', () {
    final j = text.toJson();
    expect(DecorLayer.parse({...j, 't': '  \n '}), isNull);
    expect(DecorLayer.parse({...j, 'x': 'a'}), isNull);
    expect(DecorLayer.parse({...j, 's': double.nan}), isNull);
    expect(DecorLayer.parse('글자'), isNull);
    final l = DecorLayer.parse({...j, 's': 99, 'o': 0, 'c': 'red', 'st': '없는 모양', 'x': -9})!;
    expect(l.size, DecorLayer.maxSize);
    expect(l.opacity, 5);
    expect(l.color, '#FFFFFF');
    expect(l.style, DecorStyle.plain);
    expect(l.x, -0.6);
  });

  test('너무 긴 글자는 자르되 이모지를 반으로 가르지 않는다', () {
    final long = '${'가' * (DecorLayer.maxText - 1)}😀끝';
    final got = DecorLayer.parse({...text.toJson(), 't': long})!.text!;
    expect(got, '가' * (DecorLayer.maxText - 1));
  });

  test('한 도구에 40개까지만', () {
    final many = [
      for (var i = 0; i < DecorLayer.maxLayers + 5; i++) sticker.copyWith(n: i).toJson(),
    ];
    expect(DecorLayer.parseAll(many), hasLength(DecorLayer.maxLayers));
  });

  test('계획에 실릴 때 값이 정리되고, 같은 값이면 해시도 같다', () {
    RenderPlan plan(Object? layers) => RenderPlan.build(
      EditStack.empty.apply(
        EditOp(
          id: 'a',
          type: 'overlay.text',
          params: {'layers': layers},
          createdAt: DateTime(2026, 12, 25),
        ),
      ),
    );
    final clean = plan([text.toJson()]);
    expect(DecorLayer.parseAll(clean.steps.single.params['layers']), [text]);
    expect(plan([text.toJson(), '쓰레기']).hash, clean.hash);
  });

  test('글자 도구를 다시 완료하면 앞 기록을 이어받는다 (같은 글자가 두 번 그려지지 않는다)', () {
    EditOp op(String id, List<DecorLayer> layers) => EditOp(
      id: id,
      type: 'overlay.text',
      params: {
        'layers': [for (final l in layers) l.toJson()],
      },
      createdAt: DateTime(2026, 12, 25),
    );
    final plan = RenderPlan.build(
      EditStack.empty.apply(op('a', [text])).apply(op('b', [text.copyWith(x: 0.9)])),
    );
    expect(DecorLayer.parseAll(plan.steps.single.params['layers']).single.x, 0.9);
  });

  test('글꼴·스티커 목록: 이름이 겹치지 않고 묶음마다 그림이 있다', () {
    expect({for (final f in builtInDecorFonts) f.id}, hasLength(builtInDecorFonts.length));
    expect({for (final s in builtInStickers) s.id}, hasLength(builtInStickers.length));
    for (final g in builtInStickerGroups) {
      expect(builtInStickers.where((s) => s.group == g.id), isNotEmpty, reason: g.id);
    }
    expect(DecorFont.byId('없는 글꼴').id, builtInDecorFonts.first.id);
    expect(StickerDef.byId('없는 그림'), isNull);
  });

  test('글자 느낌: 있는 글꼴만 쓰고, 입힌 글자에서 어느 느낌인지 알아본다', () {
    const plain = DecorLayer(n: 1, x: 0.2, y: 0.3, size: 0.1, text: '가');
    expect(TextLook.of(plain), isNull);
    for (final look in builtInTextLooks) {
      expect(DecorFont.byId(look.font).id, look.font);
      final l = look.dress(plain);
      expect(TextLook.of(l)?.id, look.id, reason: '느낌끼리 겹치면 고른 칸이 틀리게 켜진다');
      expect((l.x, l.y, l.text), (0.2, 0.3, '가'));
      expect(TextLook.of(DecorLayer.parse(l.toJson()))?.id, look.id);
      expect(TextLook.of(l.copyWith(font: 'basic')), isNull);
    }
  });
}
