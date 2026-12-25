import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/l10n/ai_labels.g.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:material_ui/material_ui.dart';

/// 고르기 단추(옷·배경·머리·표정)와 글 칸을 잇는 규칙.
///
/// 원본은 **글 하나**다. 단추는 글에서 제 말을 찾아 바꿔 적을 뿐이라, 사람이 고쳐 쓴 말과 단추가 따로 놀지 않는다.
class AiOptionText {
  const new _();

  /// 처음 적혀 있는 말: 묶음마다 첫 번째.
  static String initial(AppLocalizations l, List<AiOptionDef> options) =>
      [for (final o in options) aiOptionLabel(l, o.choices.first)].join(', ');

  /// 글에 들어 있는 [option] 의 말 (ARB 키). 없으면 null.
  static String? picked(AppLocalizations l, AiOptionDef option, String text) {
    for (final c in option.choices) {
      if (text.contains(aiOptionLabel(l, c))) return c;
    }
    return null;
  }

  /// [choice] 를 고른 뒤의 글. 같은 묶음의 말이 있으면 그 자리에서 바꾸고, 없으면 끝에 더한다.
  /// 글자 수를 넘기면 null (못 고른다).
  static String? choose(AppLocalizations l, AiOptionDef option, String choice, String text) {
    final want = aiOptionLabel(l, choice);
    final now = picked(l, option, text);
    final trimmed = text.trim();
    final next = now != null
        ? text.replaceFirst(aiOptionLabel(l, now), want)
        : trimmed.isEmpty
        ? want
        : '${trimmed.replaceFirst(RegExp(r'[,，]+$'), '')}, $want';
    return next.characters.length > aiPromptMaxChars ? null : next;
  }
}

/// 묶음마다 한 줄. 누르면 [controller] 의 글이 바뀐다.
class AiOptionChips extends StatelessWidget {
  const new({super.key, required this.options, required this.controller, required this.onChanged});

  final List<AiOptionDef> options;
  final TextEditingController controller;
  final VoidCallback onChanged;

  void _tap(AppLocalizations l, AiOptionDef option, String choice) {
    final next = AiOptionText.choose(l, option, choice, controller.text);
    if (next == null || next == controller.text) return;
    controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final o in options) ...[
            const SizedBox(height: BcSpace.lg),
            Text(aiOptionLabel(l, o.label), style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: BcSpace.sm),
            Wrap(
              spacing: BcSpace.sm,
              runSpacing: BcSpace.sm,
              children: [
                for (final c in o.choices)
                  ChoiceChip(
                    key: ValueKey('ai.option.$c'),
                    label: Text(aiOptionLabel(l, c)),
                    selected: AiOptionText.picked(l, o, controller.text) == c,
                    onSelected: (_) => _tap(l, o, c),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
