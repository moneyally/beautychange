import 'dart:io';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/billing/entitlements_notifier.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/storage/temp_files.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/my/my_page.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_ai_api.dart';
import 'support/fake_temp_files.dart';
import 'support/test_app.dart';

final AppLocalizations ko = lookupAppLocalizations(const Locale('ko'));

AiReportEntry _report(String id, String status, {String reason = 'other', int day = 1}) =>
    AiReportEntry(
      id: id,
      template: 'studio_profile',
      reason: reason,
      status: status,
      createdAt: DateTime.utc(2026, 12, day),
    );

void main() {
  group('이용권 카드', () {
    testWidgets('무료: PRO 소개와 [둘러보기] → 결제 화면', (tester) async {
      final app = TestApp();
      await app.pump(tester, location: Routes.my);
      expect(find.text(en.myPassFreeBody), findsOneWidget);
      expect(find.byKey(const ValueKey('my.refund')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('my.pass.button')));
      await tester.pumpAndSettle();
      expect(app.router.state.matchedLocation, startsWith(Routes.paywall));
    });

    testWidgets('PRO: 이용 중 + [구독 관리] → 스토어 관리, 결제·환불 줄이 생긴다', (tester) async {
      final app = TestApp();
      await app.pump(tester, location: Routes.my);
      app.container.read(entitlementsProvider.notifier).entitlements = const Entitlements(
        isPro: true,
      );
      await tester.pumpAndSettle();
      expect(find.text(en.myPassActive), findsOneWidget);
      expect(find.byKey(const ValueKey('my.refund')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('my.pass.button')));
      await tester.pumpAndSettle();
      expect(app.billing.manages, 1);
    });

    testWidgets('평생 이용권: 관리할 구독이 없어 버튼이 없다', (tester) async {
      final app = TestApp();
      await app.pump(tester, location: Routes.my);
      app.container.read(entitlementsProvider.notifier).entitlements = const Entitlements(
        isPro: true,
        lifetime: true,
      );
      await tester.pumpAndSettle();
      expect(find.text(en.myPassLifetime), findsOneWidget);
      expect(find.byKey(const ValueKey('my.pass.button')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('my.pass')));
      await tester.pumpAndSettle();
      expect(app.billing.manages, 0);
      expect(app.router.state.matchedLocation, Routes.my);
    });

    testWidgets('AI 서버가 있으면 남은 크레딧이 보인다', (tester) async {
      final app = TestApp(aiApi: FakeAiApi(balance: 7));
      await app.pump(tester, location: Routes.my);
      expect(find.text(en.myPassCredits(7)), findsOneWidget);
    });
  });

  group('임시 파일', () {
    testWidgets('크기를 보여 주고, 확인하면 지우고 알린다', (tester) async {
      final temp = FakeTempFiles(12 * 1024 * 1024 + 300 * 1024);
      final app = TestApp(tempFiles: temp);
      await app.pump(tester, location: Routes.my);
      expect(find.text(en.myTempFilesSize('12.3MB')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('my.temp')));
      await tester.pumpAndSettle();
      expect(find.text(en.tempFilesSheetTitle), findsOneWidget);
      await tester.tap(find.text(en.tempFilesClearButton));
      await tester.pumpAndSettle();
      expect(temp.clears, 1);
      expect(find.text(en.tempFilesClearedToast), findsOneWidget);
      expect(find.text(en.myTempFilesNone), findsOneWidget);
    });

    testWidgets('다른 탭에 다녀오면 크기를 다시 잰다', (tester) async {
      final temp = FakeTempFiles(1024 * 1024);
      final app = TestApp(tempFiles: temp);
      await app.pump(tester);
      app.router.go(Routes.my);
      await tester.pumpAndSettle();
      expect(find.text(en.myTempFilesSize('1.0MB')), findsOneWidget);
      app.router.go(Routes.home);
      await tester.pumpAndSettle();
      temp.bytes = 3 * 1024 * 1024;
      app.router.go(Routes.my);
      await tester.pumpAndSettle();
      expect(find.text(en.myTempFilesSize('3.0MB')), findsOneWidget);
    });

    testWidgets('취소하면 지우지 않는다', (tester) async {
      final temp = FakeTempFiles(2048);
      final app = TestApp(tempFiles: temp);
      await app.pump(tester, location: Routes.my);
      await tester.tap(find.byKey(const ValueKey('my.temp')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.commonCancel));
      await tester.pumpAndSettle();
      expect(temp.clears, 0);
    });

    testWidgets('지울 게 없으면 줄이 흐려 눌러도 시트가 안 뜬다', (tester) async {
      final app = TestApp(tempFiles: FakeTempFiles(0));
      await app.pump(tester, location: Routes.my);
      expect(find.text(en.myTempFilesNone), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('my.temp')));
      await tester.pumpAndSettle();
      expect(find.text(en.tempFilesSheetTitle), findsNothing);
    });

    test('파일 크기 글자', () {
      expect(formatBytes(0), '0KB');
      expect(formatBytes(1), '1KB');
      expect(formatBytes(1536), '2KB');
      expect(formatBytes(5 * 1024 * 1024), '5.0MB');
      expect(formatBytes(3 * 1024 * 1024 * 1024 ~/ 2), '1.5GB');
    });

    test('지우면 폴더 안만 비우고 폴더와 다른 폴더는 그대로 둔다', () async {
      final root = Directory.systemTemp.createTempSync('bc_temp');
      addTearDown(() => root.deleteSync(recursive: true));
      final cache = Directory('${root.path}/cache')..createSync();
      final exports = Directory('${root.path}/exports')..createSync();
      final keep = Directory('${root.path}/sources')..createSync();
      File('${cache.path}/a.jpg').writeAsBytesSync(List.filled(1000, 1));
      Directory('${cache.path}/sub').createSync();
      File('${cache.path}/sub/b.bmp').writeAsBytesSync(List.filled(500, 1));
      File('${exports.path}/c.jpg').writeAsBytesSync(List.filled(24, 1));
      File('${keep.path}/original.jpg').writeAsBytesSync(List.filled(77, 1));
      final t = TempFiles(() async => [cache, exports, Directory('${root.path}/none')]);
      expect(await t.size(), 1524);
      await t.clear();
      expect(await t.size(), 0);
      expect(cache.existsSync(), isTrue);
      expect(exports.existsSync(), isTrue);
      expect(File('${keep.path}/original.jpg').existsSync(), isTrue);
    });

    test('폴더 위치를 못 얻으면 지울 것 없음으로 본다', () async {
      final t = TempFiles(() async => throw Exception('no plugin'));
      expect(await t.size(), 0);
      await t.clear();
    });
  });

  group('언어·화면', () {
    testWidgets('언어를 한국어로 고르면 바로 바뀌고 기억한다', (tester) async {
      final app = TestApp();
      await app.pump(tester, location: Routes.my);
      expect(find.text(en.myTitle), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('my.language')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('language.ko')));
      await tester.pumpAndSettle();
      expect(find.text(ko.myTitle), findsWidgets);
      expect(app.container.read(appSettingsProvider).language, 'ko');
      // 기기 설정으로 되돌리면 다시 영어 기기 그대로.
      await tester.tap(find.byKey(const ValueKey('my.language')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('language.')));
      await tester.pumpAndSettle();
      expect(find.text(en.myTitle), findsWidgets);
    });

    testWidgets('설정 → 어두운 화면 → 어둡게 고르면 앱이 어두워진다', (tester) async {
      final app = TestApp();
      await app.pump(tester, location: Routes.settings);
      Brightness now() => Theme.of(tester.element(find.byType(ListView).first)).brightness;
      expect(now(), Brightness.light);
      await tester.tap(find.byKey(const ValueKey('settings.theme')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('theme.${AppThemeMode.dark}')));
      await tester.pumpAndSettle();
      expect(now(), Brightness.dark);
      expect(app.container.read(appSettingsProvider).themeMode, AppThemeMode.dark);
    });

    test('설정 저장·읽기에 화면·언어가 남는다 (모르는 값은 기본값)', () {
      const s = AppSettings(themeMode: AppThemeMode.light, language: 'en');
      final back = AppSettings.fromJson(s.toJson());
      expect(back.themeMode, AppThemeMode.light);
      expect(back.language, 'en');
      final odd = AppSettings.fromJson(const {'themeMode': 'neon', 'language': 3});
      expect(odd.themeMode, AppThemeMode.system);
      expect(odd.language, '');
    });
  });

  group('AI 결과 신고 내역', () {
    testWidgets('서버가 준 내 신고를 처리 상태와 함께 보여 준다', (tester) async {
      final api = FakeAiApi()
        ..mine = [
          _report('r3', 'open', day: 3),
          _report('r2', 'dismissed', reason: 'sexual', day: 2),
          _report('r1', 'actioned'),
        ];
      final app = TestApp(aiApi: api);
      await app.pump(tester, location: Routes.my);
      await tester.tap(find.byKey(const ValueKey('my.reports')));
      await tester.pumpAndSettle();
      expect(app.router.state.matchedLocation, Routes.aiReports);
      String status(String id) =>
          tester.widget<Text>(find.byKey(ValueKey('reports.status.$id'))).data!;
      expect(status('r3'), en.reportsStatusOpen);
      expect(status('r2'), en.reportsStatusReviewed, reason: '기각도 사용자에게는 살펴봤어요');
      expect(status('r1'), en.reportsStatusActioned);
      expect(find.textContaining(en.aiReportReasonSexual), findsOneWidget);
    });

    testWidgets('비었으면 안내, 실패하면 다시 시도', (tester) async {
      final api = FakeAiApi()..myReportsError = const AiApiException('network');
      final app = TestApp(aiApi: api);
      await app.pump(tester, location: Routes.aiReports);
      expect(find.text(en.reportsLoadFailed), findsOneWidget);
      api.myReportsError = null;
      await tester.tap(find.byKey(const ValueKey('reports.retry')));
      await tester.pumpAndSettle();
      expect(find.text(en.reportsEmpty), findsOneWidget);
    });

    testWidgets('AI 서버가 없는 빌드는 줄이 없다, 비어 있는 주소의 약관·도움말도 숨는다', (tester) async {
      final app = TestApp();
      await app.pump(tester, location: Routes.my);
      expect(find.byKey(const ValueKey('my.reports')), findsNothing);
      expect(find.byKey(const ValueKey('my.terms')), findsNothing);
      expect(find.byKey(const ValueKey('my.help')), findsNothing);
      expect(find.byKey(const ValueKey('my.works')), findsOneWidget);
      expect(find.byKey(const ValueKey('my.settings')), findsOneWidget);
    });
  });
}
