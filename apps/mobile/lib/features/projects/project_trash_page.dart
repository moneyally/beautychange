import 'dart:io';

import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/widgets/bc_top_bar.dart';
import 'package:beautychange/core/widgets/keep_words.dart';
import 'package:beautychange/features/projects/project_repository.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// 휴지통 (나 → 작업 → 휴지통 아이콘). 지운 프로젝트를 30일 안에 되살린다 (projectsDeleteBody 약속).
class ProjectTrashPage extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final trash = ref.watch(projectTrashProvider);
    return Scaffold(
      appBar: BcTopBar(title: l.projectsTrashTitle),
      body: trash.when(
        loading: () => const Center(child: CircularProgressIndicator.adaptive()),
        error: (_, _) => Center(child: Text(l.commonErrorGeneric)),
        data: (items) => items.isEmpty
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(BcSpace.xxxl),
                  child: KeepWordsText(l.projectsTrashEmpty, textAlign: TextAlign.center),
                ),
              )
            : ListView(
                padding: const EdgeInsets.symmetric(vertical: BcSpace.md),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(BcSpace.lg, 0, BcSpace.lg, BcSpace.md),
                    child: KeepWordsText(
                      l.projectsTrashBody,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  for (final t in items) _TrashTile(item: t),
                ],
              ),
      ),
    );
  }
}

class _TrashTile extends ConsumerWidget {
  const new({required this.item});

  final TrashedProject item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final project = item.project;
    final title = project.name ?? DateFormat.MMMd(l.localeName).format(project.updatedAt.toLocal());
    final left = item.purgeAt.difference(DateTime.now().toUtc());
    // 남은 시간이 하루 미만이어도 '0일'이 아니라 '1일'로 (올림).
    final days = (left.inHours / 24).ceil().clamp(1, ProjectRepository.trashDays);
    return ListTile(
      key: ValueKey('trash.${project.id}'),
      contentPadding: const EdgeInsets.symmetric(horizontal: BcSpace.lg, vertical: BcSpace.xs),
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(BcRadius.sm),
        child: SizedBox.square(
          dimension: BcSize.touchTarget,
          child: Image.file(
            File(project.sourcePath),
            fit: BoxFit.cover,
            cacheWidth: 144,
            errorBuilder: (_, _, _) => ColoredBox(color: p.surface),
          ),
        ),
      ),
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(l.projectsTrashPurgeIn(days)),
      trailing: TextButton(
        key: ValueKey('trash.restore.${project.id}'),
        onPressed: () async {
          final messenger = ScaffoldMessenger.of(context);
          await ref.read(projectsProvider.notifier).restore(project.id);
          messenger
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(l.projectsRestoredToast)));
        },
        child: Text(l.projectsRestoreButton),
      ),
    );
  }
}
