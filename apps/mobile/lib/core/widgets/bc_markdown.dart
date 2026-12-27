import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:material_ui/material_ui.dart';

/// 마크다운 한 덩어리.
enum MdKind { paragraph, heading, bullet, number }

@immutable
class MdBlock {
  const new(this.kind, this.text, {this.mark = ''});

  final MdKind kind;
  final String text;

  /// 번호 목록의 번호 ('1.').
  final String mark;

  @override
  bool operator ==(Object other) =>
      other is MdBlock && other.kind == kind && other.text == text && other.mark == mark;

  @override
  int get hashCode => Object.hash(kind, text, mark);

  @override
  String toString() => '$kind($mark$text)';
}

final _heading = RegExp(r'^\s{0,3}#{1,6}\s+(.*)$');
final _bullet = RegExp(r'^\s*[-*•]\s+(.*)$');
final _number = RegExp(r'^\s*(\d{1,3})[.)]\s+(.*)$');
final _fence = RegExp(r'^\s*(```|~~~)');

/// 소담 답(ADR 0075)을 덩어리로: 문단(빈 줄로 나눔, 줄바꿈은 그대로), '#' 제목, '- '·'* ' 목록, '1. ' 번호 목록.
/// 코드 칸 울타리(```)는 떼고 안의 글은 문단으로 (서버가 코드를 막지만 새어 나와도 기호가 보이지 않게).
/// 링크·표·그림·HTML 은 따로 그리지 않고 글자 그대로 둔다.
List<MdBlock> parseMarkdown(String source) {
  final out = <MdBlock>[];
  final para = <String>[];
  void flush() {
    if (para.isNotEmpty) {
      out.add(MdBlock(MdKind.paragraph, para.join('\n').trim()));
      para.clear();
    }
  }

  for (final raw in source.replaceAll('\r', '').split('\n')) {
    if (_fence.hasMatch(raw)) continue;
    if (raw.trim().isEmpty) {
      flush();
      continue;
    }
    if (_heading.firstMatch(raw) case final m?) {
      flush();
      out.add(MdBlock(MdKind.heading, m[1]!.trim()));
    } else if (_number.firstMatch(raw) case final m?) {
      flush();
      out.add(MdBlock(MdKind.number, m[2]!.trim(), mark: '${m[1]}.'));
    } else if (_bullet.firstMatch(raw) case final m?) {
      flush();
      out.add(MdBlock(MdKind.bullet, m[1]!.trim()));
    } else {
      para.add(raw.trimRight());
    }
  }
  flush();
  return [
    for (final b in out)
      if (b.text.isNotEmpty) b,
  ];
}

final _inline = RegExp(r'\*\*(.+?)\*\*|__(.+?)__|`([^`]+)`|\*([^*\s][^*]*?)\*');

/// 한 줄 안의 꾸밈: **굵게**·__굵게__, *기울임*, `짧은 글자`(바탕만 살짝). 짝이 안 맞는 기호는 글자 그대로.
List<InlineSpan> markdownSpans(String text, TextStyle base, {Color? codeBackground}) {
  final spans = <InlineSpan>[];
  var at = 0;
  for (final m in _inline.allMatches(text)) {
    if (m.start > at) spans.add(TextSpan(text: text.substring(at, m.start)));
    if (m[1] != null || m[2] != null) {
      spans.add(
        TextSpan(
          text: m[1] ?? m[2],
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      );
    } else if (m[3] != null) {
      spans.add(
        TextSpan(
          text: m[3],
          style: TextStyle(backgroundColor: codeBackground),
        ),
      );
    } else {
      spans.add(
        TextSpan(
          text: m[4],
          style: const TextStyle(fontStyle: FontStyle.italic),
        ),
      );
    }
    at = m.end;
  }
  if (at < text.length) spans.add(TextSpan(text: text.substring(at)));
  return spans;
}

/// 마크다운 글 (소담 답). 길게 눌러 고르고 복사할 수 있게 [SelectionArea] 안에서 쓴다.
class BcMarkdown extends StatelessWidget {
  const new(this.text, {super.key, this.style});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = BcTheme.of(context);
    final base = style ?? theme.textTheme.bodyLarge ?? const TextStyle();
    final blocks = parseMarkdown(text);
    Widget line(String t, TextStyle s) => Text.rich(
      TextSpan(
        style: s,
        children: markdownSpans(t, s, codeBackground: p.surfaceSelected),
      ),
    );
    Widget item(String mark, String t) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: BcSpace.xl,
          child: Text(mark, style: base.copyWith(color: p.textSecondary)),
        ),
        Expanded(child: line(t, base)),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, b) in blocks.indexed) ...[
          if (i > 0)
            SizedBox(
              height: b.kind == blocks[i - 1].kind && b.kind != MdKind.paragraph
                  ? BcSpace.xs
                  : BcSpace.md,
            ),
          switch (b.kind) {
            MdKind.paragraph => line(b.text, base),
            MdKind.heading => line(
              b.text,
              theme.textTheme.titleMedium ?? base.copyWith(fontWeight: FontWeight.w700),
            ),
            MdKind.bullet => item('•', b.text),
            MdKind.number => item(b.mark, b.text),
          },
        ],
      ],
    );
  }
}
