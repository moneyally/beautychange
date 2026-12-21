import 'package:beautychange/core/widgets/keep_words.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// 줄마다 보이는 글(붙임 표시를 뺀 것).
List<String> _lines(String text, double width) {
  final tp = TextPainter(
    text: TextSpan(text: text, style: const TextStyle(fontSize: 10)),
    textDirection: TextDirection.ltr,
  )..layout(maxWidth: width);
  final out = <String>[];
  var offset = 0;
  while (offset < text.length) {
    final range = tp.getLineBoundary(TextPosition(offset: offset));
    if (range.end <= offset) break;
    out.add(text.substring(range.start, range.end).replaceAll('\u2060', '').trim());
    offset = range.end;
  }
  tp.dispose();
  return out;
}

void main() {
  test('한글 낱말 글자 사이에만 붙임 표시를 넣고, 띄어쓰기·영어·숫자는 그대로', () {
    expect(keepWords('넣어 보세요'), '넣\u2060어 보\u2060세\u2060요');
    expect(keepWords('AI 3장'), 'AI 3\u2060장');
    expect(keepWords('PRO plan'), 'PRO plan');
    expect(keepWords('한'), '한');
    expect(keepWords('줄\n바꿈'), '줄\n바\u2060꿈');
  });

  testWidgets('그냥 두면 낱말 중간에서 끊기고, keepWords 면 띄어쓰기에서 끊긴다', (tester) async {
    const text = '사진을 넣어 보세요';
    // 시험 글꼴은 글자 하나 = 10. 홈 배너에서 본 그대로 '보세 / 요' 로 끊긴다.
    final plain = _lines(text, 90);
    expect(plain, ['사진을 넣어 보세', '요']);
    final kept = _lines(keepWords(text), 90);
    expect(kept, ['사진을 넣어', '보세요']);
  });

  testWidgets('낱말 하나가 칸보다 길면 넘치지 않고 그 안에서 끊는다', (tester) async {
    final lines = _lines(keepWords('아주아주긴낱말하나입니다'), 50);
    expect(lines.length, greaterThan(1));
    expect(lines.join(), '아주아주긴낱말하나입니다');
  });

  testWidgets('화면 읽기는 원래 글로 읽는다', (tester) async {
    await tester.pumpWidget(
      const Directionality(textDirection: TextDirection.ltr, child: KeepWordsText('넣어 보세요')),
    );
    expect(find.bySemanticsLabel('넣어 보세요'), findsOneWidget);
  });
}
