import 'dart:async';

import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/widgets/bc_top_bar.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// 말로 만드는 길.
typedef EffectWriter = ({
  /// 말을 보내도 되는지 (처음 한 번 묻는다).
  Future<bool> Function() agree,

  /// 말과 지금 만들던 것 → 새로 섞은 것. 안 되면 [AiApiException].
  Future<EffectWords> Function(String words, EffectMix now) write,
});

/// 말로 만들기 (ADR 0068): 키보드 위 한 줄. 카메라는 그대로 비치고, 보내면 바로 얼굴에 나타난다.
///
/// 한 번 만들고 닫히지 않는다 → 보면서 "더 크게", "테만 하늘색" 하고 이어서 바꾼다. 닫으면 조각 판에서 손으로 다듬는다.
Future<void> showEffectWords(
  BuildContext context, {
  required EffectMix now,
  required EffectWriter by,
  required ValueChanged<EffectMix> onMade,
}) => showModalBottomSheet<void>(
  // 떠 있는 탭 알약 위로 (ADR 0074).
  useRootNavigator: true,
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  barrierColor: Colors.transparent,
  showDragHandle: false,
  builder: (_) => EffectWordsPanel(now: now, by: by, onMade: onMade),
);

/// 키보드 위에 뜨는 줄의 높이 (보기 단추까지).
const double effectWordsHeight =
    BcSpace.md * 2 + BcSpace.sm * 2 + BcSize.touchTarget * 3 + BcSpace.xs * 2;

class EffectWordsPanel extends StatefulWidget {
  const new({super.key, required this.now, required this.by, required this.onMade});

  final EffectMix now;
  final EffectWriter by;
  final ValueChanged<EffectMix> onMade;

  @override
  State<EffectWordsPanel> createState() => _EffectWordsPanelState();
}

class _EffectWordsPanelState extends State<EffectWordsPanel> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  late EffectMix _now = widget.now;

  /// 되돌릴 것들 (마지막이 바로 앞).
  final List<EffectMix> _past = [];
  bool _busy = false;
  String? _note;

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _send([String? example]) async {
    final words = (example ?? _text.text).trim();
    if (words.isEmpty || _busy) return;
    if (!await widget.by.agree() || !mounted) return;
    final l = AppLocalizations.of(context);
    if (example != null) _text.text = example;
    setState(() {
      _busy = true;
      _note = null;
    });
    String note;
    try {
      final r = await widget.by.write(words, _now);
      if (!mounted) return;
      if (r.mix.isEmpty) {
        note = l.effectWordsNothing;
      } else {
        unawaited(HapticFeedback.mediumImpact());
        _past.add(_now);
        _now = r.mix;
        widget.onMade(r.mix);
        _text.clear();
        note = r.leftOut ? l.effectWordsLeftOut : l.effectWordsMade;
      }
    } on AiApiException catch (e) {
      note = switch (e.code) {
        'network' => l.aiErrorNetwork,
        'daily_limit' => l.effectWordsLimit,
        'minor_restricted' => l.aiErrorMinor,
        _ => l.effectWordsBusy,
      };
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _note = note;
    });
    _focus.requestFocus();
  }

  void _undo() {
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _now = _past.removeLast();
      _note = null;
    });
    widget.onMade(_now);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final theme = Theme.of(context);
    return SingleChildScrollView(
      key: const ValueKey('words'),
      padding: EdgeInsets.fromLTRB(
        0,
        BcSpace.md,
        0,
        BcSpace.md +
            (MediaQuery.viewInsetsOf(context).bottom > 0
                ? MediaQuery.viewInsetsOf(context).bottom
                : MediaQuery.paddingOf(context).bottom),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: BcSpace.sm,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg),
            child: Row(
              children: [
                IconButton(
                  key: const ValueKey('words.close'),
                  style: bcRoundStyle(p),
                  tooltip: l.commonClose,
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.keyboard_arrow_down),
                ),
                const SizedBox(width: BcSpace.md),
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      _busy ? l.effectWordsMaking : _note ?? l.effectWordsPrivacy,
                      key: const ValueKey('words.note'),
                      style: theme.textTheme.bodySmall?.copyWith(color: p.textSecondary),
                    ),
                  ),
                ),
                if (_past.isNotEmpty)
                  IconButton(
                    key: const ValueKey('words.undo'),
                    tooltip: l.editorUndo,
                    onPressed: _busy ? null : _undo,
                    icon: const Icon(Icons.undo),
                  ),
              ],
            ),
          ),
          // 무엇을 적을지 막막할 때. 한 번 만들고 나면 자리를 비운다.
          if (_past.isEmpty && _text.text.isEmpty)
            SizedBox(
              height: BcSize.touchTarget,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg),
                children: [
                  for (final (i, e) in [
                    l.effectWordsExample1,
                    l.effectWordsExample2,
                    l.effectWordsExample3,
                  ].indexed)
                    Padding(
                      padding: const EdgeInsets.only(right: BcSpace.sm),
                      child: ActionChip(
                        key: ValueKey('words.example.$i'),
                        label: Text(e),
                        onPressed: _busy ? null : () => unawaited(_send(e)),
                      ),
                    ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(BcSize.composerRadius),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  const SizedBox(width: BcSpace.xl),
                  Expanded(
                    child: TextField(
                      key: const ValueKey('words.input'),
                      controller: _text,
                      focusNode: _focus,
                      autofocus: true,
                      readOnly: _busy,
                      maxLength: effectWordsMax,
                      minLines: 1,
                      maxLines: 3,
                      textInputAction: TextInputAction.send,
                      onChanged: (_) => setState(() {}),
                      onSubmitted: (_) => unawaited(_send()),
                      style: theme.textTheme.bodyLarge,
                      decoration: InputDecoration(
                        hintText: _past.isEmpty ? l.effectWordsHint : l.effectWordsMore,
                        hintMaxLines: 1,
                        counterText: '',
                        isDense: true,
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(vertical: BcSpace.lg),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(BcSpace.xs),
                    child: _busy
                        ? const SizedBox.square(
                            dimension: BcSize.touchTarget,
                            child: Padding(
                              padding: EdgeInsets.all(BcSpace.md),
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        : IconButton.filled(
                            key: const ValueKey('words.send'),
                            tooltip: l.effectWordsSend,
                            onPressed: _text.text.trim().isEmpty ? null : () => unawaited(_send()),
                            icon: const Icon(Icons.arrow_upward),
                          ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
