import 'dart:async';

import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/features/ai/ai_history_page.dart';
import 'package:beautychange/features/ai/ai_job_page.dart';
import 'package:beautychange/features/ai/ai_result_page.dart';
import 'package:beautychange/features/ai/ai_template_page.dart';
import 'package:beautychange/features/camera/camera_page.dart';
import 'package:beautychange/features/editor/editor_page.dart';
import 'package:beautychange/features/home/home_page.dart';
import 'package:beautychange/features/my/account_delete_page.dart';
import 'package:beautychange/features/my/my_page.dart';
import 'package:beautychange/features/my/settings_page.dart';
import 'package:beautychange/features/onboarding/onboarding_page.dart';
import 'package:beautychange/features/paywall/paywall_page.dart';
import 'package:beautychange/features/projects/projects_page.dart';
import 'package:beautychange/features/templates/templates_page.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// 경로 이름. 화면 코드는 문자열 경로를 직접 쓰지 않고 이 상수를 쓴다.
abstract final class Routes {
  static const onboarding = '/onboarding';
  static const home = '/home';
  static const templates = '/templates';
  static const camera = '/camera';
  static const projects = '/projects';
  static const my = '/my';
  static const settings = '/my/settings';
  static const deleteAccount = '/my/settings/delete-account';
  static const editor = '/editor';
  static const paywall = '/paywall';
  static const aiTemplate = '/ai/template';
  static const aiJob = '/ai/job';
  static const aiResult = '/ai/result';
  static const aiHistory = '/ai/history';

  static String cameraWith({String? filterId}) => filterId == null
      ? camera
      : Uri(path: camera, queryParameters: {'filter': filterId}).toString();

  static String editorWith({String? source, String? project}) =>
      Uri(path: editor, queryParameters: {'src': ?source, 'project': ?project}).toString();

  static String aiTemplateWith(String id) =>
      Uri(path: aiTemplate, queryParameters: {'id': id}).toString();

  static String aiJobWith(String jobId) =>
      Uri(path: aiJob, queryParameters: {'id': jobId}).toString();

  static String aiResultWith(String jobId) =>
      Uri(path: aiResult, queryParameters: {'job': jobId}).toString();

  static String paywallFor(EvTrigger trigger) =>
      Uri(path: paywall, queryParameters: {'trigger': trigger.wire}).toString();
}

/// 화면 닫기. 밑에 화면이 있으면 돌아가고, 없으면(알림·링크로 바로 열린 경우) 홈으로.
/// `context.pop()`을 그냥 부르면 밑에 화면이 없을 때 GoError 가 난다.
extension SafePop on BuildContext {
  void popOrHome<T extends Object?>([T? result]) {
    if (canPop()) {
      pop(result);
    } else {
      go(Routes.home);
    }
  }
}

final routerProvider = Provider<GoRouter>((ref) {
  final onboardingDone = ValueNotifier(ref.read(appSettingsProvider).onboardingDone);
  ref
    ..listen(
      appSettingsProvider.select((s) => s.onboardingDone),
      (_, v) => onboardingDone.value = v,
    )
    ..onDispose(onboardingDone.dispose);

  final router = GoRouter(
    initialLocation: Routes.home,
    refreshListenable: onboardingDone,
    redirect: (context, state) {
      final atOnboarding = state.matchedLocation == Routes.onboarding;
      if (!onboardingDone.value) return atOnboarding ? null : Routes.onboarding;
      return atOnboarding ? Routes.home : null;
    },
    routes: [
      GoRoute(path: Routes.onboarding, builder: (_, _) => const OnboardingPage()),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => _TabShell(shell: shell),
        branches: [
          StatefulShellBranch(
            routes: [GoRoute(path: Routes.home, builder: (_, _) => const HomePage())],
          ),
          StatefulShellBranch(
            routes: [GoRoute(path: Routes.templates, builder: (_, _) => const TemplatesPage())],
          ),
          StatefulShellBranch(
            routes: [GoRoute(path: Routes.projects, builder: (_, _) => const ProjectsPage())],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.my,
                builder: (_, _) => const MyPage(),
                routes: [
                  GoRoute(
                    path: 'settings',
                    builder: (_, _) => const SettingsPage(),
                    routes: [
                      GoRoute(path: 'delete-account', builder: (_, _) => const AccountDeletePage()),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: Routes.camera,
        builder: (_, state) => CameraPage(initialFilterId: state.uri.queryParameters['filter']),
      ),
      GoRoute(
        path: Routes.editor,
        builder: (_, state) => EditorPage(
          sourcePath: state.uri.queryParameters['src'],
          projectId: state.uri.queryParameters['project'],
        ),
      ),
      GoRoute(
        path: Routes.aiTemplate,
        builder: (_, state) => AiTemplatePage(templateId: state.uri.queryParameters['id'] ?? ''),
      ),
      GoRoute(
        path: Routes.aiJob,
        builder: (_, state) => AiJobPage(jobId: state.uri.queryParameters['id'] ?? ''),
      ),
      GoRoute(
        path: Routes.aiResult,
        builder: (_, state) => AiResultPage(jobId: state.uri.queryParameters['job'] ?? ''),
      ),
      GoRoute(path: Routes.aiHistory, builder: (_, _) => const AiHistoryPage()),
      GoRoute(
        path: Routes.paywall,
        pageBuilder: (_, state) => MaterialPage(
          fullscreenDialog: true,
          child: PaywallPage(
            trigger: EvTrigger.values.firstWhere(
              (t) => t.wire == state.uri.queryParameters['trigger'],
              orElse: () => EvTrigger.settings,
            ),
          ),
        ),
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});

/// 하단 탭 5개. 카메라는 탭 안이 아니라 전체 화면으로 연다 (설계서 2장).
class _TabShell extends StatelessWidget {
  const new({required this.shell});

  final StatefulNavigationShell shell;

  static const _cameraSlot = 2;

  int get _selected =>
      shell.currentIndex >= _cameraSlot ? shell.currentIndex + 1 : shell.currentIndex;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Scaffold(
      body: shell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selected,
        onDestinationSelected: (i) {
          if (i == _cameraSlot) {
            unawaited(context.push(Routes.camera));
            return;
          }
          final branch = i > _cameraSlot ? i - 1 : i;
          shell.goBranch(branch, initialLocation: branch == shell.currentIndex);
        },
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.home_outlined),
            selectedIcon: const Icon(Icons.home),
            label: l.tabHome,
          ),
          NavigationDestination(
            icon: const Icon(Icons.auto_awesome_mosaic_outlined),
            selectedIcon: const Icon(Icons.auto_awesome_mosaic),
            label: l.tabTemplates,
          ),
          NavigationDestination(icon: const Icon(Icons.photo_camera_outlined), label: l.tabCamera),
          NavigationDestination(
            icon: const Icon(Icons.collections_outlined),
            selectedIcon: const Icon(Icons.collections),
            label: l.tabProjects,
          ),
          NavigationDestination(
            icon: const Icon(Icons.person_outline),
            selectedIcon: const Icon(Icons.person),
            label: l.tabMy,
          ),
        ],
      ),
    );
  }
}
