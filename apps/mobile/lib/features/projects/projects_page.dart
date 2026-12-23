import 'dart:async';
import 'dart:io';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/design/page_width.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/widgets/bc_sheet.dart';
import 'package:beautychange/core/widgets/keep_words.dart';
import 'package:beautychange/core/widgets/photo_pick.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:beautychange/features/projects/project_repository.dart';
import 'package:beautychange/features/projects/project_thumbs.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// 프로젝트 격자 (나 → 작업 안).
class ProjectsView extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final projects = ref.watch(projectsProvider);
    final l = AppLocalizations.of(context);
    return projects.when(
      loading: () => const Center(child: CircularProgressIndicator.adaptive()),
      error: (_, _) => Center(child: Text(l.commonErrorGeneric)),
      data: (items) => items.isEmpty
          ? _Empty(
              onPick: () async {
                final path = (await pickPhotos(context, ref)).firstOrNull;
                if (path != null && context.mounted) {
                  await context.push(Routes.editorWith(source: path));
                }
              },
            )
          : LayoutBuilder(
              builder: (context, box) {
                // 폰 3칸, 넓으면 칸이 [BcSize.gridThumbMax] 를 넘지 않게 칸 수를 늘린다.
                final inner = box.maxWidth - BcSpace.lg * 2;
                final columns = gridColumns(
                  inner,
                  maxCell: BcSize.gridThumbMax,
                  min: 3,
                  gap: BcSpace.sm,
                );
                final thumb = (inner - BcSpace.sm * (columns - 1)) / columns;
                return GridView.builder(
                  padding: const EdgeInsets.all(BcSpace.lg),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisSpacing: BcSpace.sm,
                    crossAxisSpacing: BcSpace.sm,
                    // 사진은 정사각형, 그 밑 두 줄은 글자 크기를 따라 늘어난다 (큰 글씨에서 넘치지 않게).
                    mainAxisExtent: thumb + _labelsHeight(context),
                  ),
                  itemCount: items.length,
                  itemBuilder: (context, i) => _ProjectTile(project: items[i]),
                );
              },
            ),
    );
  }
}

/// 제목·저장 상태 두 줄 높이 (기기 글자 배율 반영).
double _labelsHeight(BuildContext context) {
  final t = Theme.of(context).textTheme;
  final scaler = MediaQuery.textScalerOf(context);
  double line(TextStyle? s) => scaler.scale(s?.fontSize ?? 14) * (s?.height ?? 1.4);
  return BcSpace.xs + line(t.bodyMedium) + line(t.bodySmall) + 2;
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
          KeepWordsText(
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

class _ProjectTile extends ConsumerStatefulWidget {
  const new({required this.project});

  final Project project;

  @override
  ConsumerState<_ProjectTile> createState() => _ProjectTileState();
}

class _ProjectTileState extends ConsumerState<_ProjectTile> {
  /// 길게 누르는 동안 원본을 보여 준다 (앱 전체 규칙: 길게 누름 = 원본 비교).
  bool _original = false;
  String? _thumb;

  /// 썸네일을 부탁한 계획 해시 (같은 계획을 두 번 부탁하지 않게).
  String? _asked;

  Project get project => widget.project;

  RenderPlan get _plan => projectPlan(
    project,
    registry: ref.read(toolRegistryProvider),
    policy: ref.read(policyContextProvider),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _ensureThumb();
  }

  @override
  void didUpdateWidget(covariant _ProjectTile old) {
    super.didUpdateWidget(old);
    _ensureThumb();
  }

  /// 편집기에 가려진 동안은 Riverpod 3 가 이 카드의 다시 그리기를 멈춰 둔다(TickerMode 꺼짐) → 편집할 때마다
  /// 그리지 않고, 돌아와서 보일 때 마지막 편집으로 한 번 그린다 (시험: 편집기에 가려진 동안엔 그리지 않고…).
  void _ensureThumb() {
    final plan = _plan;
    final thumbs = ref.read(projectThumbsProvider);
    final cached = thumbs.cached(project.id, plan);
    if (cached != null || plan.steps.isEmpty) {
      _thumb = cached;
      _asked = plan.hash;
      return;
    }
    if (_asked == plan.hash) return;
    _asked = plan.hash;
    final hash = plan.hash;
    unawaited(
      thumbs.of(project, plan).then((path) {
        if (!mounted || _asked != hash) return;
        setState(() => _thumb = path);
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    // 정책(생년)이 바뀌면 계획·'저장됨' 표시도 다시 본다.
    ref
      ..watch(toolRegistryProvider)
      ..watch(policyContextProvider);
    final plan = _plan;
    final saved = project.isSaved(plan.hash);
    final title = project.name ?? DateFormat.MMMd(l.localeName).format(project.updatedAt.toLocal());
    // 편집이 바뀌었는데 새 그림이 아직이면 옛 썸네일 대신 원본을 보여 준다 (다른 모습을 보여 주지 않게).
    final thumb = _asked == plan.hash ? _thumb : null;
    final shown = _original || thumb == null ? project.sourcePath : thumb;
    return InkWell(
      borderRadius: BorderRadius.circular(BcRadius.md),
      onTap: () => context.push(Routes.editorWith(project: project.id)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Semantics(
              onLongPressHint: thumb == null ? null : l.projectsCompareHold,
              child: GestureDetector(
                key: ValueKey('projects.thumb.${project.id}'),
                onLongPressStart: thumb == null ? null : (_) => setState(() => _original = true),
                onLongPressEnd: (_) => setState(() => _original = false),
                onLongPressCancel: () => setState(() => _original = false),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(BcRadius.md),
                  child: AnimatedSwitcher(
                    duration: BcMotion.crossfade,
                    child: Image.file(
                      File(shown),
                      key: ValueKey(shown),
                      fit: BoxFit.cover,
                      width: double.infinity,
                      height: double.infinity,
                      cacheWidth: 360,
                      errorBuilder: (_, _, _) => ColoredBox(color: p.surface),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: BcSpace.xs),
          // 메뉴(복제·이름·삭제)는 … 버튼에만. 길게 누르기는 원본 보기 (ADR 0029 6).
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    Text(
                      saved ? l.projectsSaved : l.projectsUnsaved,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              IconButton(
                key: ValueKey('projects.more.${project.id}'),
                tooltip: l.projectsMoreTooltip,
                icon: const Icon(Icons.more_horiz),
                onPressed: () => unawaited(_menu(context, ref)),
              ),
            ],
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
