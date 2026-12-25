import 'dart:async';

import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// 글 복사 단추. 누르면 아이콘이 잠깐 ✓ 로 바뀐다 (알림이 화면을 덮지 않게). 읽어 주기로는 '복사했어요'.
class PromptCopyButton extends StatefulWidget {
  const new({super.key, required this.text});

  final String text;

  @override
  State<PromptCopyButton> createState() => _PromptCopyButtonState();
}

class _PromptCopyButtonState extends State<PromptCopyButton> {
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.text));
    if (!mounted) return;
    setState(() {
      _timer?.cancel();
      _timer = Timer(BcMotion.copied, () => setState(() => _timer = null));
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final done = _timer != null;
    return Semantics(
      liveRegion: done,
      child: IconButton(
        tooltip: done ? l.aiPromptCopied : l.aiPromptCopy,
        iconSize: BcSize.backIcon,
        color: BcTheme.of(context).textSecondary,
        onPressed: () => unawaited(_copy()),
        icon: Icon(done ? Icons.check_rounded : Icons.copy_rounded),
      ),
    );
  }
}
