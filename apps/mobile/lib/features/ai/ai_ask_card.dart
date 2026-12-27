import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/widgets/swipe_dismiss.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:material_ui/material_ui.dart';

/// 직접 쓴 답 상한 (질문·앞 말과 같이 서버 말 상한 안에 들어가게).
const aiAskTypedMax = 60;

/// 카드 답을 서버에 보낼 말로: 앞에 보낸 말 + 질문마다 고른 것. 서버 말 상한([aiPromptMaxChars]) 안에서
/// 답은 다 남기고 앞 말을 줄인다 (답이 빠지면 소담이 또 묻는다).
String aiAnswerPrompt(String words, List<(String, String)> answers) {
  final tail = [for (final (q, a) in answers) '- $q → $a'].join('\n');
  const head = '\n\nAnswers to your questions:\n';
  final room = aiPromptMaxChars - head.characters.length - tail.characters.length;
  final w = words.trim();
  final kept = room <= 0
      ? ''
      : w.characters.length <= room
      ? w
      : '${w.characters.take(room - 1)}…';
  return '$kept$head$tail'.characters.take(aiPromptMaxChars).toString().trim();
}

/// 소담이 되묻는 카드 (클로드 앱의 고르기 카드처럼, 오너 2026-12-27): 입력창 자리에 떠서 질문을 한 장씩 보인다.
/// 좌우로 밀거나 ‹ › 로 넘기고, 고를 것을 누르거나 직접 쓴다. 질문·고를 것은 소담이 쓴 글 그대로 (앱은 지어내지 않는다).
/// 다 답하면 [onSend] (질문, 답) 목록, 하나도 안 고르고 끝나면 [onClose].
class AiAskCard extends StatefulWidget {
  const new({super.key, required this.asks, required this.onSend, required this.onClose});

  final List<AiAsk> asks;
  final ValueChanged<List<(String, String)>> onSend;
  final VoidCallback onClose;

  @override
  State<AiAskCard> createState() => _AiAskCardState();
}

class _AiAskCardState extends State<AiAskCard> {
  int _at = 0;
  final _picked = <int, int>{};
  late final List<TextEditingController> _typed = [
    for (final _ in widget.asks) TextEditingController(),
  ];

  @override
  void dispose() {
    for (final c in _typed) {
      c.dispose();
    }
    super.dispose();
  }

  int get _n => widget.asks.length;

  String? _answer(int i) {
    final typed = _typed[i].text.trim();
    if (typed.isNotEmpty) return typed;
    final p = _picked[i];
    return p == null ? null : widget.asks[i].options[p].label;
  }

  void _go(int i) {
    if (i < 0 || i >= _n) return;
    FocusScope.of(context).unfocus();
    setState(() => _at = i);
  }

  void _advance() => _at < _n - 1 ? _go(_at + 1) : _finish();

  void _skip() {
    setState(() {
      _picked.remove(_at);
      _typed[_at].clear();
    });
    _advance();
  }

  void _finish() {
    final answers = [
      for (var i = 0; i < _n; i++)
        if (_answer(i) case final a?) (widget.asks[i].question, a),
    ];
    if (answers.isEmpty) {
      widget.onClose();
    } else {
      widget.onSend(answers);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final text = Theme.of(context).textTheme;
    final ask = widget.asks[_at];
    final last = _at == _n - 1;
    final answered = _answer(_at) != null;
    final reduce = MediaQuery.disableAnimationsOf(context);

    Widget option(int i, AiAskOption o) {
      final on = _picked[_at] == i && _typed[_at].text.trim().isEmpty;
      return Semantics(
        selected: on,
        button: true,
        child: InkWell(
          key: ValueKey('ai.ask.option.$_at.$i'),
          borderRadius: BorderRadius.circular(BcRadius.md),
          onTap: () => setState(() {
            _picked[_at] = i;
            _typed[_at].clear();
          }),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: BcSize.touchTarget),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: BcSpace.md),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(o.label, style: text.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
                        if (o.detail.isNotEmpty) ...[
                          const SizedBox(height: BcSpace.xxs),
                          Text(o.detail, style: text.bodyMedium?.copyWith(color: p.textSecondary)),
                        ],
                      ],
                    ),
                  ),
                  AnimatedOpacity(
                    opacity: on ? 1 : 0,
                    duration: reduce ? Duration.zero : BcMotion.fast,
                    child: Icon(Icons.check_rounded, color: p.accent),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final page = Column(
      key: ValueKey('ai.ask.page.$_at'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          ask.question,
          key: const ValueKey('ai.ask.question'),
          style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: BcSpace.sm),
        for (final (i, o) in ask.options.indexed) ...[
          option(i, o),
          Divider(height: 1, color: p.border),
        ],
        TextField(
          key: ValueKey('ai.ask.type.$_at'),
          controller: _typed[_at],
          maxLength: aiAskTypedMax,
          textInputAction: last ? TextInputAction.send : TextInputAction.next,
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) {
            if (_answer(_at) != null) _advance();
          },
          decoration: InputDecoration(
            hintText: l.aiAskTypeHint,
            counterText: '',
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            contentPadding: const EdgeInsets.symmetric(vertical: BcSpace.md),
          ),
        ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(BcSpace.md, BcSpace.xs, BcSpace.md, BcSpace.sm),
      child: DecoratedBox(
        key: const ValueKey('ai.ask.card'),
        decoration: ShapeDecoration(
          color: p.canvas,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(BcSize.composerRadius),
            side: BorderSide(color: p.glassEdge),
          ),
          shadows: [BoxShadow(color: p.shadow, blurRadius: BcSpace.lg, offset: const Offset(0, 2))],
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(BcSpace.xl, BcSpace.sm, BcSpace.sm, BcSpace.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  if (_n > 1) ...[
                    IconButton(
                      key: const ValueKey('ai.ask.prev'),
                      tooltip: l.aiAskPrevTooltip,
                      onPressed: _at > 0 ? () => _go(_at - 1) : null,
                      icon: const Icon(Icons.chevron_left_rounded),
                    ),
                    Text(
                      l.aiAskPage(_at + 1, _n),
                      style: text.labelLarge?.copyWith(color: p.textSecondary),
                    ),
                    IconButton(
                      key: const ValueKey('ai.ask.fwd'),
                      tooltip: l.aiAskNextTooltip,
                      onPressed: last ? null : () => _go(_at + 1),
                      icon: const Icon(Icons.chevron_right_rounded),
                    ),
                  ],
                  const Spacer(),
                  IconButton(
                    key: const ValueKey('ai.ask.close'),
                    tooltip: l.commonClose,
                    onPressed: widget.onClose,
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(right: BcSpace.md),
                // 좌우로 밀어 넘긴다 (클로드 카드처럼). 높이는 질문마다 달라서 한 장씩 그린다.
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onHorizontalDragEnd: (d) {
                    final v = d.primaryVelocity ?? 0;
                    if (v < -SwipeDismiss.flingSpeed) _go(_at + 1);
                    if (v > SwipeDismiss.flingSpeed) _go(_at - 1);
                  },
                  child: AnimatedSize(
                    duration: reduce ? Duration.zero : BcMotion.fast,
                    alignment: Alignment.topCenter,
                    child: AnimatedSwitcher(
                      duration: reduce ? Duration.zero : BcMotion.fast,
                      child: page,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: BcSpace.md),
              Padding(
                padding: const EdgeInsets.only(right: BcSpace.md),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        key: const ValueKey('ai.ask.skip'),
                        onPressed: _skip,
                        child: Text(l.aiAskSkipButton),
                      ),
                    ),
                    const SizedBox(width: BcSpace.md),
                    Expanded(
                      child: FilledButton(
                        key: const ValueKey('ai.ask.next'),
                        onPressed: answered ? _advance : null,
                        child: Text(last ? l.aiAskSendButton : l.aiAskNextButton),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
