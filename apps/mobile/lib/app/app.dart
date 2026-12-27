import 'package:beautychange/app/pro_link.dart';
import 'package:beautychange/app/remote_config_sync.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/analytics/session_tracker.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/device/device_tier.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/live_decor.dart';
import 'package:beautychange/features/filters/filter_store.dart';
import 'package:beautychange/features/samples/sample_store.dart';
import 'package:beautychange/features/sticker/my_stickers.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart' show QualityTier;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class BeautychangeApp extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 켤 때 한 번 원격 설정을 받아 둔다 (적용은 다음 실행).
    // 견본 사진·필터도 서버 것으로 맞춰 둔다 (보이는 것은 다음 실행부터).
    ref
      ..listen(remoteConfigSyncProvider, (_, _) {})
      ..listen(sampleSyncProvider, (_, _) {})
      ..listen(filterSyncProvider, (_, _) {})
      ..listen(stickerSweepProvider, (_, _) {})
      ..listen(proLinkProvider, (_, _) {})
      // 넉넉한 폰은 2400만 화소까지 저장한다 (ADR 0073). 나머지는 어느 폰이든 되는 1200만.
      // 발열은 빼고 본다 — 켤 때 뜨거웠다고 내내 작게 저장하지 않게 (발열은 저장할 때마다 DartExporter 가 본다).
      ..listen(saveTierProvider, (_, tier) {
        DartExporter.maxLongEdge = tier.value == QualityTier.q3
            ? DartExporter.bigLongEdge
            : DartExporter.safeLongEdge;
      });
    stickerImages.mine = ref.read(myStickersProvider).file;
    final mode = ref.watch(appSettingsProvider.select((s) => s.themeMode));
    final language = ref.watch(appSettingsProvider.select((s) => s.language));
    // 세션 시작·기기 등급 분석 (앱을 켤 때, 30분 넘게 비웠다 돌아올 때).
    ref.watch(sessionTrackerProvider);
    return MaterialApp.router(
      onGenerateTitle: (context) => AppLocalizations.of(context).appName,
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: switch (mode) {
        AppThemeMode.system => ThemeMode.system,
        AppThemeMode.light => ThemeMode.light,
        AppThemeMode.dark => ThemeMode.dark,
      },
      // 고른 언어가 없거나 지원하지 않는 언어면 기기 언어를 따른다.
      locale: appLocaleOf(language),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routerConfig: ref.watch(routerProvider),
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: systemBarsOn(Theme.of(context).brightness),
        child: child!,
      ),
    );
  }
}

/// 설정의 언어 코드 → 앱 언어. 빈 값·모르는 값은 null (기기 언어).
Locale? appLocaleOf(String code) {
  for (final l in AppLocalizations.supportedLocales) {
    if (l.languageCode == code) return l;
  }
  return null;
}
