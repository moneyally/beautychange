import 'dart:async';
import 'dart:io';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/l10n/ai_labels.g.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/widgets/bc_sheet.dart';
import 'package:beautychange/core/widgets/bc_top_bar.dart';
import 'package:beautychange/core/widgets/keep_words.dart';
import 'package:beautychange/core/widgets/photo_pick.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_copy.dart';
import 'package:beautychange/features/ai/ai_options.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:beautychange/features/ai/ai_thread.dart';
import 'package:beautychange/features/ai/credit_shop.dart';
import 'package:beautychange/features/ai/prompt_paste.dart';
import 'package:beautychange/features/templates/templates_page.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// AI 사진 전송 동의를 처음 한 번 묻는다 (AI 기능 이용 정책 제1조). 동의했으면 바로 true.
/// 만 18세 미만일 수 있으면 단추 자체가 '보호자 동의 받았어요' 다 (ADR 0044, OpenAI 약관 3.3(c)).
///
/// [words] = 사진 없이 적은 말만 보내는 기능.
Future<bool> ensureAiConsent(
  BuildContext context,
  WidgetRef ref,
  String templateId, {
  bool words = false,
}) async {
  if (ref.read(aiConsentProvider) || (words && ref.read(aiWordsConsentProvider))) return true;
  final l = AppLocalizations.of(context);
  ref.read(analyticsProvider).aiConsentView(tool: templateId);
  final teen = ref.read(appSettingsProvider).ageBand(DateTime.now()) == AgeBand.age14to17;
  final ok = await showBcSheet(
    context,
    title: words ? l.aiWordsConsentTitle : l.aiConsentTitle,
    body: [
      if (words) l.aiWordsConsentBody else l.aiConsentBody,
      l.aiConsentProcessor('OpenAI'),
      if (teen) l.aiConsentGuardian,
    ].join('\n'),
    primary: teen ? l.aiConsentGuardianAccept : l.aiConsentAccept,
    secondary: l.commonLater,
  );
  if (ok != true) return false;
  ref.read(analyticsProvider).aiConsentAccept(tool: templateId);
  await ref.read((words ? aiWordsConsentProvider : aiConsentProvider).notifier).set(on: true);
  return true;
}

/// 소담에게 사진을 두 장 넘게 보낼 때: 함께 나오는 사람에게 동의를 받았는지 (AI 기능 이용 정책 제4조).
/// 매번 묻는다 — 사진마다 사람이 다르다.
Future<bool> confirmOthersConsent(BuildContext context) async {
  final l = AppLocalizations.of(context);
  final ok = await showBcSheet(
    context,
    title: l.aiOthersConsentTitle,
    body: l.aiConsentOther,
    primary: l.aiOthersConsentButton,
    secondary: l.commonCancel,
  );
  return ok == true;
}

/// 결과 장 수 선택지 (aiMaxVariants 까지).
const aiVariantChoices = [1, 2, 4];

/// AI 템플릿 하나: 사진 칸 채우기 → (더 적기) → 장 수 → 만들기. 클링처럼 한 번에.
class AiTemplatePage extends ConsumerStatefulWidget {
  const new({super.key, required this.templateId, this.photo, this.idSpec});

  final String templateId;

  /// 첫 칸에 미리 넣을 사진 (증명사진 화면에서 이어질 때).
  final String? photo;

  /// 결과를 맞출 증명사진 규격.
  final String? idSpec;

  @override
  ConsumerState<AiTemplatePage> createState() => _AiTemplatePageState();
}

class _AiTemplatePageState extends ConsumerState<AiTemplatePage> {
  late final AiTemplateDef? _t = builtInAiTemplates
      .where((t) => t.id == widget.templateId)
      .firstOrNull;
  late final List<String?> _photos = [
    for (var i = 0; i < (_t?.inputs.length ?? 0); i++)
      if (i == 0) widget.photo else null,
  ];
  final _prompt = TextEditingController();
  int _variants = 1;
  bool _consentOther = false;
  bool _busy = false;

  /// 같은 내용으로 다시 보내면(네트워크 끊김 뒤 재시도) 서버가 한 번만 만들고 한 번만 결제한다.
  /// 내용을 바꾸거나 작업이 만들어지면 새 열쇠.
  String _clientKey = newClientKey();

  /// 고르기 단추가 있으면 우리가 고른 말을 미리 적어 둔다. 한 번만 — 지우거나 고쳐 쓴 말을 되돌리지 않는다.
  bool _filled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final options = _t?.options ?? const [];
    if (_filled || options.isEmpty) return;
    _filled = true;
    _prompt.text = AiOptionText.initial(AppLocalizations.of(context), options);
  }

  void _changed() => _clientKey = newClientKey();

  @override
  void dispose() {
    _prompt.dispose();
    super.dispose();
  }

  bool get _ready =>
      _photos.every((p) => p != null) &&
      (!(_t?.needsOtherConsent ?? false) || _consentOther) &&
      (!(_t?.promptRequired ?? false) || _prompt.text.trim().isNotEmpty);

  Future<void> _pick({int? slot}) async {
    final empty = [
      for (var i = 0; i < _photos.length; i++)
        if (_photos[i] == null) i,
    ];
    final targets = slot != null ? [slot] : empty;
    if (targets.isEmpty) return;
    final paths = await pickPhotos(context, ref, max: targets.length);
    if (!mounted || paths.isEmpty) return;
    setState(() {
      for (var i = 0; i < paths.length && i < targets.length; i++) {
        _photos[targets[i]] = paths[i];
      }
      _changed();
    });
  }

  Future<void> _generate() async {
    final t = _t!;
    if (_busy || !_ready) return;
    if (!await ensureAiConsent(context, ref, t.id) || !mounted) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final l = AppLocalizations.of(context);
    ref.read(analyticsProvider).aiJobStart(typeValue: t.id);
    final sentAt = DateTime.now();
    try {
      final job = await startAiJob(
        ref,
        template: t,
        photoPaths: [for (final p in _photos) p!],
        variants: _variants,
        prompt: _prompt.text,
        consentOther: _consentOther,
        clientKey: _clientKey,
      );
      if (!mounted) return;
      _changed();
      // 대화창 안에서 바로 만들고 그 자리에서 저장·공유한다 (오너 2026-12-27). (작업을 보냈다 = AI 서버가 있다 = AI 탭도 있다.)
      // 증명사진에서 왔으면 다 된 칸에 '증명사진으로 맞추기'가 붙는다.
      final typed = _prompt.text.trim();
      ref
          .read(aiThreadProvider.notifier)
          .adopt(
            jobId: job.id,
            template: t.id,
            photos: [for (final p in _photos) ?p],
            prompt: typed.isEmpty
                ? aiTemplateLabel(l, t.id)
                : '${aiTemplateLabel(l, t.id)} · $typed',
            sentAt: sentAt,
            idSpec: widget.idSpec,
          );
      context.go(Routes.ai);
    } on Object catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(aiProblemText(l, aiProblemOf(e)))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _typed(AiTemplateDef t) => t.promptRequired ? setState(_changed) : _changed();

  Widget _promptField(AppLocalizations l, AiTemplateDef t) {
    final options = t.options.isNotEmpty;
    return TextField(
      key: const ValueKey('ai.prompt'),
      controller: _prompt,
      maxLength: aiPromptMaxChars,
      maxLengthEnforcement: MaxLengthEnforcement.enforced,
      minLines: options ? 4 : 1,
      // 길게 적으면 칸이 늘어나고, 그보다 길면 안에서 넘긴다.
      maxLines: options ? 8 : 6,
      keyboardType: TextInputType.multiline,
      textInputAction: TextInputAction.done,
      // 말이 꼭 있어야 하는 템플릿은 적을 때마다 만들기 단추를 다시 판단한다.
      onChanged: (_) => _typed(t),
      decoration: InputDecoration(
        labelText: options
            ? l.aiOptionsPromptLabel
            : t.promptRequired
            ? l.aiFreeEditPromptLabel
            : l.aiPromptLabel,
        hintText: options ? l.aiOptionsPromptHint : l.aiPromptHint,
        hintMaxLines: 3,
        alignLabelWithHint: options,
        suffixIcon: PromptPasteButton(controller: _prompt, onPasted: () => _typed(t)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final theme = Theme.of(context);
    final t = _t;
    if (t == null) {
      return Scaffold(
        appBar: const BcTopBar(),
        body: Center(child: Text(l.aiErrorUnavailable)),
      );
    }
    final credits = ref.watch(aiCreditsProvider);
    final cost = t.costFor(_variants);
    final variants = [
      for (final v in aiVariantChoices)
        if (v <= aiMaxVariants) v,
    ];
    final emptyCount = _photos.where((x) => x == null).length;

    return Scaffold(
      appBar: BcTopBar(title: aiTemplateLabel(l, t.id)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(BcSpace.lg, BcSpace.sm, BcSpace.lg, BcSpace.xxl),
        children: [
          if (t.cover != null) ...[
            _Sample(template: t),
            const SizedBox(height: BcSpace.sm),
            KeepWordsText(
              l.aiTplSampleNote,
              style: theme.textTheme.bodySmall?.copyWith(color: p.textSecondary),
            ),
            const SizedBox(height: BcSpace.md),
          ],
          Text(
            aiTemplateDesc(l, t.id),
            style: theme.textTheme.bodyMedium?.copyWith(color: p.textSecondary),
          ),
          const SizedBox(height: BcSpace.lg),
          Row(
            // 고르기 단추가 있으면 사진은 작게, 글 칸을 바로 옆에 (사진이 화면을 다 차지하면 글 칸이 안 보인다).
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < t.inputs.length; i++) ...[
                if (i > 0) const SizedBox(width: BcSpace.md),
                Expanded(
                  flex: 2,
                  child: _Slot(
                    label: aiSlotLabel(l, t.inputs[i].label),
                    wide: t.inputs.length == 1 && t.options.isEmpty,
                    path: _photos[i],
                    onTap: () => unawaited(_pick(slot: i)),
                    onRemove: () => setState(() {
                      _photos[i] = null;
                      _changed();
                    }),
                  ),
                ),
              ],
              if (t.options.isNotEmpty) ...[
                const SizedBox(width: BcSpace.md),
                Expanded(flex: 3, child: _promptField(l, t)),
              ],
            ],
          ),
          if (t.options.isNotEmpty)
            AiOptionChips(options: t.options, controller: _prompt, onChanged: _changed),
          if (t.inputs.length > 1 && emptyCount > 1) ...[
            const SizedBox(height: BcSpace.sm),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => unawaited(_pick()),
                icon: const Icon(Icons.collections_outlined),
                label: Text(l.aiPickTogetherButton),
              ),
            ),
          ],
          if (t.needsOtherConsent) ...[
            const SizedBox(height: BcSpace.sm),
            CheckboxListTile(
              value: _consentOther,
              onChanged: (v) => setState(() {
                _consentOther = v ?? false;
                _changed();
              }),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(l.aiConsentOther, style: theme.textTheme.bodyMedium),
            ),
          ],
          if (t.customPrompt && t.options.isEmpty) ...[
            const SizedBox(height: BcSpace.lg),
            _promptField(l, t),
          ],
          const SizedBox(height: BcSpace.lg),
          Text(l.aiVariantsLabel, style: theme.textTheme.titleSmall),
          const SizedBox(height: BcSpace.sm),
          SegmentedButton<int>(
            showSelectedIcon: false,
            segments: [
              for (final v in variants) ButtonSegment(value: v, label: Text(l.aiVariantsValue(v))),
            ],
            selected: {_variants},
            onSelectionChanged: (s) => setState(() {
              _variants = s.single;
              _changed();
            }),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(BcSpace.lg, BcSpace.sm, BcSpace.lg, BcSpace.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                switch (credits) {
                  AsyncData(:final value) when value < cost => l.aiOutOfCredits,
                  AsyncData(:final value) => l.aiCreditCost(cost, value),
                  AsyncError(:final error) => aiProblemText(l, aiProblemOf(error)),
                  _ => l.aiCreditsLoading,
                },
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(color: p.textSecondary),
              ),
              if ((credits.value ?? cost) < cost &&
                  (ref.watch(creditOffersProvider).value?.isNotEmpty ?? false))
                TextButton(
                  key: const ValueKey('ai.template.buyCredits'),
                  onPressed: () => unawaited(showPicturesSheet(context, ref)),
                  child: Text(l.creditBuyButton),
                ),
              const SizedBox(height: BcSpace.sm),
              FilledButton(
                onPressed: _ready && !_busy && (credits.value ?? 0) >= cost
                    ? () => unawaited(_generate())
                    : null,
                child: _busy
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(l.aiGenerateButton),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Slot extends StatelessWidget {
  const new({
    required this.label,
    required this.path,
    required this.onTap,
    required this.onRemove,
    this.wide = false,
  });

  final String label;
  final String? path;

  /// 사진이 한 장뿐이면 낮고 넓은 칸 (세로로 긴 빈칸은 첫 화면 밖으로 밀렸다).
  final bool wide;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final theme = Theme.of(context);
    final photo = path;
    return _frame(
      context,
      Semantics(
        button: true,
        label: photo == null ? '${l.aiSlotAddButton}, $label' : label,
        child: Material(
          color: p.surface,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(BcRadius.xl)),
          child: InkWell(
            onTap: onTap,
            child: photo == null
                ? Padding(
                    padding: const EdgeInsets.all(BcSpace.sm),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.add_a_photo_outlined, color: p.textPrimary, size: 32),
                          const SizedBox(height: BcSpace.sm),
                          Text(label, style: theme.textTheme.labelLarge),
                          const SizedBox(height: BcSpace.xxs),
                          Text(
                            l.aiSlotAddButton,
                            style: theme.textTheme.bodySmall?.copyWith(color: p.textSecondary),
                          ),
                        ],
                      ),
                    ),
                  )
                : Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.file(
                        File(photo),
                        fit: BoxFit.cover,
                        cacheWidth: 600,
                        errorBuilder: (_, _, _) => const SizedBox.expand(),
                      ),
                      Positioned(
                        top: BcSpace.xs,
                        right: BcSpace.xs,
                        child: IconButton.filledTonal(
                          tooltip: l.aiSlotRemove,
                          onPressed: onRemove,
                          icon: const Icon(Icons.close),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  Widget _frame(BuildContext context, Widget child) => wide
      ? SizedBox(
          height: MediaQuery.textScalerOf(context).scale(path == null ? 132 : 260),
          child: child,
        )
      : AspectRatio(aspectRatio: 3 / 4, child: child);
}

/// 템플릿 화면 맨 위 예시(표지) 사진 + '예시' 표시. 화면 높이의 40% 를 넘지 않는다 (아래 사진 칸이 첫 화면에 보이게).
class _Sample extends StatelessWidget {
  const new({required this.template});

  final AiTemplateDef template;

  /// 화면 높이 중 예시 사진이 차지할 수 있는 몫.
  static const maxShare = 0.4;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final theme = Theme.of(context);
    final maxH = MediaQuery.sizeOf(context).height * maxShare;
    return LayoutBuilder(
      builder: (_, box) {
        final h = (box.maxWidth / AiCoverCard.aspect).clamp(0.0, maxH);
        return ClipRRect(
          borderRadius: BorderRadius.circular(BcRadius.lg),
          child: SizedBox(
            height: h,
            child: Stack(
              fit: StackFit.expand,
              children: [
                AiCoverImage(template: template),
                Positioned(
                  left: BcSpace.sm,
                  top: BcSpace.sm,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: p.scrim,
                      borderRadius: BorderRadius.circular(BcRadius.sm),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: BcSpace.sm,
                        vertical: BcSpace.xxs,
                      ),
                      child: Text(
                        l.aiTplSampleBadge,
                        style: theme.textTheme.labelSmall?.copyWith(color: p.onCamera),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
