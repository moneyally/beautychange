import 'dart:async';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/widgets/bc_top_bar.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_history_page.dart';
import 'package:beautychange/features/projects/project_repository.dart';
import 'package:beautychange/features/projects/projects_page.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// 나 → 작업 (TABS_SPEC): 프로젝트와 AI 보관함 두 칸. AI 가 없는 빌드면 프로젝트만 (빈 칸 금지).
/// 휴지통에 프로젝트가 있을 때만 제목 줄에 휴지통 아이콘 (빈 휴지통으로 가는 버튼 금지).
class WorksPage extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final ai = ref.watch(aiApiProvider) != null;
    final hasTrash = ref.watch(projectTrashProvider).value?.isNotEmpty ?? false;
    final actions = [
      if (hasTrash)
        IconButton(
          key: const ValueKey('works.trash'),
          tooltip: l.projectsTrashTitle,
          icon: const Icon(Icons.delete_outline),
          onPressed: () => unawaited(context.push(Routes.projectTrash)),
        ),
    ];
    if (!ai) {
      return Scaffold(
        appBar: BcTopBar(title: l.myWorks, actions: actions),
        body: const ProjectsView(),
      );
    }
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: BcTopBar(
          title: l.myWorks,
          actions: actions,
          bottom: TabBar(
            tabs: [
              Tab(child: Text(l.projectsTitle, maxLines: 1, overflow: TextOverflow.ellipsis)),
              Tab(child: Text(l.aiHistoryTitle, maxLines: 1, overflow: TextOverflow.ellipsis)),
            ],
          ),
        ),
        body: const TabBarView(children: [ProjectsView(), AiHistoryView()]),
      ),
    );
  }
}
