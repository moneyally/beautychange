import 'dart:async';

import 'package:beautychange/app/push_drawer.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/l10n/ai_labels.g.dart';
import 'package:beautychange/core/widgets/bc_app_mark.dart';
import 'package:beautychange/core/widgets/bc_top_bar.dart';
import 'package:beautychange/core/widgets/keep_words.dart';
import 'package:beautychange/core/widgets/photo_pick.dart';
import 'package:beautychange/features/ai/ai_ask_card.dart';
import 'package:beautychange/features/ai/ai_composer.dart';
import 'package:beautychange/features/ai/ai_history.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:beautychange/features/ai/ai_template_page.dart';
import 'package:beautychange/features/ai/ai_thread.dart';
import 'package:beautychange/features/ai/ai_thread_view.dart';
import 'package:beautychange/features/ai/credit_shop.dart';
import 'package:beautychange/features/ai/prompt_paste.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// AI 탭 (설계서 SCREENS_SPEC 3장, docs/design/TABS_SPEC.html): 소담(AI)에게 말하기 (ADR 0075).
///
/// 빈 화면은 소담 마크와 인사 한 줄뿐 (클로드 앱처럼). 템플릿은 템플릿 탭에 있다.
/// 아래 입력창([AiComposer])에서 보내면 이 자리가 대화([AiThreadView])로 바뀐다: 사진 0~4장 + 말 → 소담이 그리거나 답한다.
/// ＋ 는 [사진 넣기]·[칠해서 지우기] 메뉴. 결과가 나오면 그 사진이 입력창에 붙어서 이어서 고친다.
class AiTabPage extends StatelessWidget {
  const new({super.key});

  // 알림을 이 화면 안에서 띄운다 → 입력창을 덮지 않고 그 위에 뜬다.
  @override
  Widget build(BuildContext context) => const ScaffoldMessenger(child: _AiTab());
}

class _AiTab extends ConsumerStatefulWidget {
  const new();

  @override
  ConsumerState<_AiTab> createState() => _AiTabState();
}

class _AiTabState extends ConsumerState<_AiTab> {
  final _text = TextEditingController();
  final _focus = FocusNode();

  /// 직접 넣은 사진 (고른 것·붙여넣은 것, 보낼 순서).
  final _photos = <String>[];

  /// 이어서 고칠 사진(마지막 결과)을 뺐는지. 새 결과가 나오면 다시 붙는다.
  int? _detached;

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// 입력창에 붙는 사진: 직접 넣은 것 → 없으면 마지막 결과 첫 장 (그 사진에 이어서 고친다).
  List<String> _attached(List<AiTurn> turns, List<AiHistoryEntry> history) {
    if (_photos.isNotEmpty) return List.unmodifiable(_photos);
    final last = turns.lastOrNull;
    if (last == null || last.id == _detached) return const [];
    final shot = aiTurnResults(last, history).firstOrNull;
    return shot == null ? const [] : [shot];
  }

  /// 더 넣을 수 있는 장 수. 꽉 찼으면 알리고 0.
  int _room() {
    final left = aiAgentMaxPhotos - _photos.length;
    if (left <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context).aiPhotosMaxToast(aiAgentMaxPhotos))),
      );
    }
    return left;
  }

  Future<void> _pickPhoto() async {
    final left = _room();
    if (left <= 0) return;
    final paths = await pickPhotos(context, ref, max: left);
    if (!mounted || paths.isEmpty) return;
    setState(() => _photos.addAll(paths.take(left)));
  }

  /// 붙여넣기·키보드로 넣은 사진: 앱 폴더에 파일로 두고 고른 사진처럼 붙인다.
  Future<void> _pastePhoto(Uint8List bytes) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    if (_room() <= 0) return;
    final path = await ref.read(pastedPhotoStoreProvider)(bytes);
    if (!mounted) return;
    if (path == null) {
      messenger.showSnackBar(SnackBar(content: Text(l.aiPasteImageFailedToast)));
      return;
    }
    setState(() => _photos.add(path));
  }

  void _removePhoto(int i) => setState(() {
    if (_photos.isNotEmpty) {
      if (i < _photos.length) _photos.removeAt(i);
      return;
    }
    _detached = ref.read(aiThreadProvider).lastOrNull?.id;
  });

  /// ＋: 아래에서 올라오는 작은 메뉴 (클로드 앱처럼) — 사진 넣기 · 칠해서 지우기. 지우기가 없으면 바로 고른다.
  Future<void> _plus() async {
    final erase = ref.read(aiEraseProvider);
    if (erase == null) {
      await _pickPhoto();
      return;
    }
    final l = AppLocalizations.of(context);
    Widget item(
      BuildContext sheet,
      String key,
      IconData icon,
      String title,
      String? sub,
      _Plus v,
    ) => ListTile(
      key: ValueKey(key),
      leading: Icon(icon),
      title: Text(title),
      subtitle: sub == null ? null : Text(sub),
      // 시트 자기 자리에서 닫는다 (탭 화면 쪽을 닫으면 다른 화면이 빠진다).
      onTap: () => Navigator.pop(sheet, v),
    );
    final pick = await showModalBottomSheet<_Plus>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        top: false,
        // 작은 폰·큰 글씨에서 시트 높이를 넘으면 밀어서 본다.
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: BcSpace.md),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              item(
                sheet,
                'ai.plus.photo',
                Icons.photo_library_outlined,
                l.aiTabPhotoButton,
                null,
                .photo,
              ),
              item(
                sheet,
                'ai.plus.erase',
                Icons.brush_outlined,
                aiTemplateLabel(l, erase.id),
                aiTemplateDesc(l, erase.id),
                .erase,
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    switch (pick) {
      case _Plus.photo:
        await _pickPhoto();
      case _Plus.erase:
        await _erase();
      case null:
    }
  }

  /// 지우기: 사진 하나 고르고 붓 화면으로.
  Future<void> _erase() async {
    final paths = await pickPhotos(context, ref);
    if (!mounted || paths.isEmpty) return;
    unawaited(context.push(Routes.aiEraseWith(paths.first)));
  }

  void _fill(String text) => _text
    ..text = text
    ..selection = TextSelection.collapsed(offset: text.length);

  void _useExample(String text) {
    _fill(text);
    _focus.requestFocus();
  }

  Future<void> _send(AiTemplateDef t) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final prompt = _text.text.trim();
    if (prompt.isEmpty) return;
    final photos = _attached(ref.read(aiThreadProvider), ref.read(aiHistoryProvider));
    // 소담은 사진 없이도 받는다 (물어보기·새로 그리기). 사진 칸이 꼭 있는 템플릿만 먼저 고르게.
    if (photos.isEmpty && !t.agent) {
      messenger.showSnackBar(SnackBar(content: Text(l.aiTabNeedPhotoToast)));
      await _pickPhoto();
      return;
    }
    if (!await ensureAiConsent(context, ref, t.id) || !mounted) return;
    // 두 장부터는 다른 사람이 나올 수 있다 → 그 사람 동의를 받았는지 (AI 기능 이용 정책 제4조).
    if (photos.length > 1 && !await confirmOthersConsent(context) || !mounted) return;
    _start(t, photos, prompt);
    // 보낸 뒤에는 비운다 (같은 것을 실수로 또 보내지 않게).
    _text.clear();
    setState(_photos.clear);
    _focus.unfocus();
  }

  void _start(
    AiTemplateDef t,
    List<String> photos,
    String prompt, {
    String? shown,
    bool answer = false,
  }) => unawaited(
    ref
        .read(aiThreadProvider.notifier)
        .send(
          template: t,
          photos: photos,
          prompt: prompt,
          consentOther: photos.length > 1,
          shown: shown,
          answer: answer,
        ),
  );

  /// 소담 카드에 답함: 말풍선엔 고른 것만, 소담에겐 앞 말 + 질문마다 고른 것 (같은 사진으로).
  void _answer(AiTemplateDef freeEdit, AiTurn t, List<(String, String)> answers) {
    ref.read(aiThreadProvider.notifier).closeAsk(t.id);
    _start(
      freeEdit,
      t.photos,
      aiAnswerPrompt(t.words, answers),
      shown: answers.map((a) => a.$2).join(' · '),
      answer: true,
    );
  }

  /// 다시 만들기: 소담에게 보낸 말은 같은 사진·말로 소담에게, 템플릿·지우기에서 온 것은 그 화면으로
  /// (지우기는 칠한 곳, 템플릿은 고른 값이 있어야 해서 대화에서 바로 다시 보내지 않는다).
  void _again(AiTemplateDef freeEdit, AiTurn t) {
    if (t.agent || t.template == freeEdit.id) {
      _start(
        freeEdit,
        t.photos,
        t.words,
        shown: t.sent == null ? null : t.prompt,
        answer: t.answer,
      );
      return;
    }
    final photo = t.photos.firstOrNull;
    if (t.template == ref.read(aiEraseProvider)?.id && photo != null) {
      unawaited(context.push(Routes.aiEraseWith(photo)));
      return;
    }
    final to = aiRetryLocation(t.template);
    if (to != null && to != Routes.ai) unawaited(context.push(to));
  }

  Future<void> _stop() async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    if (await ref.read(aiThreadProvider.notifier).stop()) return;
    messenger.showSnackBar(SnackBar(content: Text(l.aiStopFailedToast)));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final theme = Theme.of(context);
    final freeEdit = ref.watch(aiFreeEditProvider);
    final turns = ref.watch(aiThreadProvider);
    final photos = _attached(turns, ref.watch(aiHistoryProvider));
    final asking = switch (turns.lastOrNull) {
      final t? when t.status == AiTurnStatus.done && t.ask.isNotEmpty && !t.askClosed => t,
      _ => null,
    };
    return Scaffold(
      // 서랍: 고정됨·최근 항목 (ADR 0074). 왼쪽 끝에서 밀어도 열린다 (탭 첫 화면이라 뒤로 가기와 겹치지 않는다).
      appBar: BcTopBar(
        leading: IconButton(
          key: const ValueKey('ai.tab.drawer'),
          tooltip: l.aiDrawerOpenTooltip,
          onPressed: () => ref.read(sidebarOpenProvider.notifier).set(on: true),
          icon: const Icon(Icons.short_text_rounded),
        ),
        actions: [
          if (turns.isNotEmpty)
            IconButton(
              key: const ValueKey('ai.tab.new'),
              tooltip: l.aiThreadNew,
              onPressed: () => ref.read(aiThreadProvider.notifier).clear(),
              icon: const Icon(Icons.restart_alt_rounded),
            ),
          const _Credits(),
        ],
      ),
      // 떠 있는 탭 알약 위에 (탭 셸이 아래 여백에 알약 높이를 넣어 준다).
      bottomNavigationBar: freeEdit == null
          ? null
          : Padding(
              padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
              // 소담이 되물었으면 입력창 자리에 카드 (클로드처럼). 닫으면 입력창이 돌아온다.
              child: asking != null
                  ? AiAskCard(
                      key: ValueKey('ai.ask.${asking.id}'),
                      asks: asking.ask,
                      onSend: (a) => _answer(freeEdit, asking, a),
                      onClose: () => ref.read(aiThreadProvider.notifier).closeAsk(asking.id),
                    )
                  : AiComposer(
                      controller: _text,
                      focus: _focus,
                      photos: photos,
                      hint: turns.isEmpty ? l.aiTabInputHint : l.aiThreadMore,
                      making: turns.any((t) => t.active),
                      onPhoto: () => unawaited(_plus()),
                      onRemovePhoto: _removePhoto,
                      onPasteImage: _pastePhoto,
                      onSend: () => unawaited(_send(freeEdit)),
                      onStop: () => unawaited(_stop()),
                    ),
            ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: Column(
          children: [
            if (turns.isNotEmpty && freeEdit != null)
              Expanded(
                child: AiThreadView(
                  turns: turns,
                  onEdit: (t) {
                    setState(() {
                      _photos
                        ..clear()
                        ..addAll(t.photos.take(aiAgentMaxPhotos));
                    });
                    _useExample(t.prompt);
                  },
                  onAgain: (t) => _again(freeEdit, t),
                ),
              )
            else
              // 빈 화면: 소담 마크와 인사 한 줄뿐 (클로드 앱처럼, 오너 2026-12-27). 템플릿은 템플릿 탭에.
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) => SingleChildScrollView(
                    key: const ValueKey('ai.tab.list'),
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.symmetric(horizontal: BcSpace.xl),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: box.maxHeight),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            BcAppMark(size: BcSize.touchTarget, color: p.accent),
                            const SizedBox(height: BcSpace.lg),
                            Text(
                              freeEdit == null ? l.aiTabTitleTemplates : l.aiTabTitle,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.headlineSmall,
                            ),
                            const SizedBox(height: BcSpace.xs),
                            KeepWordsText(
                              freeEdit == null ? l.aiTabSubtitleTemplates : l.aiTabSubtitle,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodyMedium?.copyWith(color: p.textSecondary),
                            ),
                            if (freeEdit == null) ...[
                              const SizedBox(height: BcSpace.lg),
                              FilledButton(
                                key: const ValueKey('ai.tab.toTemplates'),
                                onPressed: () => context.go(Routes.templates),
                                child: Text(l.aiTplSeeAllButton),
                              ),
                            ],
                            const SizedBox(height: BcSpace.xxl),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 위쪽 줄의 크레딧 알약 (남은 수를 알 때만).
class _Credits extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = BcTheme.of(context);
    final credits = ref.watch(aiCreditsProvider);
    if (credits case AsyncData(:final value)) {
      return Flexible(
        child: Padding(
          padding: const EdgeInsets.only(right: BcSpace.xs),
          child: _CreditChip(
            value: value,
            child: Container(
              key: const ValueKey('ai.tab.credits'),
              height: BcSize.roundButton,
              padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg),
              // 떠 있는 알약 (ADR 0074): 위쪽 둥근 단추와 같은 바탕색 + 얇은 선. 분홍 막대는 없앴다.
              decoration: ShapeDecoration(
                color: p.canvas,
                shape: StadiumBorder(side: BorderSide(color: p.glassEdge)),
                shadows: [
                  BoxShadow(color: p.shadow, blurRadius: BcSpace.sm, offset: const Offset(0, 1)),
                ],
              ),
              // 글자 폭만큼만 (alignment 를 주면 윗줄 전체로 퍼져 왼쪽 서랍 단추를 덮는다).
              child: Center(
                widthFactor: 1,
                child: Text(
                  AppLocalizations.of(context).aiCreditBadge(value),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ),
            ),
          ),
        ),
      );
    }
    return const SizedBox.shrink();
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

/// ＋ 메뉴에서 고른 것.
enum _Plus { photo, erase }
