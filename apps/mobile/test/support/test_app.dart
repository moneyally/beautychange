import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/testing.dart';
import 'package:beautychange/app/app.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/account/account_service.dart';
import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/billing/billing_service.dart';
import 'package:beautychange/core/billing/entitlements_notifier.dart';
import 'package:beautychange/core/billing/products.g.dart';
import 'package:beautychange/core/config/remote_config_store.dart';
import 'package:beautychange/core/db/app_database.dart';
import 'package:beautychange/core/device/device_tier.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/storage/app_dirs.dart';
import 'package:beautychange/core/storage/temp_files.dart';
import 'package:beautychange/core/widgets/photo_source.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_history.dart';
import 'package:beautychange/features/ai/prompt_paste.dart';
import 'package:beautychange/features/editor/face_parts.dart';
import 'package:beautychange/features/editor/live/face_locator.dart';
import 'package:beautychange/features/home/launch_film.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:beautychange/features/projects/project_repository.dart';
import 'package:beautychange/features/projects/project_thumbs.dart';
import 'package:beautychange/features/templates/template_shelf.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:drift/drift.dart' show DatabaseConnection, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 테스트는 영어 기기로 돈다. 기대 문구는 ARB 에서 꺼내 쓴다 (문구를 테스트에 복사하지 않는다).
final AppLocalizations en = lookupAppLocalizations(const Locale('en'));

class RecordingSink implements AnalyticsSink {
  final List<(String, Map<String, Object>)> events = [];

  @override
  void track(String event, Map<String, Object> props) => events.add((event, props));

  List<Map<String, Object>> named(String event) => [
    for (final e in events)
      if (e.$1 == event) e.$2,
  ];
}

/// 가짜 OS 로그인 창. [results] 에 방식마다 돌려줄 값 (null = 사용자가 닫음, 'fail' = 오류).
class FakeLogin implements LoginProviders {
  new({this.available = const [], Map<LoginProvider, String?>? results})
    : results =
          results ??
          {
            LoginProvider.apple: 'apple-code',
            LoginProvider.google: 'google-token',
            LoginProvider.kakao: 'kakao-token',
          };

  @override
  final List<LoginProvider> available;
  final Map<LoginProvider, String?> results;
  final List<LoginProvider> asked = [];
  int signOuts = 0;
  int disconnects = 0;
  Set<LoginProvider> unlinked = {};

  @override
  Future<String?> credential(LoginProvider provider) async {
    asked.add(provider);
    final r = results[provider];
    if (r == 'fail') throw const LoginFailed('test');
    return r;
  }

  @override
  Future<void> signOut() async => signOuts++;

  @override
  Future<void> disconnect(Set<LoginProvider> linked) async {
    disconnects++;
    unlinked = linked;
  }
}

class FakeBilling implements BillingService {
  new({
    this.purchaseResult,
    this.trialEligible = true,
    this.sellCredits = false,
    this.sellLifetime = false,
  });

  final PurchaseOutcome? purchaseResult;

  /// false 면 이미 체험을 쓴 사용자 (스토어가 체험을 주지 않는다).
  final bool trialEligible;
  final List<String> purchased = [];
  int restores = 0;

  /// true 면 크레딧 묶음도 판다 (ADR 0025).
  final bool sellCredits;

  /// 평생 상품(원격 설정 show_lifetime 으로 보이는 것)도 판다.
  final bool sellLifetime;

  /// [identify] 로 묶은 사용자 id 들. [identifyOk] 가 false 면 못 묶음.
  final List<String> identified = [];
  bool identifyOk = true;

  @override
  Future<bool> identify(String userId) async {
    identified.add(userId);
    if (identifyOk) now = accounts[userId] ?? now;
    return identifyOk;
  }

  /// 결제 사용자마다 이미 가진 권한 (다른 기기에서 산 계정).
  final Map<String, Entitlements> accounts = {};

  /// 지금 결제 사용자의 권한.
  Entitlements now = Entitlements.free;

  @override
  Future<bool> isIdentified() async => identified.isNotEmpty && identifyOk;

  /// 스토어가 알려 주는 새 권한.
  final updates = StreamController<Entitlements>.broadcast();

  @override
  Stream<Entitlements> get changes => updates.stream;

  /// [reset] 을 부른 횟수 (로그아웃·계정 삭제).
  int resets = 0;

  @override
  Future<void> reset() async {
    resets++;
    now = Entitlements.free;
  }

  @override
  Future<Entitlements> current() async => now;

  @override
  Future<List<StoreOffer>> offers() async => [
    for (final p in builtInProducts)
      if (p.entitlement == entitlementPro && (p.remoteFlag == null || sellLifetime))
        StoreOffer(
          product: p,
          priceString: switch (p.period) {
            'P1W' => r'$2.99',
            'P1M' => r'$6.99',
            _ => r'$29.99',
          },
          perMonthString: p.period == 'P1Y' ? r'$2.49' : null,
          trial: trialEligible ? p.trial : null,
        ),
    // 스토어는 순서를 약속하지 않는다 — 큰 묶음부터 줘서 앱이 정렬하는지 본다.
    if (sellCredits)
      for (final p in builtInProducts.reversed)
        if (p.credits > 0)
          StoreOffer(product: p, priceString: p.credits == 10 ? r'$2.99' : r'$9.99'),
  ];

  @override
  Future<PurchaseOutcome> purchase(StoreOffer offer) async {
    purchased.add(offer.product.id);
    return purchaseResult ?? const Purchased(Entitlements(isPro: true));
  }

  @override
  Future<Entitlements> restore() async {
    restores++;
    return Entitlements.free;
  }

  int manages = 0;
  RefundOutcome refundResult = RefundOutcome.requested;
  int refunds = 0;

  @override
  Future<bool> manageSubscriptions() async {
    manages++;
    return true;
  }

  @override
  Future<RefundOutcome> requestRefund() async {
    refunds++;
    return refundResult;
  }
}

/// 파일을 쓰지 않는 앱 폴더. 위젯 테스트의 가짜 시계 안에서는 실제 파일 입출력이 끝나지 않는다.
class FakeAppDirs extends AppDirs {
  /// 앱 폴더는 임시 폴더 아래 (AI 결과처럼 진짜로 파일을 쓰는 길이 있다). 쓸 때만 생긴다.
  new() : super(Directory('${Directory.systemTemp.path}/bc_test_$pid'));

  @override
  Future<Directory> get exports async => Directory('/fake/exports');

  @override
  Future<Directory> get sources async => Directory('/fake/sources');

  @override
  Future<Directory> get thumbs async => Directory('/fake/thumbs');

  @override
  Future<String> adoptSource(String path, {required String id}) async => path;

  /// 보관함에 넣을 원본으로 부탁받은 것 (경로, 위치 남기기).
  final List<(String, bool)> originals = [];
  final List<String> discarded = [];

  /// true 면 위치가 남았는지 알 수 없는 사진인 셈 친다.
  bool unreadable = false;

  /// 위치를 지워야 하면 지운 복사본 자리를 돌려준다 (파일은 쓰지 않는다 — 실제 동작은 photo_exif_test).
  @override
  Future<({String path, bool temp})?> originalForLibrary(
    String source, {
    required bool keepLocation,
  }) async {
    originals.add((source, keepLocation));
    if (unreadable && !keepLocation) return null;
    return keepLocation ? (path: source, temp: false) : (path: '$source.nogps', temp: true);
  }

  @override
  Future<void> discard(String path) async => discarded.add(path);
}

/// 가짜 작업 카드 썸네일: 부탁받은 계획을 적어 두고, [paths] 에 있는 프로젝트만 그 그림을 돌려준다.
class FakeProjectThumbs extends ProjectThumbs {
  new({this.paths = const {}})
    : super(engine: FakeRenderEngine(), dir: () async => Directory('/fake/thumbs'));

  final Map<String, String> paths;
  final List<(String, String)> asked = [];

  @override
  String? cached(String projectId, RenderPlan plan) => null;

  @override
  Future<String?> of(Project p, RenderPlan plan) async {
    if (plan.steps.isEmpty) return null;
    asked.add((p.id, plan.hash));
    return paths[p.id];
  }
}

class NoFaceParts implements FacePartsFinder {
  const new();

  @override
  Future<PartsGrid?> find(ui.Image upright, Rect box) async => null;
}

/// 가짜 엔진·저장소를 끼운 앱 한 벌.
class TestApp {
  new({
    this._settings = const AppSettings(onboardingDone: true, birthYear: 1998),
    FakePermissionGateway? permissions,
    FakeCameraEngine? camera,
    this.cameraEngine,
    FakeRenderEngine? render,
    this.fullEngine = true,
    FakeMediaLibrary? media,
    FakePhotoGallery? gallery,
    FakeBilling? billing,
    FakeSharer? sharer,
    this.aiApi,
    this.tempFiles,
    this.extraOverrides = const [],
    this.clipboardImage,
    this.extraPrefs = const {},
    this.launchFilm = false,
    this.faceLocator = const NoFaceLocator(),
    this.facePartsFinder = const NoFaceParts(),
    FakeLogin? login,
    FakeDeviceInfo? device,
    this._projects = const [],
    this._trashed = const [],
    this.history = const [],
    FakeProjectThumbs? thumbs,
  }) : thumbs = thumbs ?? FakeProjectThumbs(),
       permissions =
           permissions ??
           FakePermissionGateway(
             states: {
               PermissionKind.camera: PermissionState.granted,
               PermissionKind.photosAdd: PermissionState.notRequired,
             },
           ),
       camera = camera ?? FakeCameraEngine(),
       render = render ?? FakeRenderEngine(unsupported: !fullEngine),
       media = media ?? FakeMediaLibrary(),
       gallery = gallery ?? FakePhotoGallery(),
       billing = billing ?? FakeBilling(),
       login = login ?? FakeLogin(),
       sharer = sharer ?? FakeSharer(),
       device = device ?? FakeDeviceInfo(),
       db = _memoryDb() {
    repo = ProjectRepository(db, () async => Directory('/fake/sources'));
  }

  /// 시험마다 따로 쓰는 메모리 DB. 한 시험 안에서 앱을 여러 벌 열 수 있어(화면 전수 점검)
  /// drift 의 '같은 DB 클래스를 여러 번 만듦' 경고를 끈다 — 실행기가 서로 달라 겹치지 않는다.
  static AppDatabase _memoryDb() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    return AppDatabase(
      DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true),
    );
  }

  final List<Project> _projects;

  /// 작업 카드 썸네일 (기본 = 그리지 못함 → 카드는 원본).
  final FakeProjectThumbs thumbs;

  /// 휴지통에 든 프로젝트.
  final List<Project> _trashed;

  /// 처음부터 보관함에 있을 AI 결과.
  final List<AiHistoryEntry> history;

  /// 앱 안 DB (메모리). 시험마다 새로.
  final AppDatabase db;

  final AppSettings _settings;

  /// 앱 폴더 (파일은 쓰지 않음). 보관함에 넣을 원본 부탁을 적어 둔다.
  final FakeAppDirs dirs = FakeAppDirs();
  final FakePermissionGateway permissions;
  final FakeCameraEngine camera;

  /// 넣으면 [camera] 대신 이 엔진 (실시간 카메라 엔진 시험, ADR 0023).
  final CameraEngine? cameraEngine;
  final FakeRenderEngine render;

  /// false = 네이티브 엔진 없는 빌드 (ADR 0016).
  final bool fullEngine;
  final FakeMediaLibrary media;
  final FakePhotoGallery gallery;
  final FakeSharer sharer;

  /// 넣으면 AI 기능이 보인다 (서버 주소가 있는 빌드처럼).
  final AiApi? aiApi;

  /// 넣으면 나 탭 '임시 파일 지우기'가 이것을 쓴다 (기본 = 폴더 없음 → 지울 것 없음).
  final TempFiles? tempFiles;

  /// 화면 하나만 쓰는 대체 주입 (지우기 사진 읽기 등).
  final List<Override> extraOverrides;

  /// 클립보드에 복사해 둔 사진 (기본 = 없음). 시험 기계엔 클립보드 플러그인이 없어서 늘 가짜로 둔다.
  final Future<Uint8List?> Function()? clipboardImage;

  /// 출시 기념 필름 창 (기본 = 안 뜸 — 홈을 여는 시험을 가리지 않게).
  final bool launchFilm;

  /// 얼굴 찾기 (기본 = 얼굴 없음 → 얼굴형 도구 숨음). 얼굴형 시험은 가짜 얼굴을 넣는다.
  final FaceLocator faceLocator;

  /// 머리카락·살 나누기 모델 (기본 = 없음: 시험에서 진짜 모델을 안 돌린다).
  final FacePartsFinder facePartsFinder;

  /// 기기 정보 (기본 = 성능 등급 34 안드로이드 → q3).
  final FakeDeviceInfo device;

  /// 기기 설정에 미리 넣어 둘 값 (앱 설정 말고).
  final Map<String, Object> extraPrefs;

  /// 시스템 사진 선택기를 연 횟수와 돌려줄 경로.
  int systemPicks = 0;
  String? systemPickResult;

  /// 여러 장 고르기에서 돌려줄 경로 (없으면 [systemPickResult] 한 장)와 그때 받은 상한.
  List<String>? systemPicksResult;
  int? systemPickMax;
  final FakeBilling billing;

  /// 이 기기의 로그인 방식 (기본 = 없음 → 나 탭 계정 줄이 숨음).
  final FakeLogin login;
  late final ProjectRepository repo;
  final RecordingSink analytics = RecordingSink();
  late final ProviderContainer container;

  GoRouter get router => container.read(routerProvider);

  Future<void> pump(WidgetTester tester, {String? location}) async {
    SharedPreferences.setMockInitialValues({'app_settings.v1': _encode(_settings), ...extraPrefs});
    final prefs = await SharedPreferences.getInstance();
    addTearDown(db.close);
    for (final p in _projects) {
      await repo.save(p);
    }
    for (final p in _trashed) {
      await repo.save(p);
      await repo.delete(p.id);
    }
    // 보관함은 주어진 순서 그대로 화면에 (DB 에도 같이 넣는다 — 앱을 켤 때처럼).
    final historyStore = AiHistoryStore(db, () async => dirs);
    for (final e in history) {
      await historyStore.put(e);
    }
    final shelf = await TemplateMarkStore(db).load();
    container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        if (!launchFilm) launchFilmProvider.overrideWithValue(false),
        remoteConfigSeedProvider.overrideWithValue(RemoteConfigStore(prefs).load()),
        appDatabaseProvider.overrideWithValue(db),
        aiHistorySeedProvider.overrideWithValue(history),
        templateShelfSeedProvider.overrideWithValue(shelf),
        permissionGatewayProvider.overrideWithValue(permissions),
        cameraEngineProvider.overrideWithValue(cameraEngine ?? camera),
        renderEngineProvider.overrideWithValue(render),
        // 가짜 엔진은 모든 도구를 그린다 = 네이티브 엔진이 붙은 빌드처럼. 실시간 렌더러만 있는 빌드는 fullEngine: false.
        fullEngineProvider.overrideWithValue(fullEngine),
        mediaLibraryProvider.overrideWithValue(media),
        photoGalleryProvider.overrideWithValue(gallery),
        sharerProvider.overrideWithValue(sharer),
        aiApiProvider.overrideWithValue(aiApi),
        systemPhotoPickerProvider.overrideWithValue(() async {
          systemPicks++;
          return systemPickResult;
        }),
        systemPhotosPickerProvider.overrideWithValue((max) async {
          systemPicks++;
          systemPickMax = max;
          return (systemPicksResult ?? [?systemPickResult]).take(max).toList();
        }),
        billingServiceProvider.overrideWithValue(billing),
        loginProvidersProvider.overrideWithValue(login),
        projectRepositoryProvider.overrideWithValue(repo),
        projectThumbsProvider.overrideWithValue(thumbs),
        appDirsProvider.overrideWith((ref) async => dirs),
        analyticsSinkProvider.overrideWithValue(analytics),
        tempFilesProvider.overrideWithValue(tempFiles ?? TempFiles(() async => const [])),
        clipboardImageProvider.overrideWithValue(clipboardImage ?? () async => null),
        ...extraOverrides,
        faceLocatorProvider.overrideWithValue(faceLocator),
        facePartsFinderProvider.overrideWithValue(facePartsFinder),
        deviceInfoSourceProvider.overrideWithValue(device),
      ],
    );
    addTearDown(container.dispose);
    await tester.binding.setSurfaceSize(_surface);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const BeautychangeApp()),
    );
    await tester.pumpAndSettle();
    if (location != null) {
      unawaited(router.push(location));
      await tester.pumpAndSettle();
    }
  }

  static String _encode(AppSettings s) => jsonEncode(s.toJson());
}

const _phone = Size(400, 860);
Size _surface = _phone;

/// [TestApp.pump] 이 쓸 화면을 아래가 긴 폰으로 (홈 배너·내 필름·결제 상품이 스크롤 없이 지어지게).
void tallPhone({double width = 400}) {
  _surface = Size(width, 1600);
  // MediaQuery 가 말하는 크기도 같이 (배너는 화면 안에 보일 때만 넘어간다).
  final view = TestWidgetsFlutterBinding.ensureInitialized().platformDispatcher.views.first
    ..devicePixelRatio = 1
    ..physicalSize = _surface;
  addTearDown(() {
    _surface = _phone;
    view.reset();
  });
}
