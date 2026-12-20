import 'dart:async';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/l10n/labels.g.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/widgets/photo_source.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// 템플릿 탭: 필터 묶음 목록 (설계서 19.5). 묶음을 고르면 그 첫 필터로 카메라를 열거나,
/// 사진을 골라 에디터로 간다.
class TemplatesPage extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l.templatesTitle)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(BcSpace.lg, 0, BcSpace.lg, BcSpace.xxl),
        children: [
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
