import 'dart:io';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/l10n/ai_labels.g.dart';
import 'package:beautychange/core/widgets/bc_glass.dart';
import 'package:beautychange/core/widgets/bc_wordmark.dart';
import 'package:beautychange/features/ai/ai_history.dart';
import 'package:beautychange/features/ai/ai_history_page.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:beautychange/features/templates/template_shelf.dart';
import 'package:beautychange/features/templates/templates_page.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// AI 탭 서랍 (ADR 0074): 왼쪽 위 ≡ 또는 왼쪽에서 밀면 열린다.
/// 위에서부터 로고 · 고정됨(별 표시한 AI 템플릿) · 최근 항목(AI 로 만든 것, 새 것부터) ·
/// 아래 떠 있는 줄 [설정] [AI 보관함] [새로 만들기].
class AiDrawer extends ConsumerWidget {
  const new({super.key, required this.onNew});

  /// 새로 만들기: 지금 대화를 비운다.
  final VoidCallback onNew;

  /// 최근 항목은 몇 개까지 (나머지는 보관함에).
  static const recentMax = 20;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final text = Theme.of(context).textTheme;
    final favorites = ref.watch(templateShelfProvider).favorites;
    final templates = {for (final t in ref.watch(aiTemplatesProvider)) aiKey(t.id): t};
    final pinned = [for (final k in favorites) ?templates[k]];
    final recent = ref.watch(aiHistoryProvider).take(recentMax).toList();
    void go(VoidCallback? action) {
      if (action == null) return;
      Navigator.of(context).pop();
      action();
    }

    Widget section(String title) => Padding(
      padding: const EdgeInsets.fromLTRB(BcSpace.xl, BcSpace.xl, BcSpace.xl, BcSpace.xs),
      child: Semantics(
        header: true,
        child: Text(
          title,
          style: text.labelLarge?.copyWith(color: p.textSecondary, fontWeight: FontWeight.w500),
        ),
      ),
    );

    Widget row({
      required Key key,
      required String title,
      String? subtitle,
      Widget? leading,
      VoidCallback? onTap,
    }) => InkWell(
      key: key,
      onTap: onTap == null ? null : () => go(onTap),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: BcSize.touchTarget + BcSpace.sm),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: BcSpace.xl, vertical: BcSpace.xs),
          child: Row(
            children: [
              if (leading != null) ...[leading, const SizedBox(width: BcSpace.md)],
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodyLarge,
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.labelMedium?.copyWith(fontWeight: FontWeight.w400),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    Widget thumb(Widget child) => ClipRRect(
      borderRadius: BorderRadius.circular(BcRadius.sm),
      child: SizedBox.square(
        dimension: BcSize.touchTarget - BcSpace.sm,
        child: ColoredBox(color: p.surface, child: child),
      ),
    );

    final bottom = MediaQuery.paddingOf(context).bottom;
    return Drawer(
      key: const ValueKey('ai.drawer'),
      backgroundColor: p.canvas,
      shape: const RoundedRectangleBorder(),
      child: Stack(
        children: [
          ListView(
            padding: EdgeInsets.only(
              top: MediaQuery.paddingOf(context).top + BcSpace.lg,
              bottom: bottom + BcSize.touchTarget * 2 + BcSpace.xl,
            ),
            children: [
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: BcSpace.xl),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: BcWordmark(height: BcSize.wordmarkLarge),
                  ),
                ),
              ),
              if (pinned.isNotEmpty) ...[
                section(l.aiDrawerPinnedTitle),
                for (final t in pinned)
                  row(
                    key: ValueKey('ai.drawer.pin.${t.id}'),
                    title: aiTemplateLabel(l, t.id),
                    leading: thumb(AiCoverImage(template: t)),
                    onTap: () => context.push(Routes.aiTemplateWith(t.id)),
                  ),
              ],
              section(l.aiDrawerRecentTitle),
              if (recent.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: BcSpace.xl, vertical: BcSpace.sm),
                  child: Text(l.aiHistoryEmpty, style: text.bodyMedium),
                )
              else
                for (final e in recent)
                  row(
                    key: ValueKey('ai.drawer.recent.${e.jobId}'),
                    title: e.template.isEmpty ? l.aiHistoryTitle : aiTemplateLabel(l, e.template),
                    subtitle: [
                      DateFormat.MMMd(l.localeName).format(e.createdAt.toLocal()),
                      if (e.pending) l.aiHistoryPending,
                      if (!e.pending && e.status != 'done') l.aiHistoryFailed,
                    ].join(' · '),
                    leading: thumb(
                      e.paths.isEmpty
                          ? const SizedBox.shrink()
                          : Image.file(
                              File(e.paths.first),
                              fit: BoxFit.cover,
                              cacheWidth: 120,
                              errorBuilder: (_, _, _) => const SizedBox.shrink(),
                            ),
                    ),
                    onTap: openAiEntry(context, e),
                  ),
            ],
          ),
          // 아래 떠 있는 줄: 지나가는 목록은 바탕색으로 스며든다.
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [p.canvas.withValues(alpha: 0), p.canvas],
                  stops: const [0, 0.5],
                ),
              ),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  BcSpace.lg,
                  BcSpace.xl,
                  BcSpace.lg,
                  bottom > 0 ? bottom : BcSpace.lg,
                ),
                child: Row(
                  spacing: BcSpace.sm,
                  children: [
                    BcGlass(
                      shape: const CircleBorder(),
                      child: IconButton(
                        key: const ValueKey('ai.drawer.settings'),
                        tooltip: l.mySettings,
                        onPressed: () => go(() => context.push(Routes.settings)),
                        icon: const Icon(Icons.settings_outlined),
                      ),
                    ),
                    Expanded(
                      child: BcGlass(
                        child: InkWell(
                          key: const ValueKey('ai.drawer.history'),
                          customBorder: const StadiumBorder(),
                          onTap: () => go(() => context.push(Routes.aiHistory)),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: BcSize.touchTarget),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg),
                              child: Row(
                                children: [
                                  Icon(Icons.photo_library_outlined, color: p.textSecondary),
                                  const SizedBox(width: BcSpace.sm),
                                  Flexible(
                                    child: Text(
                                      l.aiHistoryTitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: text.bodyLarge?.copyWith(color: p.textSecondary),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    IconButton.filled(
                      key: const ValueKey('ai.drawer.new'),
                      tooltip: l.aiThreadNew,
                      style: IconButton.styleFrom(
                        backgroundColor: p.textPrimary,
                        foregroundColor: p.canvas,
                        fixedSize: const Size.square(BcSize.touchTarget + BcSpace.xs),
                      ),
                      onPressed: () => go(onNew),
                      icon: const Icon(Icons.edit_square),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
