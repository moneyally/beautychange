import 'dart:async';
import 'dart:io';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/l10n/ai_labels.g.dart';
import 'package:beautychange/core/widgets/bc_sheet.dart';
import 'package:beautychange/core/widgets/bc_top_bar.dart';
import 'package:beautychange/core/widgets/keep_words.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_history.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:beautychange/features/ai/ai_thread.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// AI 보관함 화면 (제목 줄 포함). 나 → 작업 안에서는 [AiHistoryView] 만 쓴다.
class AiHistoryPage extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: BcTopBar(title: AppLocalizations.of(context).aiHistoryTitle),
    body: const AiHistoryView(),
  );
}

/// AI 보관함 격자. 열면 '만드는 중'인 작업을 서버에 한 번씩 물어 다 된 것을 받아 온다.
class AiHistoryView extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<AiHistoryView> createState() => _AiHistoryViewState();
}

class _AiHistoryViewState extends ConsumerState<AiHistoryView> {
  @override
  void initState() {
    super.initState();
    unawaited(_resume());
  }

  Future<void> _resume() async {
    if (ref.read(aiApiProvider) == null) return;
    final jobs = ref.read(aiJobsProvider);
    // 못 찾던 작업도 다시 묻는다 — 만든 계정으로 다시 로그인했으면 이제 받을 수 있다.
    for (final e in [...ref.read(aiHistoryProvider)]) {
      if (!e.pending && e.status != 'missing') continue;
      try {
        await jobs.collect(e.jobId);
      } on AiApiException {
        // 끊김. 다음에 열 때 다시 묻는다.
      }
      if (!mounted) return;
    }
  }

  /// 이 앱에 둔 결과 파일과 기록만 지운다 (사진 보관함에 저장한 것은 그대로).
  Future<void> _delete(String jobId) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showBcSheet(
      context,
      title: l.aiHistoryDeleteTitle,
      body: l.aiHistoryDeleteBody,
      primary: l.aiHistoryDeleteButton,
      secondary: l.commonCancel,
      destructive: true,
    );
    if (ok != true) return;
    await ref.read(aiHistoryProvider.notifier).remove(jobId);
    messenger.showSnackBar(SnackBar(content: Text(l.aiHistoryDeletedToast)));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final theme = Theme.of(context);
    final entries = ref.watch(aiHistoryProvider);
    return entries.isEmpty
        ? Center(
            child: Padding(
              padding: const EdgeInsets.all(BcSpace.xxl),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  KeepWordsText(
                    l.aiHistoryEmpty,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: BcSpace.lg),
                  FilledButton(
                    onPressed: () => context.go(Routes.templates),
                    child: Text(l.aiHistoryEmptyButton),
                  ),
                ],
              ),
            ),
          )
        : GridView.builder(
            padding: const EdgeInsets.all(BcSpace.lg),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: BcSize.gridCardMax,
              mainAxisSpacing: BcSpace.md,
              crossAxisSpacing: BcSpace.md,
              childAspectRatio: 3 / 4,
            ),
            itemCount: entries.length,
            itemBuilder: (_, i) {
              final e = entries[i];
              final label = e.template.isEmpty ? '' : aiTemplateLabel(l, e.template);
              final status = switch (e.status) {
                'done' => null,
                'pending' => l.aiHistoryPending,
                _ => l.aiHistoryFailed,
              };
              return Semantics(
                button: true,
                label: [label, ?status].join(' · '),
                child: InkWell(
                  borderRadius: BorderRadius.circular(BcRadius.lg),
                  onTap: openAiEntry(context, ref, e),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(BcRadius.lg),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (e.paths.isNotEmpty)
                          Image.file(
                            File(e.paths.first),
                            fit: BoxFit.cover,
                            cacheWidth: 400,
                            errorBuilder: (_, _, _) => ColoredBox(color: p.surface),
                          )
                        else
                          ColoredBox(color: p.surface),
                        // 만드는 중인 건 지우지 않는다 (결과를 받으면 거기서 지운다 — 크레딧을 이미 썼다).
                        if (e.status != 'pending')
                          Positioned(
                            top: 0,
                            right: 0,
                            child: IconButton(
                              key: ValueKey('ai.history.delete.${e.jobId}'),
                              tooltip: l.aiHistoryDeleteTooltip,
                              style: IconButton.styleFrom(
                                backgroundColor: p.canvas.withValues(alpha: 0.85),
                              ),
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () => unawaited(_delete(e.jobId)),
                            ),
                          ),
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: DecoratedBox(
                            decoration: BoxDecoration(color: p.canvas.withValues(alpha: 0.85)),
                            child: Padding(
                              padding: const EdgeInsets.all(BcSpace.sm),
                              child: Text(
                                [label, ?status].join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelMedium,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
  }
}

/// 보관함 한 칸을 눌렀을 때 (보관함 화면·AI 서랍 공통): 다 된 건 크게 보기, 만드는 중은 대화로 붙여 이어서 보기,
/// 실패한 건 새로 만들 곳으로 (빈 탭 금지) — 템플릿 화면, 말로 고치기·지우기는 AI 탭.
VoidCallback? openAiEntry(BuildContext context, WidgetRef ref, AiHistoryEntry e) =>
    switch (e.status) {
      'done' => () => context.push(Routes.aiResultWith(e.jobId)),
      'pending' => () {
        ref
            .read(aiThreadProvider.notifier)
            .adopt(
              jobId: e.jobId,
              template: e.template,
              photos: const [],
              prompt: aiTemplateLabel(AppLocalizations.of(context), e.template),
              sentAt: e.createdAt,
            );
        context.go(Routes.ai);
      },
      _ => switch (aiRetryLocation(e.template)) {
        final String to when to == Routes.ai => () => context.go(to),
        final String to => () => context.push(to),
        null => null,
      },
    };
