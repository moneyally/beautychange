import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_history_page.dart';
import 'package:beautychange/features/projects/projects_page.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// 나 → 작업 (TABS_SPEC): 프로젝트와 AI 보관함 두 칸. AI 가 없는 빌드면 프로젝트만 (빈 칸 금지).
class WorksPage extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final ai = ref.watch(aiApiProvider) != null;
    if (!ai) {
      return Scaffold(
        appBar: AppBar(title: Text(l.myWorks)),
        body: const ProjectsView(),
      );
    }
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(l.myWorks),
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
