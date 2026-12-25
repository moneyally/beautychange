import 'dart:async';

import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// 복사해 온 문장을 말 적는 칸에 넣는 단추. 비어 있을 때만 보인다 (적던 말을 덮지 않게 — 중간에 넣기는 길게 누르는 기본 메뉴로).
///
/// 누르기 전에는 클립보드를 읽지 않는다: 아이폰은 앱이 읽으면 '붙여넣기 허용' 창을, 안드로이드는 알림을 띄운다
/// (docs/research/ai_prompt_ux_2026-12-24.md 2장).
class PromptPasteButton extends StatelessWidget {
  const new({super.key, required this.controller, required this.onPasted});

  final TextEditingController controller;
  final VoidCallback onPasted;

  Future<void> _paste(BuildContext context) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!context.mounted) return;
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      messenger.showSnackBar(SnackBar(content: Text(l.aiPasteEmptyToast)));
      return;
    }
    // 글자 단위로 자른다 (이모지가 반으로 쪼개지지 않게).
    final fit = text.characters.take(aiPromptMaxChars).toString();
    controller.value = TextEditingValue(
      text: fit,
      selection: TextSelection.collapsed(offset: fit.length),
    );
    onPasted();
    if (fit.length < text.length) {
      messenger.showSnackBar(SnackBar(content: Text(l.aiPasteCutToast(aiPromptMaxChars))));
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: controller,
    builder: (context, value, _) => value.text.isNotEmpty
        ? const SizedBox.shrink()
        : IconButton(
            key: const ValueKey('ai.paste'),
            tooltip: AppLocalizations.of(context).aiPasteButton,
            iconSize: BcSize.backIcon,
            color: BcTheme.of(context).textSecondary,
            onPressed: () => unawaited(_paste(context)),
            icon: const Icon(Icons.content_paste_rounded),
          ),
  );
}
