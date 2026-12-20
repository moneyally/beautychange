import 'dart:io';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/l10n/labels.g.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/widgets/photo_source.dart';
import 'package:beautychange/features/projects/project_repository.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// 홈 (설계서 5.1): 찍기·편집 두 입구, 이어서 편집, 빠른 도구, 많이 쓰는 필터 묶음.
class HomePage extends ConsumerWidget {
  const new({super.key});

  Future<void> _edit(BuildContext context, WidgetRef ref) async {
    final path = await pickPhotoFromSystem();
    if (path == null || !context.mounted) return;
    ref.read(analyticsProvider).firstEditStart(source: EvFirstEditStartSource.gallery);
    await context.push(Routes.editorWith(source: path));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final projects = ref.watch(projectsProvider).value ?? const [];
    return Scaffold(
      appBar: AppBar(title: Text(l.appName)),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: BcSpace.lg),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg),
            child: Row(
              children: [
                Expanded(
                  child: _EntryCard(
                    icon: Icons.photo_camera,
                    label: l.homeCameraCta,
                    onTap: () => context.push(Routes.camera),
                  ),
                ),
                const SizedBox(width: BcSpace.md),
                Expanded(
                  child: _EntryCard(
                    icon: Icons.photo_library,
                    label: l.homeEditCta,
                    onTap: () => _edit(context, ref),
                  ),
                ),
              ],
            ),
          ),
          _SectionTitle(l.homeContinueTitle),
          if (projects.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg),
              child: Text(l.homeEmptyProjects, style: theme.textTheme.bodyMedium),
            )
          else
            SizedBox(
              height: BcSize.filterThumbH,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg),
                itemCount: projects.length.clamp(0, 10),
                separatorBuilder: (_, _) => const SizedBox(width: BcSpace.sm),
                itemBuilder: (context, i) => GestureDetector(
                  onTap: () => context.push(Routes.editorWith(project: projects[i].id)),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(BcRadius.md),
                    child: Image.file(
                      File(projects[i].sourcePath),
                      width: BcSize.filterThumbW,
                      fit: BoxFit.cover,
                      cacheWidth: 288,
                      errorBuilder: (_, _, _) =>
                          Container(width: BcSize.filterThumbW, color: BcTheme.of(context).surface),
                    ),
                  ),
                ),
              ),
            ),
          _SectionTitle(l.homeQuickTools),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg),
            child: Wrap(
              spacing: BcSpace.sm,
              runSpacing: BcSpace.sm,
              children: [
                for (final c in ToolCategory.values)
                  ActionChip(
                    label: Text(toolCategoryLabel(l, c)),
                    onPressed: () => _edit(context, ref),
                  ),
              ],
            ),
          ),
          _SectionTitle(l.homeTrending),
          SizedBox(
            height: BcSize.touchTarget,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg),
              itemCount: builtInFilterCategories.length,
              separatorBuilder: (_, _) => const SizedBox(width: BcSpace.sm),
              itemBuilder: (context, i) {
                final c = builtInFilterCategories[i];
                final first = builtInFilters.firstWhere((f) => f.category == c.id);
                return OutlinedButton(
                  onPressed: () => context.push(Routes.cameraWith(filterId: first.id)),
                  child: Text(filterCategoryLabel(l, c.id)),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const new(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(BcSpace.lg, BcSpace.xxl, BcSpace.lg, BcSpace.md),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );
}

class _EntryCard extends StatelessWidget {
  const new({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    return Material(
      color: p.surface,
      borderRadius: BorderRadius.circular(BcRadius.lg),
      child: InkWell(
        borderRadius: BorderRadius.circular(BcRadius.lg),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(BcSpace.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: p.accentText),
              const SizedBox(height: BcSpace.xxl),
              Text(label, style: Theme.of(context).textTheme.titleMedium),
            ],
          ),
        ),
      ),
    );
  }
}
