import 'dart:async';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/l10n/ai_labels.g.dart';
import 'package:beautychange/core/l10n/labels.g.dart';
import 'package:beautychange/core/state/providers.dart';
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

/// AI 템플릿 묶음: 묶음 칩 + 2열 카드. 카드를 누르면 사진 넣는 화면.
class AiTemplatesSection extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<AiTemplatesSection> createState() => _AiTemplatesSectionState();
}

class _AiTemplatesSectionState extends ConsumerState<AiTemplatesSection> {
  String? _category;

  static IconData _icon(String category) => switch (category) {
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
    final all = ref.watch(aiTemplatesProvider);
    final categories = {for (final t in all) t.category}.toList();
    final shown = [
      for (final t in all)
        if (_category == null || t.category == _category) t,
    ];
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
                    onSelected: (_) => setState(() => _category = c),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: BcSpace.md),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: BcSpace.md,
            crossAxisSpacing: BcSpace.md,
            childAspectRatio: 0.78,
          ),
          itemCount: shown.length,
          itemBuilder: (_, i) {
            final t = shown[i];
            final people = t.inputs.length;
            return Material(
              color: p.surface,
              borderRadius: BorderRadius.circular(BcRadius.lg),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => context.push(Routes.aiTemplateWith(t.id)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [p.accentSoft, p.surfaceRaised],
                          ),
                        ),
                        child: Center(
                          child: Icon(_icon(t.category), size: 40, color: p.onAccentSoft),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(BcSpace.sm),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            aiTemplateLabel(l, t.id),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall,
                          ),
                          const SizedBox(height: BcSpace.xxs),
                          Text(
                            [
                              l.aiCreditBadge(t.credits),
                              if (people > 1) l.aiPeopleBadge(people),
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(color: p.textSecondary),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}
