// 모든 화면을 열고 눌리는 것을 하나씩 다 눌러 본다. 빨간 오류 화면(ErrorWidget)·칸 넘침 줄무늬·
// 예외가 하나도 없어야 한다.
//
// Flutter 문서 기준 빨간 화면이 뜨는 길 (docs.flutter.dev/testing/common-errors):
//  - build 중 예외 → ErrorWidget (디버그 빨강, 출시판 회색)
//  - RenderFlex overflowed → 노랑·검정 줄무늬 + FlutterError
//  - 크기 없는 스크롤 안 스크롤(unbounded height), setState() after dispose,
//    Navigator 에 닫을 화면이 없을 때 pop, 같은 GlobalKey·Hero 태그 두 번
// 작은 폰(360×640)·큰 글씨(quality_gates.yaml font_scale_max_supported)까지 본다.
import 'dart:io';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/testing.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/account/account_service.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/widgets/photo_source.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_erase_page.dart';
import 'package:beautychange/features/ai/ai_history.dart';
import 'package:beautychange/features/batch/batch_maker.dart';
import 'package:beautychange/features/camera/video/video_stage.dart';
import 'package:beautychange/features/collage/collage_maker.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import 'face_fixture.dart';
import 'fake_ai_api.dart';
import 'fake_batch.dart';
import 'fake_collage.dart';
import 'fake_temp_files.dart';
import 'fake_video.dart';
import 'test_app.dart';

/// SSOT 의 최대 글자 크기 배율.
final double maxFontScale = () {
  final src = File('../../ssot/quality_gates.yaml').readAsStringSync();
  final m = RegExp(r'font_scale_max_supported:\s*([\d.]+)').firstMatch(src)!;
  return double.parse(m.group(1)!);
}();

typedef SweepDevice = ({String name, Size size, double text});

// 크기(논리 점) 출처: iosref.com/res (2026-12-21 확인). 폰은 세로 고정, 600dp 이상(태블릿·폴드 안쪽)은
// Android 16+(API 36)·iPadOS 26 이 방향 고정·창 크기 제한을 무시하므로 가로·세로 모두 본다
// (developer.android.com/develop/adaptive-apps/guides/app-orientation-aspect-ratio-resizability,
//  Apple TN3192). 구간은 Material 창 크기 600·840dp.
final List<SweepDevice> devices = [
  (name: '작은 폰·큰 글씨', size: const Size(360, 640), text: maxFontScale),
  (name: '작은 폰', size: const Size(360, 640), text: 1.0),
  (name: '아이폰 SE', size: const Size(375, 667), text: 1.0),
  (name: '큰 폰', size: const Size(440, 956), text: 1.0),
  (name: '아이패드 미니 세로', size: const Size(744, 1133), text: 1.0),
  (name: '아이패드 미니 가로', size: const Size(1133, 744), text: 1.0),
  (name: '아이패드 13 세로', size: const Size(1032, 1376), text: 1.0),
  (name: '아이패드 13 가로·큰 글씨', size: const Size(1376, 1032), text: maxFontScale),
];

Project _trashedProject() => Project(
  id: 'p-trash',
  name: '지운 작업 이름이 아주 길어서 줄을 넘칠 수도 있는 것',
  sourcePath: '/fake/p-trash.jpg',
  stack: EditStack.empty,
  createdAt: DateTime.utc(2026, 12),
  updatedAt: DateTime.utc(2026, 12),
);

Project _project() {
  final t = DateTime(2026, 12, 20);
  return Project(
    id: 'p1',
    sourcePath: '/fake/p1.jpg',
    stack: EditStack.empty,
    createdAt: t,
    updatedAt: t,
  );
}

final Map<String, Object> _aiPrefs = {'ai.consent.v1': true};

final List<AiHistoryEntry> _aiHistory = [
  AiHistoryEntry(
    jobId: 'j-done',
    template: 'studio_profile',
    createdAt: DateTime.utc(2026),
    paths: const ['/fake/a.png', '/fake/b.png'],
    status: 'done',
  ),
  AiHistoryEntry(
    jobId: 'j-fail',
    template: 'film_couple',
    createdAt: DateTime.utc(2026),
    status: 'failed',
  ),
];

/// live = 네이티브 엔진 없는 빌드(실시간 렌더러만, ADR 0016) 로 연다.
typedef SweepScreen = ({String name, String location, bool onboarding, bool live});

final List<SweepScreen> screens = [
  (name: '온보딩', location: Routes.onboarding, onboarding: true, live: false),
  (name: '홈', location: Routes.home, onboarding: false, live: false),
  (name: '템플릿', location: Routes.templates, onboarding: false, live: false),
  (name: '작업', location: Routes.projects, onboarding: false, live: false),
  (name: '휴지통', location: Routes.projectTrash, onboarding: false, live: false),
  (name: '이메일 로그인', location: Routes.emailLogin, onboarding: false, live: false),
  (name: '비밀번호 찾기', location: Routes.passwordReset, onboarding: false, live: false),
  (name: 'AI 탭', location: Routes.ai, onboarding: false, live: false),
  (name: 'AI 말로 고치기', location: Routes.aiTemplateWith('free_edit'), onboarding: false, live: false),
  (name: '내 정보', location: Routes.my, onboarding: false, live: false),
  // 한국어·어두운 화면: 문구 길이가 다른 언어와 어두운 색에서도 넘치지 않는지.
  (name: '내 정보 (한국어·어둡게)', location: Routes.my, onboarding: false, live: false),
  (name: '설정', location: Routes.settings, onboarding: false, live: false),
  (name: '계정 (로그인함)', location: Routes.account, onboarding: false, live: false),
  (name: '비밀번호 바꾸기 (로그인함)', location: Routes.passwordChange, onboarding: false, live: false),
  (name: '계정 삭제 (로그인함)', location: Routes.deleteAccount, onboarding: false, live: false),
  (name: '신고 내역', location: Routes.aiReports, onboarding: false, live: false),
  (name: '카메라', location: Routes.camera, onboarding: false, live: false),
  (name: '편집', location: Routes.editorWith(project: 'p1'), onboarding: false, live: false),
  (name: '결제', location: Routes.paywall, onboarding: false, live: false),
  (
    name: '콜라주',
    location: Routes.collageWith(['/fake/a.jpg', '/fake/b.jpg', '/fake/c.jpg']),
    onboarding: false,
    live: false,
  ),
  (
    name: '여러 장 보정',
    location: Routes.batchWith(['/fake/a.jpg', '/fake/b.jpg', '/fake/c.jpg']),
    onboarding: false,
    live: false,
  ),
  (name: '여러 장 보정 빈 화면', location: Routes.batch, onboarding: false, live: false),
  (name: '콜라주 빈 칸', location: Routes.collage, onboarding: false, live: false),
  (name: '증명사진', location: Routes.idPhoto, onboarding: false, live: false),
  (name: '영상 보정', location: Routes.video, onboarding: false, live: false),
  (
    name: '증명사진 얼굴 없음',
    location: Routes.idPhotoWith(spec: 'passport', source: '/fake/p.jpg'),
    onboarding: false,
    live: false,
  ),
  (
    name: 'AI 한 명',
    location: Routes.aiTemplateWith('studio_profile'),
    onboarding: false,
    live: false,
  ),
  (
    name: 'AI 증명사진 (고르기 단추)',
    location: Routes.aiTemplateWith('id_photo_studio', photo: '/fake/p.jpg', idSpec: 'profile'),
    onboarding: false,
    live: false,
  ),
  (name: 'AI 두 명', location: Routes.aiTemplateWith('film_couple'), onboarding: false, live: false),
  (name: 'AI 없는 템플릿', location: Routes.aiTemplateWith('nope'), onboarding: false, live: false),
  (name: 'AI 만드는 중', location: Routes.aiJobWith('j-run'), onboarding: false, live: false),
  (name: 'AI 실패', location: Routes.aiJobWith('j-fail'), onboarding: false, live: false),
  (name: 'AI 결과', location: Routes.aiResultWith('j-done'), onboarding: false, live: false),
  (name: 'AI 보관함', location: Routes.aiHistory, onboarding: false, live: false),
  (name: 'AI 지우기', location: Routes.aiEraseWith('/fake/p.jpg'), onboarding: false, live: false),
  (name: '홈 (엔진 없음)', location: Routes.home, onboarding: false, live: true),
  (name: '편집 (엔진 없음)', location: Routes.editorWith(project: 'p1'), onboarding: false, live: true),
  (
    name: '편집 조정 (엔진 없음)',
    location: Routes.editorWith(project: 'p1', category: ToolCategory.adjust),
    onboarding: false,
    live: true,
  ),
];

/// 반복 애니메이션이 있는 화면도 끝나게, 정해진 만큼만 흘린다.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (!tester.binding.hasScheduledFrame) break;
  }
}

/// 눌리는 것: 잉크 반응·제스처(onTap 있는 것)·스위치·체크박스.
Finder tappables() => find
    .byWidgetPredicate(
      (w) =>
          (w is InkWell && (w.onTap != null || w.onLongPress != null)) ||
          (w is GestureDetector && w.onTap != null) ||
          w is Switch ||
          w is Checkbox,
    )
    .hitTestable();

class SweepRun {
  new(this.tester, this.screen, this.device);

  final WidgetTester tester;
  final SweepScreen screen;
  final SweepDevice device;
  final List<String> problems = [];
  late TestApp app;
  TestApp? _before;

  Future<void> open() async {
    final ai = FakeAiApi(status: screen.location.contains('j-fail') ? 'failed' : 'running')
      ..mine = [
        for (final (i, s) in const ['open', 'reviewed', 'actioned', 'dismissed'].indexed)
          AiReportEntry(
            id: 'r$i',
            template: i.isEven ? 'studio_profile' : 'film_couple',
            reason: aiReportReasons[i],
            status: s,
            createdAt: DateTime.utc(2026, 12, 20 - i),
          ),
      ];
    final ko = screen.name.contains('한국어');
    final signedIn = screen.name.contains('로그인함');
    if (signedIn) ai.provider = 'apple';
    app = TestApp(
      // 나 탭 계정 줄·로그인 시트(두 방식)까지 누른다 (ADR 0026).
      login: FakeLogin(
        available: const [LoginProvider.apple, LoginProvider.google, LoginProvider.kakao],
      ),
      fullEngine: !screen.live,
      settings: AppSettings(
        onboardingDone: !screen.onboarding,
        birthYear: 1998,
        language: ko ? 'ko' : '',
        themeMode: ko ? AppThemeMode.dark : AppThemeMode.system,
      ),
      tempFiles: FakeTempFiles(12 * 1024 * 1024),
      // 지우기 화면이 띄울 사진 (세로 사진 — 붓 칸이 화면 높이에 맞춰지는지).
      extraOverrides: [
        systemVideoPickerProvider.overrideWithValue(() async => '/fake/a.mp4'),
        albumStageProvider.overrideWithValue(FakeVideoStage.new),
        videoRendererProvider.overrideWithValue(FakeVideoRenderer()),
        collageMakerProvider.overrideWithValue(FakeMaker()),
        batchMakerProvider.overrideWith(
          (ref) => FakeBatchMaker(ref, BatchScript()..faces['/fake/a.jpg'] = [testFace()]),
        ),
        aiErasePhotoLoaderProvider.overrideWithValue(
          (_) async => img.encodePng(img.Image(width: 30, height: 40)),
        ),
      ],
      projects: [_project()],
      trashed: [_trashedProject()],
      aiApi: ai,
      gallery: FakePhotoGallery(count: 12),
      sharer: FakeSharer(targets: const [ShareTarget.kakaotalk, ShareTarget.telegram]),
      permissions: FakePermissionGateway(
        states: {
          PermissionKind.camera: PermissionState.granted,
          PermissionKind.photosAdd: PermissionState.notRequired,
          PermissionKind.photosFull: PermissionState.granted,
        },
      ),
      extraPrefs: {..._aiPrefs, if (signedIn) AccountNotifier.cacheKey: 'apple'},
      history: _aiHistory,
    )..systemPickResult = '/fake/picked.jpg';
    await app.pump(tester);
    // 버튼마다 앱을 새로 연다 → 앞 앱이 구운 그림을 바로 버린다 (안 버리면 한 파일에 수 GB 쌓인다).
    _before?.container.dispose();
    _before = app;
    await tester.binding.setSurfaceSize(device.size);
    if (!screen.onboarding) app.router.go(screen.location);
    await settle(tester);
  }

  void check(String step) {
    if (find.byType(ErrorWidget).evaluate().isNotEmpty) problems.add('$step: 빨간 화면(ErrorWidget)');
  }
}

/// 기기를 [sweepParts] 조각으로 나눠 part 번째만 돌린다 (파일 하나에 다 두면 한 줄로 20분 넘게 돈다).
/// 시험 파일은 `test/screen_sweep_<n>_test.dart`.
const sweepParts = 4;

void sweep(int part) {
  for (final (i, device) in devices.indexed) {
    if (i % sweepParts != part) continue;
    for (final screen in screens) {
      testWidgets('${device.name} — ${screen.name}: 열고 모든 버튼을 눌러도 오류 화면이 없다', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = device.text;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final errors = <String>[];
        final original = FlutterError.onError;
        FlutterError.onError = (d) {
          final where = RegExp(r'lib/[\w/]+\.dart:\d+').firstMatch(d.toString())?.group(0);
          errors.add([d.exceptionAsString().split('\n').first, ?where].join(' @ '));
        };
        try {
          final run = SweepRun(tester, screen, device);
          await run.open();
          run.check('열기');
          final count = tappables().evaluate().length;
          for (var i = 0; i < count; i++) {
            await run.open();
            final targets = tappables().evaluate().toList();
            if (i >= targets.length) break;
            final label = targets[i].widget.runtimeType.toString();
            final before = errors.length;
            await tester.tap(tappables().at(i), warnIfMissed: false);
            await settle(tester);
            run.check('$i번째 $label 누름');
            // 열린 시트·화면을 닫는 것까지.
            final nav = tester.state<NavigatorState>(find.byType(Navigator).last);
            if (nav.canPop()) {
              nav.pop();
              await settle(tester);
              run.check('$i번째 뒤 닫기');
            }
            for (final e in errors.skip(before)) {
              run.problems.add('$i번째 $label 누름: $e');
            }
          }
          final all = <dynamic>{...run.problems, ...errors.map((e) => '전체: $e')}.toList();
          // 시험 실패 전에 원래 오류 처리기를 돌려놓아야 시험 틀이 결과를 제대로 낸다.
          FlutterError.onError = original;
          expect(all, isEmpty, reason: all.join('\n'));
        } finally {
          FlutterError.onError = original;
        }
      });
    }
  }
}
