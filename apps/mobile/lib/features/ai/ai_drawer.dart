import 'package:beautychange/app/push_drawer.dart';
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
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// AI 탭 옆 서랍 (ADR 0074, 오너가 보낸 클로드 앱 서랍과 같은 짜임).
/// 위에서부터 로고 · 고정됨(별 표시한 AI 템플릿, ^ 로 접는다) · 최근 항목(만든 것, 새 것부터) ·
/// 아래 떠 있는 줄 [설정] [검색칸] [새로 만들기]. 줄은 글자 한 줄 + 작은 아이콘 — 썸네일은 쓰지 않는다.
class AiDrawer extends ConsumerStatefulWidget {
  const new({super.key, required this.onNew});

  /// 새로 만들기: 지금 대화를 비운다.
  final VoidCallback onNew;

  /// 최근 항목은 몇 개까지 (나머지는 보관함에).
  static const recentMax = 20;

  @override
  ConsumerState<AiDrawer> createState() => _AiDrawerState();
}

class _AiDrawerState extends ConsumerState<AiDrawer> {
  final _query = TextEditingController();
  bool _pinnedOpen = true;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  /// 서랍을 닫고 그다음에 한다 (밀려난 화면이 돌아온 뒤 새 화면이 뜬다).
  void _go(VoidCallback? action) {
    if (action == null) return;
    FocusScope.of(context).unfocus();
    ref.read(sidebarOpenProvider.notifier).set(on: false);
    action();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final text = Theme.of(context).textTheme;
    final q = _query.text.trim().toLowerCase();
    bool hit(String title) => q.isEmpty || title.toLowerCase().contains(q);
    final favorites = ref.watch(templateShelfProvider).favorites;
    final templates = {for (final t in ref.watch(aiTemplatesProvider)) aiKey(t.id): t};
    final pinned = [
      for (final k in favorites)
        if (templates[k] case final t? when hit(aiTemplateLabel(l, t.id))) t,
    ];
    String titleOf(AiHistoryEntry e) =>
        e.template.isEmpty ? l.aiHistoryTitle : aiTemplateLabel(l, e.template);
    final recent = [
      for (final e in ref.watch(aiHistoryProvider).take(AiDrawer.recentMax))
        if (hit(titleOf(e))) e,
    ];

    Widget header(String title, {Widget? trailing}) => Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(BcSpace.xl, BcSpace.xl, BcSpace.sm, BcSpace.xs),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.labelLarge?.copyWith(
                  color: p.textSecondary,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );

    Widget row({
      required Key key,
      required String title,
      required VoidCallback? onTap,
      IconData? icon,
      String? note,
    }) => InkWell(
      key: key,
      onTap: onTap == null ? null : () => _go(onTap),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: BcSize.touchTarget),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: BcSpace.xl, vertical: BcSpace.sm),
          child: Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: BcSize.backIcon, color: p.textSecondary),
                const SizedBox(width: BcSpace.md),
              ],
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.bodyLarge,
                ),
              ),
              if (note != null) ...[
                const SizedBox(width: BcSpace.sm),
                // 큰 글씨에서도 줄이 넘치지 않게 (제목과 자리를 나눠 쓰고 잘리면 … ).
                Flexible(
                  child: Text(
                    note,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.labelMedium?.copyWith(
                      color: p.textTertiary,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );

    final bottom = MediaQuery.paddingOf(context).bottom;
    return Material(
      key: const ValueKey('ai.drawer'),
      color: p.canvas,
      child: Stack(
        children: [
          ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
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
                header(
                  l.aiDrawerPinnedTitle,
                  trailing: IconButton(
                    key: const ValueKey('ai.drawer.pinnedToggle'),
                    tooltip: l.aiDrawerPinnedToggle,
                    onPressed: () => setState(() => _pinnedOpen = !_pinnedOpen),
                    icon: AnimatedRotation(
                      turns: _pinnedOpen ? 0 : 0.5,
                      duration: BcMotion.fast,
                      child: Icon(Icons.expand_less_rounded, color: p.textSecondary),
                    ),
                  ),
                ),
                if (_pinnedOpen)
                  for (final t in pinned)
                    row(
                      key: ValueKey('ai.drawer.pin.${t.id}'),
                      icon: Icons.auto_awesome_outlined,
                      title: aiTemplateLabel(l, t.id),
                      onTap: () => context.push(Routes.aiTemplateWith(t.id)),
                    ),
              ],
              header(
                l.aiDrawerRecentTitle,
                // 다 보기는 보관함에서 (서랍엔 최근 것만).
                trailing: TextButton(
                  key: const ValueKey('ai.drawer.history'),
                  onPressed: () => _go(() => context.push(Routes.aiHistory)),
                  child: Text(l.homeSeeAll),
                ),
              ),
              if (recent.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: BcSpace.xl, vertical: BcSpace.sm),
                  child: Text(
                    q.isEmpty ? l.aiHistoryEmpty : l.aiDrawerNoMatch,
                    style: text.bodyMedium?.copyWith(color: p.textSecondary),
                  ),
                )
              else
                for (final e in recent)
                  row(
                    key: ValueKey('ai.drawer.recent.${e.jobId}'),
                    title: titleOf(e),
                    note: e.pending
                        ? l.aiHistoryPending
                        : e.status != 'done'
                        ? l.aiHistoryFailed
                        : DateFormat.MMMd(l.localeName).format(e.createdAt.toLocal()),
                    onTap: openAiEntry(context, ref, e),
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
                        onPressed: () => _go(() => context.push(Routes.settings)),
                        icon: const Icon(Icons.settings_outlined),
                      ),
                    ),
                    Expanded(
                      child: BcGlass(
                        child: SizedBox(
                          height: BcSize.touchTarget,
                          child: TextField(
                            key: const ValueKey('ai.drawer.search'),
                            controller: _query,
                            onChanged: (_) => setState(() {}),
                            textInputAction: TextInputAction.search,
                            style: text.bodyLarge,
                            decoration: InputDecoration(
                              hintText: l.aiDrawerSearchHint,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              filled: false,
                              isCollapsed: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: BcSpace.lg,
                                vertical: BcSpace.md,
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
                      onPressed: () => _go(widget.onNew),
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
