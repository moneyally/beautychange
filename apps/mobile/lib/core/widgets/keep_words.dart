import 'package:material_ui/material_ui.dart';

/// 줄을 낱말 사이(띄어쓰기)에서만 바꾸게 한다 — 한국어가 '보세/요'처럼 글자 중간에서 끊기지 않게.
///
/// 한글이 든 낱말의 글자(자소 묶음) 사이에 보이지 않는 U+2060 WORD JOINER 를 넣는다(유니코드 줄바꿈 규칙 UAX #14 의
/// WJ = 앞뒤로 끊지 않음). 공개 패키지 text_ko(MIT, github.com/curogom/text_ko)가 쓰는 방법과 같다.
/// 낱말 하나가 칸보다 길면 엔진이 그 안에서 끊는다(시험으로 확인). 읽어 주기는 원래 글로 한다.
String keepWords(String text) => text.splitMapJoin(
  _space,
  onMatch: (m) => m[0]!,
  onNonMatch: (word) {
    if (!_hangul.hasMatch(word)) return word;
    final chars = word.characters;
    return chars.length < 2 ? word : chars.join(_joiner);
  },
);

const _joiner = '\u2060';
final _space = RegExp(r'\s+');
final _hangul = RegExp(r'[\u1100-\u11FF\u3130-\u318F\uA960-\uA97F\uAC00-\uD7AF\uD7B0-\uD7FF]');

/// [keepWords] 를 쓴 글자. 화면 읽기·복사 기준은 원래 글.
class KeepWordsText extends StatelessWidget {
  const new(this.text, {super.key, this.style, this.textAlign, this.maxLines, this.overflow});

  final String text;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;

  @override
  Widget build(BuildContext context) => Text(
    keepWords(text),
    style: style,
    textAlign: textAlign,
    maxLines: maxLines,
    overflow: overflow,
    semanticsLabel: text,
  );
}
