import 'dart:async';
import 'dart:io';

import 'package:beautychange/app/analytics_sink.dart';
import 'package:beautychange/app/app.dart';
import 'package:beautychange/app/app_data.dart';
import 'package:beautychange/core/billing/billing_service.dart';
import 'package:beautychange/core/billing/entitlements_notifier.dart';
import 'package:beautychange/core/config/remote_config_store.dart';
import 'package:beautychange/core/db/app_database.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_history.dart';
import 'package:beautychange/features/editor/live/lut_files.dart';
import 'package:beautychange/features/filters/filter_store.dart';
import 'package:beautychange/features/templates/template_shelf.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 첫 프레임 전에 끝나야 하는 것만 여기서 준비한다. 나머지는 화면이 필요할 때 불러온다.
/// [extra] 는 기기 시험이 시스템 창(누를 수 없다)을 바꿔 끼울 때만.
/// [wrap] 은 써 보기용 앱이 화면 위에 숫자를 얹을 때만.
Future<void> bootstrap({List<Override> extra = const [], Widget Function(Widget app)? wrap}) async {
  WidgetsFlutterBinding.ensureInitialized();
  registerFontLicense();
  final prefs = await SharedPreferences.getInstance();
  // 첫 화면 전에 DB 에서 목록을 읽어 둔다 (빈 보관함이 잠깐 보였다 바뀌지 않게). 둘 다 작은 표다.
  // 어느 것이 안 열려도 앱은 켜진다 ([openAppData]·[SecureTokenStore.load] 가 오류를 삼키고 빈 값으로).
  // 받은 필터도 첫 화면 전에 끼워 둔다 — 띠·편집기·저장이 처음부터 같은 목록을 본다 (ADR 0071).
  // 넷은 서로 기다릴 일이 없어서 한꺼번에 연다 (차례로 열면 그만큼 첫 화면이 늦다).
  final (data, tokens, _, billing) = await (
    openAppData(open: AppDatabase.open, folder: getApplicationSupportDirectory),
    SecureTokenStore.load(const PlatformSecretBox(), prefs),
    installDownloadedFilters(getApplicationSupportDirectory),
    RevenueCatBillingService.create().catchError(
      (Object _) => const UnavailableBillingService() as BillingService,
    ),
  ).wait;
  final root = wrap ?? (app) => app;
  runApp(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        remoteConfigSeedProvider.overrideWithValue(RemoteConfigStore(prefs).load()),
        appDatabaseProvider.overrideWithValue(data.db),
        aiHistorySeedProvider.overrideWithValue(data.history),
        templateShelfSeedProvider.overrideWithValue(data.shelf),
        dataResetProvider.overrideWithValue(data.reset),
        tokenStoreProvider.overrideWithValue(tokens),
        billingServiceProvider.overrideWithValue(billing),
        analyticsSinkProvider.overrideWith(appAnalyticsSink),
        ...extra,
      ],
      child: root(const BeautychangeApp()),
    ),
  );
}

/// 받은 필터를 [FilterShelf] 에 넣고, 폰에서 구운 색표 폴더를 정한다 (ADR 0078). 못 읽어도 앱은 켜진다 (앱 안 필터만).
Future<void> installDownloadedFilters(Future<Directory> Function() folder) async {
  try {
    final root = await folder();
    final dir = filterDirOf(root);
    LutFiles.downloaded = dir;
    LutFiles.baked = bakedLutDirOf(root);
    // 앱을 새 판으로 올리면 레시피가 바뀐 색표의 옛 구운 파일이 남는다. 첫 화면을 기다리게 하지 않는다.
    unawaited(cleanBakedLuts());
    FilterShelf.install(await FilterStore(dir).load());
  } on Object {
    FilterShelf.install(const []);
  }
}

/// 앱에 넣은 글꼴(OFL)·스티커(MIT)의 사용 허락을 오픈소스 라이선스 화면에 보인다 (둘 다 허락 조건).
void registerFontLicense() {
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([BcFont.family], await rootBundle.loadString(BcFont.license));
    yield LicenseEntryWithLineBreaks(
      {for (final f in builtInDecorFonts) f.family}.difference({BcFont.family}).toList(),
      await rootBundle.loadString('assets/fonts/decor/OFL.txt'),
    );
    yield LicenseEntryWithLineBreaks(const [
      'Fluent Emoji',
    ], await rootBundle.loadString('assets/stickers/FLUENT-LICENSE.txt'));
    // 머리카락·살 나누기 모델 (8비트로 줄여 씀, assets/models/README.md).
    yield LicenseEntryWithLineBreaks(const [
      'MediaPipe SelfieMulticlass',
    ], await rootBundle.loadString('assets/models/LICENSE.txt'));
  });
}
