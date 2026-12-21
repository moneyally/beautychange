import 'package:beautychange/app/app.dart';
import 'package:beautychange/core/billing/billing_service.dart';
import 'package:beautychange/core/billing/entitlements_notifier.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 첫 프레임 전에 끝나야 하는 것만 여기서 준비한다. 나머지는 화면이 필요할 때 불러온다.
Future<void> bootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();
  registerFontLicense();
  final prefs = await SharedPreferences.getInstance();
  final billing = await RevenueCatBillingService.create().catchError(
    (Object _) => const UnavailableBillingService() as BillingService,
  );
  runApp(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        billingServiceProvider.overrideWithValue(billing),
      ],
      child: const BeautychangeApp(),
    ),
  );
}

/// 앱에 넣은 글꼴의 사용 허락(OFL)을 오픈소스 라이선스 화면에 보인다 (OFL 조건).
void registerFontLicense() {
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([BcFont.family], await rootBundle.loadString(BcFont.license));
  });
}
