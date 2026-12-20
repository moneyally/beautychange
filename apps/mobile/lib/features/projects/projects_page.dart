import 'dart:io';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/widgets/bc_sheet.dart';
import 'package:beautychange/core/widgets/photo_source.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:beautychange/features/projects/project_repository.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

class ProjectsPage extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final projects = ref.watch(projectsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l.projectsTitle)),
      body: projects.when(
        loading: () => const Center(child: CircularProgressIndicator.adaptive()),
        error: (_, _) => Center(child: Text(l.commonErrorGeneric)),
        data: (items) => items.isEmpty
            ? _Empty(
                onPick: () async {
                  final path = await pickPhotoFromSystem();
                  if (path != null && context.mounted) {
                    await context.push(Routes.editorWith(source: path));
                  }
                },
              )
            : GridView.builder(
                padding: const EdgeInsets.all(BcSpace.lg),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: BcSpace.sm,
                  crossAxisSpacing: BcSpace.sm,
                  childAspectRatio: 3 / 4,
                ),
                itemCount: items.length,
                itemBuilder: (context, i) => _ProjectTile(project: items[i]),
              ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const new({required this.onPick});

  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.all(BcSpace.xxxl),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            l.projectsEmpty,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: BcSpace.xl),
          FilledButton(onPressed: onPick, child: Text(l.homeEditCta)),
        ],
      ),
    );
  }
}

enum _Action { duplicate, rename, delete }

class _ProjectTile extends ConsumerWidget {
  const new({required this.project});

  final Project project;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final saved = project.isSaved(RenderPlan.build(project.stack, sourceId: project.id).hash);
    final title = project.name ?? DateFormat.MMMd(l.localeName).format(project.updatedAt.toLocal());
    return InkWell(
      borderRadius: BorderRadius.circular(BcRadius.md),
      onTap: () => context.push(Routes.editorWith(project: project.id)),
      onLongPress: () => _menu(context, ref),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(BcRadius.md),
              child: Image.file(
                File(project.sourcePath),
                fit: BoxFit.cover,
                width: double.infinity,
                cacheWidth: 360,
                errorBuilder: (_, _, _) => ColoredBox(color: p.surface),
              ),
            ),
          ),
          const SizedBox(height: BcSpace.xs),
          Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
          Text(
            saved ? l.projectsSaved : l.projectsUnsaved,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  Future<void> _menu(BuildContext context, WidgetRef ref) async {
    final l = AppLocalizations.of(context);
    final action = await showModalBottomSheet<_Action>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(l.projectsDuplicate),
              onTap: () => Navigator.pop(context, _Action.duplicate),
            ),
            ListTile(
              title: Text(l.projectsRename),
              onTap: () => Navigator.pop(context, _Action.rename),
            ),
            ListTile(
              title: Text(
                l.projectsDelete,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              onTap: () => Navigator.pop(context, _Action.delete),
            ),
          ],
        ),
      ),
    );
    if (action == null || !context.mounted) return;
    final notifier = ref.read(projectsProvider.notifier);
    switch (action) {
      case _Action.duplicate:
        final now = DateTime.now().toUtc();
        await notifier.save(
          Project(
            id: 'p${now.microsecondsSinceEpoch}',
            name: project.name,
            sourcePath: project.sourcePath,
            stack: project.stack,
            createdAt: now,
            updatedAt: now,
          ),
        );
      case _Action.rename:
        final name = await _askName(context, project.name ?? '');
        if (name != null && name.trim().isNotEmpty) {
          await notifier.save(
            project.copyWith(name: name.trim(), updatedAt: DateTime.now().toUtc()),
          );
        }
      case _Action.delete:
        final ok = await showBcSheet(
          context,
          body: l.projectsDeleteBody,
          primary: l.projectsDelete,
          secondary: l.commonCancel,
          destructive: true,
        );
        if (ok ?? false) await notifier.delete(project.id);
    }
  }

  Future<String?> _askName(BuildContext context, String initial) {
    final l = AppLocalizations.of(context);
    final controller = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.projectsRename),
        content: TextField(controller: controller, autofocus: true, maxLength: 30),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(l.commonCancel)),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: Text(l.commonDone),
          ),
        ],
      ),
    ).whenComplete(controller.dispose);
  }
}
