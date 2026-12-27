import 'dart:async';
import 'dart:convert';

import 'package:beautychange/app/app_data.dart';
import 'package:beautychange/app/tab_bar.dart';
import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/design/page_width.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/widgets/bc_sheet.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_erase_page.dart';
import 'package:beautychange/features/ai/ai_history_page.dart';
import 'package:beautychange/features/ai/ai_job_page.dart';
import 'package:beautychange/features/ai/ai_result_page.dart';
import 'package:beautychange/features/ai/ai_tab_page.dart';
import 'package:beautychange/features/ai/ai_template_page.dart';
import 'package:beautychange/features/batch/batch_page.dart';
import 'package:beautychange/features/camera/camera_page.dart';
import 'package:beautychange/features/collage/collage_page.dart';
import 'package:beautychange/features/editor/editor_page.dart';
import 'package:beautychange/features/home/home_page.dart';
import 'package:beautychange/features/id_photo/id_photo_edit_page.dart';
import 'package:beautychange/features/id_photo/id_photo_page.dart';
import 'package:beautychange/features/my/account_delete_page.dart';
import 'package:beautychange/features/my/account_page.dart';
import 'package:beautychange/features/my/email_login_page.dart';
import 'package:beautychange/features/my/my_page.dart';
import 'package:beautychange/features/my/password_change_page.dart';
import 'package:beautychange/features/my/password_reset_page.dart';
import 'package:beautychange/features/my/reports_page.dart';
import 'package:beautychange/features/my/settings_page.dart';
import 'package:beautychange/features/my/works_page.dart';
import 'package:beautychange/features/onboarding/onboarding_page.dart';
import 'package:beautychange/features/paywall/paywall_page.dart';
import 'package:beautychange/features/projects/project_trash_page.dart';
import 'package:beautychange/features/sticker/sticker_page.dart';
import 'package:beautychange/features/templates/templates_page.dart';
import 'package:beautychange/features/video/video_page.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// 경로 이름. 화면 코드는 문자열 경로를 직접 쓰지 않고 이 상수를 쓴다.
abstract final class Routes {
  static const onboarding = '/onboarding';
  static const home = '/home';
  static const templates = '/templates';
  static const camera = '/camera';
  static const ai = '/ai';
  static const my = '/my';

  /// 나 → 작업 (프로젝트 · AI 보관함). 예전 '프로젝트' 탭.
  static const projects = '/my/works';
  static const projectTrash = '/my/works/trash';
  static const settings = '/my/settings';
  static const aiReports = '/my/reports';
  static const account = '/my/account';
  static const deleteAccount = '/my/account/delete';
  static const passwordChange = '/my/account/password';
  static const emailLogin = '/my/login';
  static const passwordReset = '/my/login/reset';
  static const editor = '/editor';
  static const paywall = '/paywall';
  static const collage = '/collage';
  static const batch = '/batch';
  static const idPhoto = '/id-photo';
  static const idPhotoEdit = '/id-photo/edit';
  static const aiTemplate = '/ai/template';
  static const aiJob = '/ai/job';
  static const aiResult = '/ai/result';
  static const aiHistory = '/ai/history';
  static const aiErase = '/ai/erase';
  static const sticker = '/sticker';
  static const video = '/video';

  /// 비밀번호 찾기 (이메일 화면에 적어 둔 주소를 그대로 넘긴다).
  static String passwordResetWith({String email = ''}) => email.isEmpty
      ? passwordReset
      : Uri(path: passwordReset, queryParameters: {'email': email}).toString();

  /// [faceEffects] = 카메라가 켜지면 얼굴 효과 판을 펼친다 (홈 배너).
  static String cameraWith({String? filterId, bool faceEffects = false}) {
    final query = {'filter': ?filterId, if (faceEffects) 'effects': '1'};
    return query.isEmpty ? camera : Uri(path: camera, queryParameters: query).toString();
  }

  /// [category] 를 주면 편집기가 그 도구 묶음을 펼친 채 열린다 (홈 도구 칸).
  /// [rotateTurns] 는 카메라에서 돌려 찍은 사진(90° 단위 횟수) — 새 프로젝트에 회전 한 줄로 들어간다.
  /// [filterId] 는 새 사진에 그 필터를 한 줄 넣고 시작한다 (템플릿 탭 '내 사진에 입히기'·카메라 원본).
  /// [filterAmount] 는 그 세기 (0~100, 카메라에서 맞춘 세기). 없으면 필터의 후면 기본 세기.
  /// [open] 은 열자마자 펼칠 도구 id (찍은 뒤 화면의 글자·스티커·그리기).
  /// [ops] 는 필터와 같이 거는 나머지 도구 값 (카메라 묶음, ADR 0045).
  static String editorWith({
    String? source,
    String? project,
    ToolCategory? category,
    int rotateTurns = 0,
    String? filterId,
    int? filterAmount,
    Map<String, Map<String, Object>> ops = const {},
    String? open,
  }) => Uri(
    path: editor,
    queryParameters: {
      'src': ?source,
      'project': ?project,
      'tool': ?category?.name,
      if (rotateTurns % 4 != 0) 'rot': '${rotateTurns % 4}',
      'filter': ?filterId,
      if (filterId != null && filterAmount != null) 'amount': '$filterAmount',
      if (ops.isNotEmpty) 'ops': jsonEncode(ops),
      'open': ?open,
    },
  ).toString();

  /// 콜라주. [photos] = 고른 순서대로 (없으면 빈 칸으로 열린다).
  /// [layout] = 처음 틀 (네컷 찍기).
  static String collageWith(List<String> photos, {String? layout}) => photos.isEmpty
      ? collage
      : Uri(path: collage, queryParameters: {'p': photos, 'l': ?layout}).toString();

  /// 여러 장 보정. [photos] = 고른 순서대로.
  static String batchWith(List<String> photos) =>
      photos.isEmpty ? batch : Uri(path: batch, queryParameters: {'p': photos}).toString();

  /// [fromAi] = AI 가 만든 사진 → 고른 배경을 그대로 두고, 또 만들자고 권하지 않는다.
  static String idPhotoWith({required String spec, required String source, bool fromAi = false}) =>
      Uri(
        path: idPhotoEdit,
        queryParameters: {'spec': spec, 'src': source, if (fromAi) 'ai': '1'},
      ).toString();

  /// [photo] = 첫 칸에 미리 넣을 사진. [idSpec] = 결과를 맞출 증명사진 규격 (결과 화면까지 따라간다).
  static String aiTemplateWith(String id, {String? photo, String? idSpec}) => Uri(
    path: aiTemplate,
    queryParameters: {'id': id, 'photo': ?photo, 'spec': ?idSpec},
  ).toString();

  /// 지우기 붓 화면. [photo] = 기기 안 사진 경로.
  static String stickerWith(String photo) =>
      Uri(path: sticker, queryParameters: {'photo': photo}).toString();

  static String aiEraseWith(String photo) =>
      Uri(path: aiErase, queryParameters: {'photo': photo}).toString();

  /// [fromHistory] = 보관함에서 열었음 → 실패했을 때 [다시 만들기]가 뒤(보관함)가 아니라 그 템플릿으로 간다.
  static String aiJobWith(String jobId, {bool fromHistory = false, String? idSpec}) => Uri(
    path: aiJob,
    queryParameters: {'id': jobId, if (fromHistory) 'from': 'history', 'spec': ?idSpec},
  ).toString();

  static String aiResultWith(String jobId, {String? idSpec}) =>
      Uri(path: aiResult, queryParameters: {'job': jobId, 'spec': ?idSpec}).toString();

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

  final ai = ref.read(aiApiProvider) != null;
  final router = GoRouter(
    initialLocation: Routes.home,
    refreshListenable: onboardingDone,
    redirect: (context, state) {
      final atOnboarding = state.matchedLocation == Routes.onboarding;
      if (!onboardingDone.value) return atOnboarding ? null : Routes.onboarding;
      return atOnboarding ? Routes.home : null;
    },
    routes: [
      GoRoute(
        path: Routes.onboarding,
        builder: (_, _) => const PageWidth(dark: true, child: OnboardingPage()),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => PageWidth(
          child: _TabShell(shell: shell, ai: ai),
        ),
        branches: [
          StatefulShellBranch(
            routes: [GoRoute(path: Routes.home, builder: (_, _) => const HomePage())],
          ),
          StatefulShellBranch(
            routes: [GoRoute(path: Routes.templates, builder: (_, _) => const TemplatesPage())],
          ),
          // AI 탭은 서버가 있는 빌드에서만 (빈 탭 금지).
          if (ai)
            StatefulShellBranch(
              routes: [GoRoute(path: Routes.ai, builder: (_, _) => const AiTabPage())],
            ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.my,
                builder: (_, _) => const MyPage(),
                routes: [
                  GoRoute(
                    path: 'works',
                    builder: (_, _) => const WorksPage(),
                    routes: [GoRoute(path: 'trash', builder: (_, _) => const ProjectTrashPage())],
                  ),
                  GoRoute(path: 'reports', builder: (_, _) => const AiReportsPage()),
                  GoRoute(path: 'settings', builder: (_, _) => const SettingsPage()),
                  GoRoute(
                    path: 'login',
                    builder: (_, _) => const EmailLoginPage(),
                    routes: [
                      GoRoute(
                        path: 'reset',
                        builder: (_, state) => PasswordResetPage(
                          initialEmail: state.uri.queryParameters['email'] ?? '',
                        ),
                      ),
                    ],
                  ),
                  GoRoute(
                    path: 'account',
                    builder: (_, _) => const AccountPage(),
                    routes: [
                      GoRoute(path: 'delete', builder: (_, _) => const AccountDeletePage()),
                      GoRoute(path: 'password', builder: (_, _) => const PasswordChangePage()),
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
        builder: (_, state) => CameraPage(
          initialFilterId: state.uri.queryParameters['filter'],
          openFaceEffects: state.uri.queryParameters['effects'] == '1',
        ),
      ),
      GoRoute(
        path: Routes.editor,
        builder: (_, state) => EditorPage(
          sourcePath: state.uri.queryParameters['src'],
          projectId: state.uri.queryParameters['project'],
          category: ToolCategory.values.asNameMap()[state.uri.queryParameters['tool']],
          rotateTurns: int.tryParse(state.uri.queryParameters['rot'] ?? '') ?? 0,
          filterId: state.uri.queryParameters['filter'],
          filterAmount: int.tryParse(state.uri.queryParameters['amount'] ?? ''),
          opsJson: state.uri.queryParameters['ops'],
          openTool: state.uri.queryParameters['open'],
        ),
      ),
      GoRoute(
        path: Routes.collage,
        builder: (_, state) => PageWidth(
          child: CollagePage(
            key: ValueKey(state.uri.toString()),
            photos: state.uri.queryParametersAll['p'] ?? const [],
            layout: state.uri.queryParameters['l'],
          ),
        ),
      ),
      GoRoute(
        path: Routes.batch,
        builder: (_, state) => PageWidth(
          child: BatchPage(
            key: ValueKey(state.uri.toString()),
            photos: state.uri.queryParametersAll['p'] ?? const [],
          ),
        ),
      ),
      GoRoute(
        path: Routes.idPhoto,
        builder: (_, _) => const PageWidth(child: IdPhotoPage()),
        routes: [
          GoRoute(
            path: 'edit',
            builder: (_, state) => PageWidth(
              child: IdPhotoEditPage(
                // pageKey 는 경로만 본다 → 용도·사진이 바뀌어도 앞 화면이 남는다 (흉내 폰에서 여권 대신 이력서가 보였다).
                key: ValueKey(state.uri.toString()),
                specId: state.uri.queryParameters['spec'] ?? '',
                sourcePath: state.uri.queryParameters['src'] ?? '',
                fromAi: state.uri.queryParameters['ai'] == '1',
              ),
            ),
          ),
        ],
      ),
      GoRoute(
        path: Routes.aiTemplate,
        // 표지 카드를 누르면 화면이 커지며 스며든다 (설계서 0장 화면 전환).
        // 아이폰은 기기 전환 그대로 — 직접 만든 전환은 왼쪽 끝 밀기가 안 된다.
        pageBuilder: (context, state) => _zoomPage(
          context,
          state,
          PageWidth(
            child: AiTemplatePage(
              key: ValueKey(state.uri.toString()),
              templateId: state.uri.queryParameters['id'] ?? '',
              photo: state.uri.queryParameters['photo'],
              idSpec: state.uri.queryParameters['spec'],
            ),
          ),
        ),
      ),
      GoRoute(
        path: Routes.aiJob,
        builder: (_, state) => PageWidth(
          child: AiJobPage(
            jobId: state.uri.queryParameters['id'] ?? '',
            fromHistory: state.uri.queryParameters['from'] == 'history',
            idSpec: state.uri.queryParameters['spec'],
          ),
        ),
      ),
      GoRoute(
        path: Routes.aiResult,
        builder: (_, state) => PageWidth(
          child: AiResultPage(
            jobId: state.uri.queryParameters['job'] ?? '',
            idSpec: state.uri.queryParameters['spec'],
          ),
        ),
      ),
      GoRoute(
        path: Routes.sticker,
        builder: (_, state) =>
            PageWidth(child: StickerPage(photoPath: state.uri.queryParameters['photo'] ?? '')),
      ),
      GoRoute(path: Routes.video, builder: (_, _) => const VideoPage()),
      GoRoute(
        path: Routes.aiErase,
        builder: (_, state) =>
            PageWidth(child: AiErasePage(photoPath: state.uri.queryParameters['photo'] ?? '')),
      ),
      GoRoute(
        path: Routes.aiHistory,
        builder: (_, _) => const PageWidth(child: AiHistoryPage()),
      ),
      GoRoute(
        path: Routes.paywall,
        builder: (_, state) => PageWidth(
          dark: true,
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

/// 누른 카드가 커지며 열리는 화면 (안드로이드). 아이폰은 기기 전환 그대로라 왼쪽 끝 밀기가 된다.
Page<void> _zoomPage(BuildContext context, GoRouterState state, Widget child) =>
    Theme.of(context).platform == TargetPlatform.iOS
    ? MaterialPage(key: state.pageKey, child: child)
    : CustomTransitionPage(
        key: state.pageKey,
        transitionDuration: BcMotion.sheet,
        reverseTransitionDuration: BcMotion.baseValue,
        child: child,
        transitionsBuilder: (context, a, _, child) {
          if (MediaQuery.disableAnimationsOf(context)) return child;
          final curved = CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
          return FadeTransition(
            opacity: curved,
            child: ScaleTransition(
              scale: Tween<double>(begin: _zoomFrom, end: 1).animate(curved),
              child: child,
            ),
          );
        },
      );

/// 템플릿 화면이 열릴 때 시작 크기.
const _zoomFrom = 0.94;

/// 아래 탭 4칸 [홈][템플릿][AI][나] (TABS_SPEC, 오너 2026-12-21). AI 가 없는 빌드면 3칸.
/// 한가운데 셔터는 탭이 아니라 카메라를 전체 화면으로 연다 (오너 2026-12-25: 카메라가 주인공). 편집한 사진은 나 → 내가 만든 사진.
/// 탭은 아이콘만, 고른 탭은 회색 알약 (오너 2026-12-25 '심플하게', ADR 0060 — 예전 글자 탭을 바꿨다).
class _TabShell extends ConsumerStatefulWidget {
  const new({required this.shell, required this.ai});

  final StatefulNavigationShell shell;
  final bool ai;

  @override
  ConsumerState<_TabShell> createState() => _TabShellState();
}

class _TabShellState extends ConsumerState<_TabShell> {
  @override
  void initState() {
    super.initState();
    if (!ref.read(dataResetProvider)) return;
    // 목록이 깨져 새로 시작했다 → 왜 비었는지 한 번 알린다.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final l = AppLocalizations.of(context);
      unawaited(
        showBcSheet(context, title: l.dataResetTitle, body: l.dataResetBody, primary: l.commonDone),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final shell = widget.shell;
    final ai = widget.ai;
    final l = AppLocalizations.of(context);
    // 글자판이 올라와 있으면 탭은 숨긴다 (입력창이 글자판 바로 위에 붙게).
    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Scaffold(
      // 내용이 떠 있는 탭 알약 밑으로 지나간다. 탭 화면들은 MediaQuery 아래 여백만큼 비워 둔다.
      extendBody: true,
      body: shell,
      bottomNavigationBar: typing
          ? null
          : _Covered(
              covered: ref.watch(tabCoveredProvider),
              child: BcTabBar(
                tabs: [
                  (label: l.tabHome, icon: Icons.home_outlined, selectedIcon: Icons.home_rounded),
                  (
                    label: l.tabTemplates,
                    icon: Icons.grid_view_outlined,
                    selectedIcon: Icons.grid_view_rounded,
                  ),
                  if (ai)
                    (
                      label: l.tabAi,
                      icon: Icons.auto_awesome_outlined,
                      selectedIcon: Icons.auto_awesome,
                    ),
                  (
                    label: l.tabMy,
                    icon: Icons.person_outline_rounded,
                    selectedIcon: Icons.person_rounded,
                  ),
                ],
                selected: shell.currentIndex,
                // 같은 탭을 다시 누르면 그 탭의 처음 화면으로.
                onTap: (i) => shell.goBranch(i, initialLocation: i == shell.currentIndex),
                shutterLabel: l.homeShutter,
                onShutter: () => context.push(Routes.camera),
              ),
            ),
    );
  }
}

/// 서랍이 열리면 알약은 흐려지며 손이 닿지 않는다. 자리는 그대로 (탭 화면 아래 여백이 출렁이지 않게).
class _Covered extends StatelessWidget {
  const new({required this.covered, required this.child});

  final bool covered;
  final Widget child;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: covered,
    child: ExcludeSemantics(
      excluding: covered,
      child: AnimatedOpacity(
        opacity: covered ? 0 : 1,
        duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : BcMotion.fast,
        child: child,
      ),
    ),
  );
}
