import 'dart:async';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/design/page_width.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/l10n/ai_labels.g.dart';
import 'package:beautychange/core/l10n/labels.g.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/widgets/bc_pressable.dart';
import 'package:beautychange/core/widgets/photo_source.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// 템플릿 탭: AI 템플릿(서버가 있을 때만) + 필터 묶음 목록 (설계서 19.5). 필터 묶음을 고르면
/// 그 첫 필터로 카메라를 열거나, 사진을 골라 에디터로 간다.
class TemplatesPage extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final ai = ref.watch(aiApiProvider) != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(l.templatesTitle),
        actions: [
          if (ai)
            IconButton(
              tooltip: l.aiHistoryTitle,
              icon: const Icon(Icons.photo_library_outlined),
              onPressed: () => context.push(Routes.aiHistory),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(BcSpace.lg, 0, BcSpace.lg, BcSpace.xxl),
        children: [
          if (ai) ...[const AiTemplatesSection(), const SizedBox(height: BcSpace.xxl)],
          Text(l.templatesBody, style: theme.textTheme.bodyMedium),
          const SizedBox(height: BcSpace.lg),
          for (final c in builtInFilterCategories)
            _CategoryCard(
              category: c,
              filters: [
                for (final f in builtInFilters)
                  if (f.category == c.id) f,
              ],
              onCamera: (filterId) => context.push(Routes.cameraWith(filterId: filterId)),
              onEdit: () async {
                final path = await pickPhotoFromSystem();
                if (path == null || !context.mounted) return;
                ref.read(analyticsProvider).firstEditStart(source: EvFirstEditStartSource.gallery);
                unawaited(context.push(Routes.editorWith(source: path)));
              },
            ),
        ],
      ),
    );
  }
}

class _CategoryCard extends StatelessWidget {
  const new({
    required this.category,
    required this.filters,
    required this.onCamera,
    required this.onEdit,
  });

  final FilterCategory category;
  final List<FilterDef> filters;
  final ValueChanged<String> onCamera;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final theme = Theme.of(context);
    if (filters.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: BcSpace.md),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(BcRadius.lg),
          border: Border.all(color: p.border),
        ),
        child: Padding(
          padding: const EdgeInsets.all(BcSpace.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(filterCategoryLabel(l, category.id), style: theme.textTheme.titleMedium),
              const SizedBox(height: BcSpace.sm),
              Wrap(
                spacing: BcSpace.sm,
                runSpacing: BcSpace.xs,
                children: [
                  for (final f in filters)
                    ActionChip(
                      label: Text([filterLabel(l, f.id), if (f.isPro) 'PRO'].join(' · ')),
                      onPressed: () => onCamera(f.id),
                    ),
                ],
              ),
              const SizedBox(height: BcSpace.md),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      onPressed: () => onCamera(filters.first.id),
                      child: Text(l.templatesUse),
                    ),
                  ),
                  const SizedBox(width: BcSpace.sm),
                  Expanded(
                    child: OutlinedButton(onPressed: onEdit, child: Text(l.homeEditCta)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 템플릿 탭에서 고른 AI 묶음 (null = 전체). 홈 '모두 보기'가 미리 골라 두고 탭으로 넘어온다.
final aiTemplatesCategoryProvider = NotifierProvider<AiTemplatesCategory, String?>(
  AiTemplatesCategory.new,
);

class AiTemplatesCategory extends Notifier<String?> {
  @override
  String? build() => null;

  // ignore: use_setters_to_change_properties — 다른 Notifier 들과 같은 모양(set)으로 둔다.
  void set(String? category) => state = category;
}

/// AI 템플릿 묶음 (마켓 모양, 오너 2026-12-21 '클링처럼'): 묶음 칩.
/// '전체'면 묶음마다 한 줄씩 옆으로 넘기는 표지 카드, 묶음을 고르면 2열 표지 격자.
/// 표지 = 그 템플릿으로 나오는 예시 사진(ssot cover). 없으면 묶음 색 카드.
class AiTemplatesSection extends ConsumerStatefulWidget {
  const new({super.key});

  /// 줄 하나에 카드가 몇 장 보이는지 (다음 카드가 조금 보여 옆으로 넘길 수 있음을 알린다).
  /// 폰 2.3장, 넓은 화면 3.3장.
  static double cardsPerRow(double width) => isWideWidth(width) ? 3.3 : 2.3;

  @override
  ConsumerState<AiTemplatesSection> createState() => _AiTemplatesSectionState();
}

class _AiTemplatesSectionState extends ConsumerState<AiTemplatesSection> {
  String? get _category => ref.watch(aiTemplatesCategoryProvider);

  void _pick(String? c) => ref.read(aiTemplatesCategoryProvider.notifier).set(c);

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final all = ref.watch(aiTemplatesProvider);
    final categories = {for (final t in all) t.category}.toList();
    final selected = _category;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l.aiTemplatesSectionTitle, style: theme.textTheme.titleLarge),
        const SizedBox(height: BcSpace.xs),
        Text(l.aiTemplatesSectionBody, style: theme.textTheme.bodyMedium),
        const SizedBox(height: BcSpace.md),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final c in [null, ...categories])
                Padding(
                  padding: const EdgeInsets.only(right: BcSpace.sm),
                  child: ChoiceChip(
                    label: Text(c == null ? l.aiTplCatAll : aiCategoryLabel(l, c)),
                    selected: _category == c,
                    onSelected: (_) => _pick(c),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: BcSpace.lg),
        // 전체 ↔ 묶음 격자를 서로 스며들게 바꾼다 (설계서 4장).
        AnimatedSwitcher(
          duration: BcMotion.crossfade,
          layoutBuilder: (current, previous) =>
              Stack(alignment: Alignment.topCenter, children: [...previous, ?current]),
          child: KeyedSubtree(
            key: ValueKey(selected ?? '_all'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (selected == null)
                  for (final c in categories)
                    AiCategoryRow(
                      category: c,
                      templates: [
                        for (final t in all)
                          if (t.category == c) t,
                      ],
                      onSeeAll: () => _pick(c),
                    )
                else
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    // 폰 2칸, 넓으면 칸 수만 늘린다 (카드 한 장이 커지지 않게).
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: BcSize.gridCardMax,
                      mainAxisSpacing: BcSpace.md,
                      crossAxisSpacing: BcSpace.md,
                      childAspectRatio: AiCoverCard.aspect,
                    ),
                    itemCount: all.where((t) => t.category == selected).length,
                    itemBuilder: (_, i) => AiCoverCard(
                      template: all.where((t) => t.category == selected).elementAt(i),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// 묶음 한 줄: 이름 + 모두 보기, 그 아래 옆으로 넘기는 표지 카드.
class AiCategoryRow extends StatelessWidget {
  const new({super.key, required this.category, required this.templates, required this.onSeeAll});

  final String category;
  final List<AiTemplateDef> templates;
  final VoidCallback onSeeAll;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: BcSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(aiCategoryLabel(l, category), style: theme.textTheme.titleMedium),
              ),
              if (templates.length > 1)
                TextButton(onPressed: onSeeAll, child: Text(l.aiTplSeeAllButton)),
            ],
          ),
          const SizedBox(height: BcSpace.xs),
          LayoutBuilder(
            builder: (_, box) {
              final per = AiTemplatesSection.cardsPerRow(box.maxWidth);
              final width = (box.maxWidth - BcSpace.md * per.floor()) / per;
              return SizedBox(
                height: width / AiCoverCard.aspect,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: templates.length,
                  separatorBuilder: (_, _) => const SizedBox(width: BcSpace.md),
                  itemBuilder: (_, i) => SizedBox(
                    width: width,
                    child: AiCoverCard(template: templates[i]),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// 표지 카드: 사진 위에 이름·크레딧. 사진 위 글자는 카메라 화면처럼 어두운 막 위 흰 글자.
class AiCoverCard extends StatelessWidget {
  const new({super.key, required this.template});

  final AiTemplateDef template;

  /// 표지 사진 비율 (세로 2:3, 템플릿 결과 portrait 와 같음).
  static const double aspect = 2 / 3;

  static IconData iconOf(String category) => switch (category) {
    'profile' => Icons.portrait_outlined,
    'couple' => Icons.favorite_border,
    'friends' => Icons.groups_outlined,
    'season' => Icons.local_florist_outlined,
    _ => Icons.auto_awesome_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final theme = Theme.of(context);
    final t = template;
    final people = t.inputs.length;
    final label = aiTemplateLabel(l, t.id);
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: BcPressable(
        child: Material(
          color: p.surface,
          borderRadius: BorderRadius.circular(BcRadius.lg),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => context.push(Routes.aiTemplateWith(t.id)),
            child: Stack(
              fit: StackFit.expand,
              children: [
                AiCoverImage(template: t),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: const [0.45, 1],
                      colors: [p.scrim.withValues(alpha: 0), p.scrim],
                    ),
                  ),
                ),
                Positioned(
                  left: BcSpace.sm,
                  right: BcSpace.sm,
                  bottom: BcSpace.sm,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(color: p.onCamera),
                      ),
                      const SizedBox(height: BcSpace.xxs),
                      Text(
                        [
                          l.aiCreditBadge(t.credits),
                          if (people > 1) l.aiPeopleBadge(people),
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(color: p.onCameraMuted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 표지 사진만 (카드·템플릿 화면이 같이 쓴다). 표지가 없으면 묶음 색 + 아이콘.
class AiCoverImage extends StatelessWidget {
  const new({super.key, required this.template});

  final AiTemplateDef template;

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    final cover = template.cover;
    final fallback = DecoratedBox(
      key: ValueKey('aiCover.fallback.${template.id}'),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [p.accentSoft, p.surfaceRaised],
        ),
      ),
      child: Center(
        child: Icon(AiCoverCard.iconOf(template.category), size: 40, color: p.onAccentSoft),
      ),
    );
    if (cover == null) return fallback;
    return LayoutBuilder(
      builder: (context, box) {
        final dpr = MediaQuery.devicePixelRatioOf(context);
        final w = box.maxWidth.isFinite ? (box.maxWidth * dpr).round() : null;
        return Image.asset(
          cover,
          key: ValueKey('aiCover.${template.id}'),
          fit: BoxFit.cover,
          // 얼굴이 위쪽에 있도록 그렸다 (IMAGE_PROMPTS.md). 잘릴 때 위를 남긴다.
          alignment: const Alignment(0, -0.3),
          cacheWidth: w,
          excludeFromSemantics: true,
          errorBuilder: (_, _, _) => fallback,
        );
      },
    );
  }
}
