import 'dart:async';
import 'dart:io';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/widgets/bc_app_mark.dart';
import 'package:beautychange/core/widgets/bc_markdown.dart';
import 'package:beautychange/core/widgets/bc_pressable.dart';
import 'package:beautychange/core/widgets/bc_top_bar.dart';
import 'package:beautychange/core/widgets/keep_words.dart';
import 'package:beautychange/core/widgets/swipe_dismiss.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_copy.dart';
import 'package:beautychange/features/ai/ai_history.dart';
import 'package:beautychange/features/ai/ai_memory_page.dart';
import 'package:beautychange/features/ai/ai_result_page.dart';
import 'package:beautychange/features/ai/ai_run_line.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:beautychange/features/ai/ai_thread.dart';
import 'package:beautychange/features/ai/ai_working_visual.dart';
import 'package:beautychange/features/ai/credit_shop.dart';
import 'package:beautychange/features/ai/prompt_copy.dart';
import 'package:beautychange/features/id_photo/id_photo_page.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// 소담과의 대화 (ADR 0075, 채팅창 모양): 내 말은 오른쪽 말풍선(위에 사진 격자), 소담은 왼쪽에 이름표 ·
/// 진행 줄 · 답(마크다운) · 결과 사진 격자 · 저장·공유. 새 말은 늘 아래에.
class AiThreadView extends ConsumerWidget {
  const new({super.key, required this.turns, required this.onEdit, required this.onAgain});

  final List<AiTurn> turns;

  /// 사진과 말을 입력창에 다시 넣기.
  final ValueChanged<AiTurn> onEdit;

  /// 같은 사진·같은 말로 한 번 더.
  final ValueChanged<AiTurn> onAgain;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(aiHistoryProvider);
    final busy = turns.any((t) => t.active);
    // 짧으면 위에서부터, 길면 맨 아래(새 말)에 붙는다.
    return Align(
      alignment: Alignment.topCenter,
      child: ListView.separated(
        key: const ValueKey('ai.thread'),
        reverse: true,
        shrinkWrap: true,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(BcSpace.xl, BcSpace.sm, BcSpace.xl, BcSpace.xl),
        itemCount: turns.length,
        separatorBuilder: (_, _) => const SizedBox(height: BcSpace.xxl),
        itemBuilder: (_, i) {
          final turn = turns[turns.length - 1 - i];
          return Column(
            key: ValueKey('ai.turn.${turn.id}'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Mine(turn: turn, onEdit: () => onEdit(turn)),
              const SizedBox(height: BcSpace.lg),
              _Answer(
                turn: turn,
                results: aiTurnResults(turn, history),
                last: i == 0,
                onAgain: busy ? null : () => onAgain(turn),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 사진 격자 (오너 '그리드 방식'): 한 장이면 그 한 장, 두 장이면 나란히, 셋·넷이면 두 줄.
/// [onTap] 은 누른 장 번호.
class AiPhotoGrid extends StatelessWidget {
  const new({
    super.key,
    required this.paths,
    required this.width,
    required this.onTap,
    this.single = 4 / 3,
    this.idPrefix = 'ai.grid',
  });

  final List<String> paths;
  final double width;
  final ValueChanged<int> onTap;

  /// 한 장일 때 세로/가로 비율.
  final double single;
  final String idPrefix;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    const gap = BcSpace.xxs;
    final cols = paths.length == 1 ? 1 : 2;
    final cell = (width - gap * (cols - 1)) / cols;
    Widget tile(int i) => Semantics(
      button: true,
      label: l.aiPhotoOpen(i + 1),
      excludeSemantics: true,
      child: BcPressable(
        child: GestureDetector(
          key: ValueKey('$idPrefix.$i'),
          onTap: () => onTap(i),
          child: SizedBox(
            width: cell,
            height: cols == 1 ? cell * single : cell,
            child: Image.file(
              File(paths[i]),
              fit: BoxFit.cover,
              cacheWidth: cols == 1 ? 1080 : 540,
              gaplessPlayback: true,
              excludeFromSemantics: true,
              errorBuilder: (_, _, _) => ColoredBox(
                color: p.surface,
                child: Icon(Icons.image_outlined, color: p.textTertiary),
              ),
            ),
          ),
        ),
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(BcRadius.xl),
      child: SizedBox(
        width: width,
        child: Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [for (var i = 0; i < paths.length; i++) tile(i)],
        ),
      ),
    );
  }
}

/// 내가 보낸 사진(격자)과 말(말풍선).
class _Mine extends StatelessWidget {
  const new({required this.turn, required this.onEdit});

  final AiTurn turn;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final photos = turn.photos;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (photos.isNotEmpty) ...[
          AiPhotoGrid(
            idPrefix: 'ai.turn.photo.${turn.id}',
            paths: photos,
            width: photos.length == 1 ? BcSize.threadPhotoW : BcSize.threadPhotoW * 1.6,
            onTap: (i) => unawaited(showAiPhotos(context, photos, start: i)),
          ),
          const SizedBox(height: BcSpace.sm),
        ],
        Padding(
          padding: const EdgeInsets.only(left: BcSpace.huge),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: p.surfaceSelected,
              borderRadius: BorderRadius.circular(BcRadius.xl),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg, vertical: BcSpace.md),
              child: KeepWordsText(turn.prompt, style: Theme.of(context).textTheme.bodyLarge),
            ),
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            PromptCopyButton(key: ValueKey('ai.turn.copy.${turn.id}'), text: turn.prompt),
            _Tiny(
              id: 'ai.turn.edit.${turn.id}',
              tip: l.aiThreadEdit,
              icon: Icons.edit_outlined,
              onTap: onEdit,
            ),
          ],
        ),
      ],
    );
  }
}

/// 소담 이름표: 앱 아이콘 손거울 + '소담'.
class _Who extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    final text = Theme.of(context).textTheme;
    return Row(
      children: [
        BcAppMark(size: BcSpace.xl, color: p.accent),
        const SizedBox(width: BcSpace.xs),
        Text(
          AppLocalizations.of(context).aiAssistantName,
          style: text.labelLarge?.copyWith(color: p.textSecondary),
        ),
      ],
    );
  }
}

/// 소담의 답: 진행 줄 · 답 글 · (만드는 중이면 물결 칸) · 결과 격자 · 단추.
class _Answer extends ConsumerWidget {
  const new({required this.turn, required this.results, required this.last, required this.onAgain});

  final AiTurn turn;
  final List<String> results;
  final bool last;
  final VoidCallback? onAgain;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final reply = turn.reply;
    final width = MediaQuery.sizeOf(context).width - BcSpace.xl * 2;
    final answered = turn.status == AiTurnStatus.done && results.isEmpty && reply != null;
    // 소담은 그리기로 정한 뒤에(첫 한 줄이 온 뒤) 물결 칸을 연다. 템플릿·지우기는 처음부터 그린다.
    final drawing = turn.active && (!turn.agent || turn.notes.isNotEmpty);

    final children = <Widget>[
      const _Who(),
      // 오늘 횟수를 다 써서 보내지도 못한 말은 '만들지 못했어요' 줄 없이 카드 하나만 (ADR 0077).
      if (turn.problem != AiProblem.dailyLimit)
        Semantics(
          liveRegion: turn.active,
          child: AiRunLine(turn: turn, answered: answered),
        ),
      if (reply != null) ...[
        SelectionArea(child: BcMarkdown(reply, key: ValueKey('ai.turn.reply.${turn.id}'))),
        const SizedBox(height: BcSpace.md),
      ],
      if (!turn.active && (turn.remember.isNotEmpty || turn.forget.isNotEmpty))
        _MemoryLine(turn: turn),
      if (drawing)
        ClipRRect(
          borderRadius: BorderRadius.circular(BcRadius.xl),
          child: SizedBox(
            width: BcSize.threadMakingW,
            height: BcSize.threadMakingH,
            child: _Changing(photo: turn.photos.firstOrNull),
          ),
        ),
    ];

    if (turn.active) {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: children);
    }
    if (results.isNotEmpty) {
      final one = results.length == 1;
      children.addAll([
        ConstrainedBox(
          // 다음 단추·입력창이 같이 보이게 화면의 절반까지만.
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.5),
          child: one
              ? _OneResult(turn: turn, path: results.first)
              : SingleChildScrollView(
                  child: AiPhotoGrid(
                    idPrefix: 'ai.turn.result.${turn.id}',
                    paths: results,
                    width: width,
                    onTap: (i) => unawaited(
                      context.push(Routes.aiResultWith(turn.jobId!, start: i, idSpec: turn.idSpec)),
                    ),
                  ),
                ),
        ),
        const SizedBox(height: BcSpace.sm),
        if (turn.idSpec != null) ...[
          FilledButton.icon(
            key: ValueKey('ai.turn.idPhoto.${turn.id}'),
            onPressed: () => context.push(
              Routes.idPhotoWith(
                spec: turn.idSpec ?? idPhotoAiSpec,
                source: results.first,
                fromAi: true,
              ),
            ),
            icon: const Icon(Icons.badge_outlined),
            label: Text(l.idPhotoFromAi),
          ),
          const SizedBox(height: BcSpace.xs),
        ],
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FilledButton(
              key: ValueKey('ai.turn.save.${turn.id}'),
              style: FilledButton.styleFrom(
                minimumSize: const Size(BcSize.touchTarget + BcSpace.lg, BcSize.composerButton),
                padding: const EdgeInsets.symmetric(horizontal: BcSpace.xl),
              ),
              onPressed: () => unawaited(saveAiResults(context, ref, results)),
              child: Text(one ? l.commonSave : l.aiSaveAllButton),
            ),
            const SizedBox(width: BcSpace.xs),
            if (one)
              _Tiny(
                id: 'ai.turn.share.${turn.id}',
                tip: l.aiShareButton,
                icon: Icons.ios_share_rounded,
                onTap: () => unawaited(shareAiResult(context, ref, results.first)),
              ),
            _Tiny(
              id: 'ai.turn.again.${turn.id}',
              tip: l.aiRegenerate,
              icon: Icons.refresh_rounded,
              onTap: onAgain,
            ),
          ],
        ),
        if (turn.walletNote case final note?) _WalletNote(id: turn.id, note: note),
        if (last) KeepWordsText(l.aiThreadNext, style: text.bodySmall),
      ]);
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: children);
    }
    if (turn.status == AiTurnStatus.done && turn.ask.isNotEmpty) {
      // 소담이 되물었다: 카드가 떠 있는 동안엔 카드에만 (같은 글 두 번 X). 닫거나 답한 뒤엔 물은 것을 남기고,
      // 닫기만 했으면 다시 열 수 있다 (마지막 마디만).
      final p = BcTheme.of(context);
      children.addAll([
        for (final (i, a) in turn.askClosed ? turn.ask.indexed : const <(int, AiAsk)>[])
          Padding(
            key: ValueKey('ai.turn.asked.${turn.id}.$i'),
            padding: const EdgeInsets.only(bottom: BcSpace.xs),
            child: Text(a.question, style: text.bodyMedium?.copyWith(color: p.textSecondary)),
          ),
        if (last && turn.askClosed)
          TextButton.icon(
            key: ValueKey('ai.turn.askOpen.${turn.id}'),
            onPressed: () => ref.read(aiThreadProvider.notifier).closeAsk(turn.id, closed: false),
            icon: const Icon(Icons.chat_bubble_outline_rounded),
            label: Text(l.aiAskReopenButton),
          ),
        if (last && turn.outOfPictures) _OutOfPictures(turn: turn, onAgain: onAgain),
      ]);
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: children);
    }
    if (answered) {
      // 말로만 답했다: 답을 복사하거나 같은 말로 다시 물을 수 있다.
      children.add(
        Row(
          children: [
            PromptCopyButton(key: ValueKey('ai.turn.replyCopy.${turn.id}'), text: reply),
            _Tiny(
              id: 'ai.turn.again.${turn.id}',
              tip: l.aiRegenerate,
              icon: Icons.refresh_rounded,
              onTap: onAgain,
            ),
          ],
        ),
      );
      if (last && turn.outOfPictures) children.add(_OutOfPictures(turn: turn, onAgain: onAgain));
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: children);
    }
    final why = switch (turn.status) {
      AiTurnStatus.stopped => turn.refunded ? l.aiStoppedRefund : l.aiStoppedSpent,
      AiTurnStatus.blocked => l.aiBlockedSafety,
      _ when turn.problem != null => aiProblemText(l, turn.problem!),
      // 다 됐는데 사진도 답도 없다 = 신고해서 숨긴 결과.
      AiTurnStatus.done => l.aiReportDoneToast,
      _ => l.aiFailed,
    };
    if (turn.problem == AiProblem.dailyLimit) {
      // 오늘 말 횟수를 다 썼다 (ADR 0077): 다시 하기는 소용없으니 카드에 언제 돌아오는지와 위 플랜만.
      children.add(_DailyLimit(turn: turn, last: last));
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: children);
    }
    children.addAll([
      KeepWordsText(why, style: text.bodyMedium),
      const SizedBox(height: BcSpace.sm),
      OutlinedButton.icon(
        key: ValueKey('ai.turn.again.${turn.id}'),
        onPressed: onAgain,
        icon: const Icon(Icons.refresh_rounded),
        label: Text(l.aiRegenerate),
      ),
    ]);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: children);
  }
}

/// 결과 한 장: 사진 비율 그대로, 누르면 크게 보기.
class _OneResult extends StatelessWidget {
  const new({required this.turn, required this.path});

  final AiTurn turn;
  final String path;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    return Semantics(
      button: true,
      label: l.aiPhotoOpen(1),
      child: BcPressable(
        child: GestureDetector(
          key: ValueKey('ai.turn.open.${turn.id}'),
          onTap: () =>
              unawaited(context.push(Routes.aiResultWith(turn.jobId!, idSpec: turn.idSpec))),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(BcRadius.xl),
            child: Image.file(
              File(path),
              fit: BoxFit.contain,
              cacheWidth: 1080,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => SizedBox(
                width: BcSize.threadMakingW,
                height: BcSize.threadMakingH,
                child: ColoredBox(color: p.surface),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 만드는 중: 내 사진이 흐릿하게 녹아 있고 그 위로 바탕색 막 + 반짝이는 모양들.
/// 흐림은 아주 작게 풀어 키운 것이라 따로 계산하지 않는다 (발열). 사진이 없으면 막과 모양만.
class _Changing extends StatelessWidget {
  const new({required this.photo});

  final String? photo;

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    final shot = photo;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (shot != null)
          Image.file(
            File(shot),
            fit: BoxFit.cover,
            cacheWidth: 14,
            excludeFromSemantics: true,
            errorBuilder: (_, _, _) => const SizedBox.expand(),
          ),
        AiWorkingVisual(veil: shot == null ? p.surface : p.canvas.withValues(alpha: 0.6)),
      ],
    );
  }
}

/// 넣은 사진 크게 보기: 옆으로 넘기고, 아래로 밀거나 ✕ 로 닫는다.
Future<void> showAiPhotos(BuildContext context, List<String> paths, {int start = 0}) =>
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => _PhotoPager(paths: paths, start: start),
      ),
    );

class _PhotoPager extends StatefulWidget {
  const new({required this.paths, required this.start});

  final List<String> paths;
  final int start;

  @override
  State<_PhotoPager> createState() => _PhotoPagerState();
}

class _PhotoPagerState extends State<_PhotoPager> {
  late final _pages = PageController(initialPage: widget.start);
  late int _at = widget.start;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final n = widget.paths.length;
    return Scaffold(
      key: const ValueKey('ai.photos'),
      appBar: BcTopBar(
        close: true,
        closeKey: const ValueKey('ai.photos.close'),
        onClose: () => Navigator.of(context).maybePop(),
        title: n > 1 ? l.aiPhotoCount(_at + 1, n) : null,
      ),
      body: SwipeDismiss(
        onDismiss: () => Navigator.of(context).maybePop(),
        child: PageView.builder(
          controller: _pages,
          itemCount: n,
          onPageChanged: (i) => setState(() => _at = i),
          itemBuilder: (_, i) => Padding(
            padding: const EdgeInsets.all(BcSpace.lg),
            child: Image.file(
              File(widget.paths[i]),
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => ColoredBox(color: p.surface),
            ),
          ),
        ),
      ),
    );
  }
}

/// 말·결과 밑의 작은 선 아이콘 (닿는 곳은 48).
class _Tiny extends StatelessWidget {
  const new({required this.id, required this.tip, required this.icon, required this.onTap});

  final String id;
  final String tip;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => IconButton(
    key: ValueKey(id),
    tooltip: tip,
    iconSize: BcSpace.xl,
    color: BcTheme.of(context).textSecondary,
    onPressed: onTap,
    icon: Icon(icon),
  );
}

/// 답 아래 작은 한 줄: 기억해 둔 것(누르면 소담 기억 화면) · 꺼져 있으면 '다음에도 기억해 둘까요?' + [기억하기].
/// 알림창처럼 떠들지 않고 회색 한 줄로 (클로드·챗GPT 의 '메모리 업데이트' 처럼).
class _MemoryLine extends ConsumerWidget {
  const new({required this.turn});

  final AiTurn turn;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final style = Theme.of(context).textTheme.bodySmall?.copyWith(color: p.textSecondary);
    final added = turn.remember.map((r) => r.text).join(' · ');
    final gone = turn.forget.join(' · ');
    if (turn.remembered) {
      return Padding(
        padding: const EdgeInsets.only(bottom: BcSpace.sm),
        child: InkWell(
          key: ValueKey('ai.turn.memory.${turn.id}'),
          borderRadius: BorderRadius.circular(BcRadius.sm),
          onTap: () => unawaited(context.push(Routes.aiMemory)),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: BcSpace.xs),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.bookmark_border_rounded,
                  size: BcSize.backIcon - BcSpace.xs,
                  color: p.textSecondary,
                ),
                const SizedBox(width: BcSpace.xs),
                Expanded(
                  child: Text(
                    [
                      if (added.isNotEmpty) l.aiTurnRemembered(added),
                      if (gone.isNotEmpty) l.aiTurnForgot(gone),
                    ].join('\n'),
                    style: style,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    // 꺼져 있다: 새로 들은 취향이 있을 때만 묻는다 (잊어 달라는 말은 적어 둔 게 없으니 묻지 않는다).
    if (added.isEmpty) return const SizedBox.shrink();
    return Padding(
      key: ValueKey('ai.turn.memoryOffer.${turn.id}'),
      padding: const EdgeInsets.only(bottom: BcSpace.sm),
      child: Row(
        children: [
          Icon(
            Icons.bookmark_border_rounded,
            size: BcSize.backIcon - BcSpace.xs,
            color: p.textSecondary,
          ),
          const SizedBox(width: BcSpace.xs),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l.aiTurnRememberOffer, style: style),
                Text(added, style: style?.copyWith(color: p.textPrimary)),
              ],
            ),
          ),
          TextButton(
            key: ValueKey('ai.turn.memoryYes.${turn.id}'),
            onPressed: () async {
              if (!await ensureAiMemory(context, ref)) return;
              await ref.read(aiThreadProvider.notifier).rememberNow(turn.id);
            },
            child: Text(l.aiTurnRememberButton),
          ),
        ],
      ),
    );
  }
}

/// 그림을 만든 답 아래 회색 한 줄: 구독 그림이 얼마 안 남았다 / 산 그림으로 넘어갔다 (한 기간에 한 번, ADR 0076).
class _WalletNote extends StatelessWidget {
  const new({required this.id, required this.note});

  final int id;
  final AiWalletNote note;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    return Padding(
      key: ValueKey('ai.turn.wallet.$id'),
      padding: const EdgeInsets.only(top: BcSpace.xs, bottom: BcSpace.xs),
      child: Text(switch (note) {
        AiWalletNote.fewLeft => l.aiWalletFewLeft(
          ProviderScope.containerOf(context).read(remoteConfigProvider).picturesFewLeft,
        ),
        AiWalletNote.switched => l.aiWalletSwitched,
      }, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: p.textSecondary)),
    );
  }
}

/// 그림이 다 떨어져서 말로만 도운 답 아래 카드 (ADR 0076). 결제창을 갑자기 띄우지 않고 대화 안에서만:
/// 다시 채워지는 날 · 한 칸 위 플랜 (ADR 0077, 묶음은 팔지 않음). 그림이 들어오면 '다시 하기' 하나로 바뀐다.
class _OutOfPictures extends ConsumerWidget {
  const new({required this.turn, required this.onAgain});

  final AiTurn turn;
  final VoidCallback? onAgain;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final text = Theme.of(context).textTheme;
    final credits = ref.watch(aiCreditsProvider).value ?? 0;
    final Widget body;
    if (credits > 0) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l.aiOutOfPicturesReady, style: text.titleSmall),
          const SizedBox(height: BcSpace.sm),
          FilledButton.icon(
            key: ValueKey('ai.turn.outRetry.${turn.id}'),
            onPressed: onAgain,
            icon: const Icon(Icons.refresh_rounded),
            label: Text(l.aiOutOfPicturesRetryButton),
          ),
        ],
      );
    } else {
      final wallet = ref.watch(aiWalletProvider).value;
      final tier = wallet?.tier ?? AiTier.free;
      final ends = wallet?.periodEndsAt;
      final up = upgradeLabel(l, tier);
      final sub = wallet != null && wallet.hasPeriod && ends != null
          ? l.aiOutOfPicturesRefill(picturesDate(l, ends), wallet.periodTotal)
          : tier == AiTier.free
          ? l.aiOutOfPicturesBody
          : null;
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l.aiOutOfPicturesTitle, style: text.titleSmall),
          if (sub != null) ...[
            const SizedBox(height: BcSpace.xxs),
            Text(sub, style: text.bodySmall?.copyWith(color: p.textSecondary)),
          ],
          if (up != null) ...[
            const SizedBox(height: BcSpace.md),
            FilledButton(
              key: ValueKey('ai.turn.outUp.${turn.id}'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(BcSize.touchTarget + BcSpace.xs),
              ),
              onPressed: () => openUpgrade(context, tier),
              child: Text(up),
            ),
          ],
        ],
      );
    }
    return _PlanCard(id: 'ai.turn.out.${turn.id}', child: body);
  }
}

/// 다 떨어짐·오늘 다 씀 카드의 테두리 (같은 모양으로).
class _PlanCard extends StatelessWidget {
  const new({required this.id, required this.child});

  final String id;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    return Container(
      key: ValueKey(id),
      width: double.infinity,
      margin: const EdgeInsets.only(top: BcSpace.sm),
      padding: const EdgeInsets.all(BcSpace.lg),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(BcRadius.xl),
        border: Border.all(color: p.border),
      ),
      child: AnimatedSize(duration: BcMotion.crossfade, child: child),
    );
  }
}

/// 오늘 말 횟수를 다 쓴 마디 (ADR 0077): 언제 돌아오는지 + 한 칸 위 플랜. 맨 위(PRO+)면 단추 없이 글만.
/// 위 플랜 단추는 마지막 마디에만 (지난 마디마다 결제 단추가 쌓이지 않게).
class _DailyLimit extends ConsumerWidget {
  const new({required this.turn, required this.last});

  final AiTurn turn;
  final bool last;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final text = Theme.of(context).textTheme;
    final tier = ref.watch(aiWalletProvider).value?.tier;
    final up = !last || tier == null ? null : upgradeLabel(l, tier);
    return _PlanCard(
      id: 'ai.turn.daily.${turn.id}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l.aiDailyLimitTitle, style: text.titleSmall),
          const SizedBox(height: BcSpace.xxs),
          Text(l.picturesChatNote, style: text.bodySmall?.copyWith(color: p.textSecondary)),
          if (tier != null && up != null) ...[
            const SizedBox(height: BcSpace.md),
            FilledButton(
              key: ValueKey('ai.turn.dailyUp.${turn.id}'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(BcSize.touchTarget + BcSpace.xs),
              ),
              onPressed: () => openUpgrade(context, tier),
              child: Text(up),
            ),
          ],
        ],
      ),
    );
  }
}
