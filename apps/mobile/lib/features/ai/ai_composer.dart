import 'dart:async';
import 'dart:io';

import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/widgets/bc_fade.dart';
import 'package:beautychange/core/widgets/bc_pressable.dart';
import 'package:beautychange/features/ai/prompt_copy.dart';
import 'package:beautychange/features/ai/prompt_paste.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// 소담 입력창: 한 알약 안에 (+) · 말 · 붙여넣기 · 보내기 ↑.
///
/// - 쓰기 시작하거나 사진을 넣으면 위로 커진다: 사진 줄(여러 장, 하나씩 ✕)이 맨 위, 말, 맨 아래에 단추 줄.
/// - 붙여넣기: 복사해 둔 사진이면 사진으로 붙고, 글이면 말 칸에 들어간다. 키보드에서 고른 사진(안드로이드)도 붙는다.
/// - 길게 적으면 여섯 줄까지 늘어나고 그 뒤로는 안에서 넘긴다. 네 줄을 넘으면 '크게 쓰기'가 나온다.
/// - 만드는 동안 보내기 자리가 멈추기 ■로 바뀐다. 그동안에도 다음 말을 적어 둘 수 있다.
class AiComposer extends StatefulWidget {
  const new({
    super.key,
    required this.controller,
    required this.focus,
    required this.photos,
    required this.hint,
    required this.making,
    required this.onPhoto,
    required this.onRemovePhoto,
    required this.onSend,
    required this.onStop,
    this.onPasteImage,
  });

  final TextEditingController controller;
  final FocusNode focus;

  /// 붙은 사진 (보낼 순서).
  final List<String> photos;
  final String hint;
  final bool making;
  final VoidCallback onPhoto;
  final ValueChanged<int> onRemovePhoto;
  final VoidCallback onSend;
  final VoidCallback onStop;

  /// 붙여넣었거나 키보드에서 넣은 사진 바이트.
  final Future<void> Function(Uint8List bytes)? onPasteImage;

  static const maxLines = 6;

  /// 이만큼 줄이 쌓이면 '크게 쓰기'를 보인다.
  static const expandFrom = 4;

  @override
  State<AiComposer> createState() => _AiComposerState();
}

class _AiComposerState extends State<AiComposer> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
    widget.focus.addListener(_changed);
  }

  @override
  void didUpdateWidget(AiComposer old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_changed);
      widget.controller.addListener(_changed);
    }
    if (old.focus != widget.focus) {
      old.focus.removeListener(_changed);
      widget.focus.addListener(_changed);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    widget.focus.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  int _lines(TextStyle? style, double width) {
    if (widget.controller.text.isEmpty) return 0;
    final painter = TextPainter(
      text: TextSpan(text: widget.controller.text, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: width);
    final n = painter.computeLineMetrics().length;
    painter.dispose();
    return n;
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final theme = Theme.of(context);
    final text = widget.controller.text;
    final photos = widget.photos;
    final open = widget.focus.hasFocus || text.isNotEmpty || photos.isNotEmpty;
    final style = theme.textTheme.bodyLarge;
    final used = text.characters.length;
    final canSend = text.trim().isNotEmpty && !widget.making;
    final pasteImage = widget.onPasteImage;
    const button = BcSize.touchTarget;

    Widget small(String key, String tip, IconData icon, VoidCallback onTap) => IconButton(
      key: ValueKey(key),
      tooltip: tip,
      onPressed: onTap,
      iconSize: BcSize.backIcon,
      color: p.textSecondary,
      icon: Icon(icon),
    );

    final field = TextField(
      key: const ValueKey('ai.tab.input'),
      controller: widget.controller,
      focusNode: widget.focus,
      maxLength: aiPromptMaxChars,
      maxLengthEnforcement: MaxLengthEnforcement.enforced,
      minLines: 1,
      maxLines: AiComposer.maxLines,
      keyboardType: TextInputType.multiline,
      style: style,
      // 키보드의 사진·스티커 넣기 (안드로이드 키보드). 서버가 받는 형식만.
      contentInsertionConfiguration: pasteImage == null
          ? null
          : ContentInsertionConfiguration(
              allowedMimeTypes: const ['image/png', 'image/jpeg', 'image/webp'],
              onContentInserted: (c) {
                final data = c.data;
                if (data != null && data.isNotEmpty) unawaited(pasteImage(data));
              },
            ),
      decoration: InputDecoration(
        hintText: widget.hint,
        hintMaxLines: 1,
        counterText: '',
        isDense: true,
        filled: false,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        contentPadding: EdgeInsets.zero,
      ),
    );

    return CustomPaint(
      painter: BcFadePainter(p.canvas),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(BcSpace.md, BcSpace.xs, BcSpace.md, BcSpace.sm),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(BcSize.composerRadius),
          ),
          child: LayoutBuilder(
            builder: (context, box) {
              final wide = _lines(style, box.maxWidth - BcSpace.xl * 2) >= AiComposer.expandFrom;
              return AnimatedSize(
                duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : BcMotion.fast,
                alignment: Alignment.bottomCenter,
                curve: Curves.easeOut,
                // 닫힘 ↔ 열림에서 글 칸은 같은 것이라 키보드·커서가 그대로다 (여백만 바뀐다).
                child: Stack(
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (photos.isNotEmpty)
                          SizedBox(
                            key: const ValueKey('ai.tab.photos'),
                            height: BcSize.composerPhoto + BcSpace.lg + BcSpace.md,
                            child: ListView(
                              scrollDirection: Axis.horizontal,
                              padding: const EdgeInsets.fromLTRB(BcSpace.md, BcSpace.md, 0, 0),
                              children: [
                                for (final (i, path) in photos.indexed)
                                  Padding(
                                    padding: const EdgeInsets.only(right: BcSpace.xs),
                                    child: _PhotoChip(
                                      index: i,
                                      path: path,
                                      onTap: widget.onPhoto,
                                      onRemove: () => widget.onRemovePhoto(i),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        Padding(
                          key: const ValueKey('ai.tab.inputBox'),
                          padding: open
                              ? EdgeInsets.fromLTRB(
                                  BcSpace.xl,
                                  BcSpace.lg,
                                  wide ? BcSize.touchTarget : BcSpace.xl,
                                  button + BcSpace.md,
                                )
                              : const EdgeInsets.fromLTRB(
                                  button + BcSpace.sm,
                                  BcSpace.lg,
                                  button * 2 + BcSpace.sm,
                                  BcSpace.lg,
                                ),
                          child: field,
                        ),
                      ],
                    ),
                    Positioned(
                      left: BcSpace.xs,
                      bottom: BcSpace.xs,
                      child: IconButton(
                        key: const ValueKey('ai.tab.photo'),
                        tooltip: l.aiTabPhotoButton,
                        style: IconButton.styleFrom(
                          backgroundColor: p.surfaceSelected,
                          foregroundColor: p.textPrimary,
                          fixedSize: const Size.square(BcSize.composerButton),
                          minimumSize: const Size.square(BcSize.composerButton),
                          padding: EdgeInsets.zero,
                          tapTargetSize: MaterialTapTargetSize.padded,
                        ),
                        onPressed: widget.onPhoto,
                        icon: const Icon(Icons.add_rounded),
                      ),
                    ),
                    Positioned(
                      right: BcSpace.xs,
                      bottom: BcSpace.xs,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (used >= aiPromptMaxChars * 0.8)
                            Text(
                              l.aiPromptCount(used, aiPromptMaxChars),
                              style: theme.textTheme.bodySmall,
                            ),
                          if (text.isNotEmpty) ...[
                            small(
                              'ai.tab.clear',
                              l.aiPromptClear,
                              Icons.backspace_outlined,
                              widget.controller.clear,
                            ),
                            PromptCopyButton(key: const ValueKey('ai.tab.copy'), text: text),
                          ] else
                            PromptPasteButton(
                              controller: widget.controller,
                              onPasted: _changed,
                              onImage: pasteImage,
                            ),
                          _SendButton(
                            making: widget.making,
                            onSend: canSend ? widget.onSend : null,
                            onStop: widget.onStop,
                          ),
                        ],
                      ),
                    ),
                    if (wide)
                      Positioned(
                        right: 0,
                        top: photos.isEmpty ? 0 : BcSpace.xs,
                        child: small(
                          'ai.tab.expand',
                          l.aiPromptExpand,
                          Icons.open_in_full_rounded,
                          () => unawaited(showBigPrompt(context, widget.controller, widget.hint)),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// 보내기 ↑ / 멈추기 ■ — 같은 자리, 같은 검은 동그라미.
class _SendButton extends StatelessWidget {
  const new({required this.making, required this.onSend, required this.onStop});

  final bool making;
  final VoidCallback? onSend;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    return IconButton(
      key: ValueKey(making ? 'ai.tab.stop' : 'ai.tab.send'),
      tooltip: making ? l.aiStopButton : l.aiTabSendButton,
      style: IconButton.styleFrom(
        backgroundColor: p.textPrimary,
        foregroundColor: p.canvas,
        disabledBackgroundColor: p.surfaceSelected,
        disabledForegroundColor: p.textTertiary,
        fixedSize: const Size.square(BcSize.composerButton),
        minimumSize: const Size.square(BcSize.composerButton),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.padded,
      ),
      onPressed: making ? onStop : onSend,
      icon: Icon(making ? Icons.stop_rounded : Icons.arrow_upward_rounded),
    );
  }
}

/// 입력창 위 사진 한 장: 누르면 사진을 더 넣고, ✕ 로 이 장만 뺀다.
class _PhotoChip extends StatelessWidget {
  const new({required this.index, required this.path, required this.onTap, required this.onRemove});

  final int index;
  final String path;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    return SizedBox(
      width: BcSize.composerPhoto + BcSpace.lg,
      height: BcSize.composerPhoto + BcSpace.lg,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            bottom: 0,
            child: Semantics(
              button: true,
              label: l.aiTabPhotoButton,
              excludeSemantics: true,
              child: BcPressable(
                child: GestureDetector(
                  key: ValueKey('ai.tab.photoChip.$index'),
                  onTap: onTap,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(BcRadius.lg),
                    child: SizedBox.square(
                      dimension: BcSize.composerPhoto,
                      child: Image.file(
                        File(path),
                        fit: BoxFit.cover,
                        cacheWidth: 240,
                        errorBuilder: (_, _, _) => ColoredBox(
                          color: p.surfaceSelected,
                          child: Icon(Icons.image_outlined, color: p.textTertiary),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            right: 0,
            top: 0,
            child: IconButton(
              key: ValueKey('ai.tab.photoRemove.$index'),
              tooltip: l.aiSlotRemove,
              style: IconButton.styleFrom(
                backgroundColor: p.textPrimary,
                foregroundColor: p.canvas,
                fixedSize: const Size.square(BcSpace.xxl),
                minimumSize: const Size.square(BcSpace.xxl),
                padding: EdgeInsets.zero,
                iconSize: BcSpace.lg,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: onRemove,
              icon: const Icon(Icons.close_rounded),
            ),
          ),
        ],
      ),
    );
  }
}

/// 긴 말을 화면 가득 넓게 쓰기. 같은 글이라 닫으면 입력창에 그대로 있다.
Future<void> showBigPrompt(BuildContext context, TextEditingController controller, String hint) {
  final l = AppLocalizations.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    useRootNavigator: true,
    builder: (context) => Padding(
      padding: EdgeInsets.fromLTRB(
        BcSpace.xl,
        0,
        BcSpace.xl,
        MediaQuery.viewInsetsOf(context).bottom + BcSpace.lg,
      ),
      child: Column(
        children: [
          Expanded(
            child: TextField(
              key: const ValueKey('ai.big.input'),
              controller: controller,
              autofocus: true,
              expands: true,
              maxLines: null,
              maxLength: aiPromptMaxChars,
              textAlignVertical: TextAlignVertical.top,
              keyboardType: TextInputType.multiline,
              style: Theme.of(context).textTheme.bodyLarge,
              decoration: InputDecoration(
                hintText: hint,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
          const SizedBox(height: BcSpace.md),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const ValueKey('ai.big.done'),
              onPressed: () => Navigator.of(context).pop(),
              child: Text(l.commonDone),
            ),
          ),
        ],
      ),
    ),
  );
}
