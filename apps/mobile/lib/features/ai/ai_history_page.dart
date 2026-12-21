import 'dart:async';
import 'dart:io';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/l10n/ai_labels.g.dart';
import 'package:beautychange/core/widgets/keep_words.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_history.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// AI 보관함 화면 (제목 줄 포함). 나 → 작업 안에서는 [AiHistoryView] 만 쓴다.
class AiHistoryPage extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(AppLocalizations.of(context).aiHistoryTitle)),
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
    final api = ref.read(aiApiProvider);
    if (api == null) return;
    final history = ref.read(aiHistoryProvider.notifier);
    for (final e in ref.read(aiHistoryProvider).where((e) => e.pending).toList()) {
      try {
        await collectAiJob(api, history, await api.job(e.jobId));
      } on AiApiException {
        // 서버가 모르는 작업(404)이거나 끊김. 다음에 열 때 다시 묻는다.
      }
      if (!mounted) return;
    }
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
                  onTap: switch (e.status) {
                    'done' => () => context.push(Routes.aiResultWith(e.jobId)),
                    'pending' => () => context.push(Routes.aiJobWith(e.jobId)),
                    // 실패한 건 같은 템플릿을 다시 열어 새로 만들게 한다 (빈 탭 금지).
                    _ when builtInAiTemplates.any((t) => t.id == e.template) => () => context.push(
                      Routes.aiTemplateWith(e.template),
                    ),
                    _ => null,
                  },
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
