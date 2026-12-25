import 'dart:async';
import 'dart:io';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/l10n/ai_labels.g.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/widgets/keep_words.dart';
import 'package:beautychange/core/widgets/photo_pick.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_copy.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:beautychange/features/ai/ai_template_page.dart';
import 'package:beautychange/features/ai/credit_shop.dart';
import 'package:beautychange/features/ai/prompt_paste.dart';
import 'package:beautychange/features/templates/templates_page.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// AI 탭 (설계서 SCREENS_SPEC 3장, docs/design/TABS_SPEC.html): 말 한마디로 사진 고치기.
///
/// 위: 크레딧 · 보관함 단추, 큰 제목, 예시 말(누르면 입력줄에 들어감), 템플릿 카드 줄.
/// 아래 고정 입력줄: [사진] 칸 + 말 + [보내기]. 보내기 = 말로 고치기 템플릿(free_edit, 사진 비율 그대로) 한 장.
/// 만 14세 미만이면 말로 고치기가 없어(옷도 바꿀 수 있어서) 입력줄·예시를 숨기고 템플릿만 보인다.
class AiTabPage extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<AiTabPage> createState() => _AiTabPageState();
}

class _AiTabPageState extends ConsumerState<AiTabPage> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  String? _photo;
  bool _busy = false;

  /// 같은 사진·같은 말로 다시 보내면(끊김 뒤 재시도) 서버가 한 번만 만들고 한 번만 결제한다.
  String _clientKey = newClientKey();

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _changed() => setState(() => _clientKey = newClientKey());

  Future<void> _pickPhoto() async {
    final paths = await pickPhotos(context, ref);
    if (!mounted || paths.isEmpty) return;
    setState(() {
      _photo = paths.first;
      _clientKey = newClientKey();
    });
  }

  /// 지우기: 사진 하나 고르고 붓 화면으로.
  Future<void> _erase() async {
    final paths = await pickPhotos(context, ref);
    if (!mounted || paths.isEmpty) return;
    unawaited(context.push(Routes.aiEraseWith(paths.first)));
  }

  void _useExample(String text) {
    _text
      ..text = text
      ..selection = TextSelection.collapsed(offset: text.length);
    _changed();
    _focus.requestFocus();
  }

  Future<void> _send(AiTemplateDef t) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final prompt = _text.text.trim();
    if (_busy || prompt.isEmpty) return;
    final photo = _photo;
    if (photo == null) {
      messenger.showSnackBar(SnackBar(content: Text(l.aiTabNeedPhotoToast)));
      await _pickPhoto();
      return;
    }
    if (!await ensureAiConsent(context, ref, t.id) || !mounted) return;
    setState(() => _busy = true);
    ref.read(analyticsProvider).aiJobStart(typeValue: t.id);
    try {
      final job = await startAiJob(
        ref,
        template: t,
        photoPaths: [photo],
        variants: 1,
        prompt: prompt,
        consentOther: false,
        clientKey: _clientKey,
      );
      if (!mounted) return;
      // 보낸 뒤에는 비운다 (같은 것을 실수로 또 보내지 않게).
      _text.clear();
      setState(() {
        _photo = null;
        _clientKey = newClientKey();
      });
      _focus.unfocus();
      unawaited(context.push(Routes.aiJobWith(job.id)));
    } on Object catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(aiProblemText(l, aiProblemOf(e)))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final theme = Theme.of(context);
    final freeEdit = ref.watch(aiFreeEditProvider);
    final templates = ref.watch(aiTemplatesProvider);
    final erase = ref.watch(aiEraseProvider);
    final examples = [
      l.aiTabExampleSky,
      l.aiTabExampleBackground,
      l.aiTabExampleLight,
      l.aiTabExampleErase,
    ];
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _TopBar(onHistory: () => context.push(Routes.aiHistory)),
            Expanded(
              child: ListView(
                key: const ValueKey('ai.tab.list'),
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(BcSpace.lg, BcSpace.sm, BcSpace.lg, BcSpace.xl),
                children: [
                  Text(
                    freeEdit == null ? l.aiTabTitleTemplates : l.aiTabTitle,
                    style: theme.textTheme.headlineSmall,
                  ),
                  const SizedBox(height: BcSpace.xs),
                  KeepWordsText(
                    freeEdit == null ? l.aiTabSubtitleTemplates : l.aiTabSubtitle,
                    style: theme.textTheme.bodyMedium?.copyWith(color: p.textSecondary),
                  ),
                  if (freeEdit != null) ...[
                    const SizedBox(height: BcSpace.xl),
                    Text(l.aiTabTryTitle, style: theme.textTheme.titleSmall),
                    const SizedBox(height: BcSpace.sm),
                    Wrap(
                      spacing: BcSpace.sm,
                      runSpacing: BcSpace.sm,
                      children: [
                        for (final (i, e) in examples.indexed)
                          ActionChip(
                            key: ValueKey('ai.tab.example.$i'),
                            label: Text(e, maxLines: 2, overflow: TextOverflow.ellipsis),
                            onPressed: () => _useExample(e),
                          ),
                      ],
                    ),
                  ],
                  if (erase != null) ...[
                    const SizedBox(height: BcSpace.lg),
                    Material(
                      color: p.surface,
                      borderRadius: BorderRadius.circular(BcRadius.md),
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        key: const ValueKey('ai.tab.erase'),
                        leading: Icon(Icons.brush_outlined, color: p.accent),
                        title: Text(aiTemplateLabel(l, erase.id)),
                        subtitle: Text(aiTemplateDesc(l, erase.id)),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => unawaited(_erase()),
                      ),
                    ),
                  ],
                  if (templates.isNotEmpty) ...[
                    const SizedBox(height: BcSpace.xl),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            l.aiTabTemplatesTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall,
                          ),
                        ),
                        TextButton(
                          onPressed: () => context.go(Routes.templates),
                          child: Text(l.aiTplSeeAllButton),
                        ),
                      ],
                    ),
                    const SizedBox(height: BcSpace.sm),
                    _TemplateRow(templates: templates.take(8).toList()),
                  ],
                ],
              ),
            ),
            if (freeEdit != null)
              _PromptBar(
                controller: _text,
                focus: _focus,
                photo: _photo,
                busy: _busy,
                onPhoto: () => unawaited(_pickPhoto()),
                onChanged: _changed,
                onSend: () => unawaited(_send(freeEdit)),
              ),
          ],
        ),
      ),
    );
  }
}

class _TopBar extends ConsumerWidget {
  const new({required this.onHistory});

  final VoidCallback onHistory;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final theme = Theme.of(context);
    final credits = ref.watch(aiCreditsProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(BcSpace.lg, BcSpace.xs, BcSpace.xs, 0),
      child: Row(
        children: [
          Expanded(
            child: Text(
              l.tabAi,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleLarge,
            ),
          ),
          if (credits case AsyncData(:final value))
            Flexible(
              child: _CreditChip(
                value: value,
                child: Container(
                  key: const ValueKey('ai.tab.credits'),
                  padding: const EdgeInsets.symmetric(horizontal: BcSpace.md, vertical: BcSpace.xs),
                  decoration: BoxDecoration(
                    color: p.accentSoft,
                    borderRadius: BorderRadius.circular(BcRadius.pill),
                  ),
                  child: Text(
                    l.aiCreditBadge(value),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelLarge?.copyWith(color: p.onAccentSoft),
                  ),
                ),
              ),
            ),
          IconButton(
            key: const ValueKey('ai.tab.history'),
            tooltip: l.aiHistoryTitle,
            onPressed: onHistory,
            icon: const Icon(Icons.history),
          ),
        ],
      ),
    );
  }
}

/// 템플릿 표지 카드 가로 줄. 카드 높이는 고정 비율이라 글자가 커져도 줄 높이는 그대로(글자는 카드 안에서 줄임표).
class _TemplateRow extends StatelessWidget {
  const new({required this.templates});

  final List<AiTemplateDef> templates;

  static const double cardWidth = 128;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: cardWidth / AiCoverCard.aspect,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      itemCount: templates.length,
      separatorBuilder: (_, _) => const SizedBox(width: BcSpace.md),
      itemBuilder: (_, i) => SizedBox(
        width: cardWidth,
        child: AiCoverCard(key: ValueKey('ai.tab.tpl.${templates[i].id}'), template: templates[i]),
      ),
    ),
  );
}

/// 아래 고정 입력줄: 사진 칸 · 말 · 보내기.
class _PromptBar extends StatelessWidget {
  const new({
    required this.controller,
    required this.focus,
    required this.photo,
    required this.busy,
    required this.onPhoto,
    required this.onChanged,
    required this.onSend,
  });

  final TextEditingController controller;
  final FocusNode focus;
  final String? photo;
  final bool busy;
  final VoidCallback onPhoto;
  final VoidCallback onChanged;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final shot = photo;
    final canSend = !busy && controller.text.trim().isNotEmpty;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.surfaceRaised,
        border: Border(top: BorderSide(color: p.border)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(BcSpace.md, BcSpace.sm, BcSpace.xs, BcSpace.sm),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Tooltip(
              message: shot == null ? l.aiTabPhotoButton : l.aiTabPhotoChange,
              child: Semantics(
                button: true,
                label: shot == null ? l.aiTabPhotoButton : l.aiTabPhotoChange,
                excludeSemantics: true,
                child: InkWell(
                  key: const ValueKey('ai.tab.photo'),
                  borderRadius: BorderRadius.circular(BcRadius.md),
                  onTap: busy ? null : onPhoto,
                  child: Container(
                    width: BcSize.touchTarget,
                    height: BcSize.touchTarget,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: p.surface,
                      borderRadius: BorderRadius.circular(BcRadius.md),
                      border: Border.all(
                        color: shot == null ? p.border : p.accent,
                        width: shot == null ? 1 : 2,
                      ),
                    ),
                    child: shot == null
                        ? Icon(Icons.add_photo_alternate_outlined, color: p.accentText)
                        : Image.file(
                            File(shot),
                            fit: BoxFit.cover,
                            cacheWidth: 144,
                            errorBuilder: (_, _, _) =>
                                Icon(Icons.image_outlined, color: p.textTertiary),
                          ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: BcSpace.sm),
            Expanded(
              child: TextField(
                key: const ValueKey('ai.tab.input'),
                controller: controller,
                focusNode: focus,
                enabled: !busy,
                maxLength: aiPromptMaxChars,
                maxLengthEnforcement: MaxLengthEnforcement.enforced,
                minLines: 1,
                maxLines: 4,
                keyboardType: TextInputType.multiline,
                onChanged: (_) => onChanged(),
                decoration: InputDecoration(
                  hintText: l.aiTabInputHint,
                  suffixIcon: busy
                      ? null
                      : PromptPasteButton(controller: controller, onPasted: onChanged),
                  counterText: '',
                  isDense: true,
                  filled: true,
                  fillColor: p.surface,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: BcSpace.md,
                    vertical: BcSpace.md,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(BcRadius.lg),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            IconButton(
              key: const ValueKey('ai.tab.send'),
              tooltip: l.aiTabSendButton,
              onPressed: canSend ? onSend : null,
              icon: busy
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(Icons.arrow_upward, color: canSend ? p.accentText : null),
            ),
          ],
        ),
      ),
    );
  }
}

/// 크레딧 알약. 살 수 있는 크레딧이 있으면 누르면 크레딧 사는 시트 (없으면 보여 주기만 — 빈 버튼 금지).
class _CreditChip extends ConsumerWidget {
  const new({required this.value, required this.child});

  final int value;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canBuy = ref.watch(creditOffersProvider).value?.isNotEmpty ?? false;
    if (!canBuy) return child;
    return Semantics(
      button: true,
      label: AppLocalizations.of(context).creditBuyButton,
      child: InkWell(
        key: const ValueKey('ai.tab.buyCredits'),
        borderRadius: BorderRadius.circular(BcRadius.pill),
        onTap: () => unawaited(showCreditShop(context, ref)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: BcSize.touchTarget),
          child: Center(widthFactor: 1, child: child),
        ),
      ),
    );
  }
}
