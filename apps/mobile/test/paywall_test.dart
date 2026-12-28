import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/billing/entitlements_notifier.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/features/paywall/paywall_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_ai_api.dart';
import 'support/test_app.dart';

void main() {
  setUp(tallPhone);
  testWidgets('연간 체험을 기본으로 고르고 끝나는 날과 금액을 버튼 위에 적는다', (tester) async {
    final app = TestApp();
    await app.pump(tester, location: Routes.paywallFor(EvTrigger.settings));
    expect(find.text(en.paywallYearly), findsOneWidget);
    expect(find.text(en.paywallMonthly), findsOneWidget);
    expect(find.text(en.paywallLifetime), findsNothing, reason: '평생 상품은 원격 설정으로만 연다');
    expect(find.textContaining(r'$29.99'), findsWidgets);
    expect(find.text(en.paywallStartTrial(3)), findsOneWidget);
  });

  testWidgets('체험을 이미 쓴 사람에게는 체험 문구 대신 구독 버튼을 보여준다', (tester) async {
    final app = TestApp(billing: FakeBilling(trialEligible: false));
    await app.pump(tester, location: Routes.paywallFor(EvTrigger.settings));
    expect(find.text(en.paywallStartTrial(3)), findsNothing);
    expect(find.text(en.paywallSubscribe), findsOneWidget);
    await tester.tap(find.text(en.paywallSubscribe));
    await tester.pumpAndSettle();
    expect(app.analytics.named('trial_start'), isEmpty);
    expect(app.analytics.named('purchase').single['product'], 'pro_yearly');
  });

  testWidgets('결제 전에 청약철회 제한을 알린다', (tester) async {
    final app = TestApp();
    await app.pump(tester, location: Routes.paywallFor(EvTrigger.settings));
    expect(find.text(en.paywallWithdrawNote), findsOneWidget);
  });

  testWidgets('고른 나이가 미성년(만 19세 미만)이면 보호자 동의 없는 결제 취소를 알리고, 성인·나이 모름은 안 띄운다', (tester) async {
    final year = DateTime.now().year;
    for (final (birth, shown) in [
      (year - 17, true),
      (year - 19, true),
      (year - 18, true),
      (year - 20, false),
      (year - 25, false),
      (null, false),
    ]) {
      final app = TestApp(settings: AppSettings(onboardingDone: true, birthYear: birth));
      await app.pump(tester, location: Routes.paywallFor(EvTrigger.settings));
      expect(
        find.byKey(const ValueKey('paywall.minorNote')),
        shown ? findsOneWidget : findsNothing,
        reason: '$birth',
      );
      if (shown) expect(find.text(en.paywallMinorNote), findsOneWidget);
    }
  });

  testWidgets('AI 서버가 없는 빌드는 크레딧을 혜택으로 적지 않는다 (주지 않는 것)', (tester) async {
    final app = TestApp();
    await app.pump(tester, location: Routes.paywallFor(EvTrigger.settings));
    expect(find.textContaining('AI pictures'), findsNothing);
    expect(find.text(en.paywallBenefitTools(paywallEffects.length)), findsOneWidget);
  });

  group('기간 그림 혜택 줄 (ADR 0030·0076)', () {
    testWidgets('연간을 고르면 매달 25장, 주간을 고르면 매주 6장, 평생은 줄이 없다', (tester) async {
      final app = TestApp(
        aiApi: FakeAiApi(),
        billing: FakeBilling(sellLifetime: true),
        extraPrefs: {'remote_config.v1': '{"show_lifetime": true}'},
      );
      await app.pump(tester, location: Routes.paywallFor(EvTrigger.settings));
      expect(find.text(en.paywallBenefitCreditsMonthly(25)), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('plan.pro_weekly')));
      await tester.pumpAndSettle();
      expect(find.text(en.paywallBenefitCreditsWeekly(6)), findsOneWidget);
      expect(find.text(en.paywallBenefitCreditsMonthly(25)), findsNothing);
      final lifetime = find.byKey(const ValueKey('plan.pro_lifetime'));
      await tester.scrollUntilVisible(lifetime, 200, scrollable: find.byType(Scrollable).first);
      await tester.tap(lifetime);
      await tester.pumpAndSettle();
      expect(find.textContaining('AI pictures'), findsNothing);
    });

    testWidgets('운영자가 바꾼 수를 그대로 적고, 0 이면 줄을 안 보인다', (tester) async {
      final app = TestApp(
        aiApi: FakeAiApi(),
        extraPrefs: {'remote_config.v1': '{"credits_yearly_per_month": 20, "credits_weekly": 0}'},
      );
      await app.pump(tester, location: Routes.paywallFor(EvTrigger.settings));
      expect(find.text(en.paywallBenefitCreditsMonthly(20)), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('plan.pro_weekly')));
      await tester.pumpAndSettle();
      expect(find.textContaining('AI pictures'), findsNothing);
    });
  });

  group('PRO / PRO+ 고르기 (ADR 0077)', () {
    testWidgets('PRO 칸이 먼저, 하루 대화 수를 혜택으로 적고 PRO+ 로 바꾸면 PRO+ 상품과 수', (tester) async {
      final app = TestApp(aiApi: FakeAiApi());
      await app.pump(tester, location: Routes.paywallFor(EvTrigger.settings));
      expect(find.byKey(const ValueKey('paywall.tier')), findsOneWidget);
      expect(find.text(en.paywallBenefitChat(50)), findsOneWidget);
      expect(find.text(en.paywallBenefitCreditsMonthly(25)), findsOneWidget);
      expect(find.textContaining(r'$99.99'), findsNothing, reason: 'PRO+ 가격은 PRO+ 칸에서만');
      await tester.tap(find.text(en.paywallTierPlus));
      await tester.pumpAndSettle();
      expect(find.text(en.paywallBenefitChat(150)), findsOneWidget);
      expect(find.text(en.paywallBenefitCreditsMonthly(80)), findsOneWidget);
      expect(find.textContaining(r'$99.99'), findsWidgets);
      expect(find.textContaining(r'$29.99'), findsNothing);
      await tester.tap(find.text(en.paywallSubscribe));
      await tester.pumpAndSettle();
      expect(app.billing.purchased, ['pro_plus_yearly'], reason: 'PRO+ 칸도 연간이 먼저');
    });

    testWidgets('tier=plus 로 열면 PRO+ 칸이 골라져 있고 월간도 살 수 있다', (tester) async {
      final app = TestApp(aiApi: FakeAiApi());
      await app.pump(tester, location: Routes.paywallFor(EvTrigger.creditsEmpty, plus: true));
      expect(find.text(en.paywallBenefitChat(150)), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('plan.pro_plus_monthly')));
      await tester.pumpAndSettle();
      expect(find.text(en.paywallBenefitCreditsMonthly(80)), findsOneWidget);
      await tester.tap(find.text(en.paywallSubscribe));
      await tester.pumpAndSettle();
      expect(app.billing.purchased, ['pro_plus_monthly']);
    });

    testWidgets('운영자가 바꾼 대화 수를 적고, AI 서버가 없으면 대화 줄도 없다', (tester) async {
      final app = TestApp(
        aiApi: FakeAiApi(),
        extraPrefs: {'remote_config.v1': '{"chat_daily_pro": 70}'},
      );
      await app.pump(tester, location: Routes.paywallFor(EvTrigger.settings));
      expect(find.text(en.paywallBenefitChat(70)), findsOneWidget);
      final bare = TestApp();
      await bare.pump(tester, location: Routes.paywallFor(EvTrigger.settings));
      expect(find.textContaining('Talk with'), findsNothing);
    });
  });

  testWidgets('결제하면 PRO 가 켜지고 체험 시작을 기록한다', (tester) async {
    final app = TestApp();
    await app.pump(tester, location: Routes.paywallFor(EvTrigger.settings));
    await tester.tap(find.text(en.paywallStartTrial(3)));
    await tester.pumpAndSettle();
    expect(app.billing.purchased, ['pro_yearly']);
    expect(app.container.read(entitlementsProvider).isPro, isTrue);
    expect(app.analytics.named('trial_start').single['product'], 'pro_yearly');
    expect(find.text(en.paywallTitle), findsNothing);
  });

  testWidgets('연간 상품에 스토어가 계산한 월 환산 가격을 같이 적는다', (tester) async {
    final app = TestApp();
    await app.pump(tester, location: Routes.paywallFor(EvTrigger.settings));
    expect(find.textContaining(en.paywallPerMonthApprox(r'$2.49')), findsOneWidget);
  });

  testWidgets('월간을 고르면 구독 버튼이 된다', (tester) async {
    final app = TestApp();
    await app.pump(tester, location: Routes.paywallFor(EvTrigger.settings));
    expect(find.text(en.paywallRenewNote), findsNothing, reason: '체험 중엔 체험 고지가 대신한다');
    await tester.tap(find.text(en.paywallMonthly));
    await tester.pumpAndSettle();
    expect(find.text(en.paywallSubscribe), findsOneWidget);
    expect(find.text(en.paywallRenewNote), findsOneWidget);
    await tester.tap(find.text(en.paywallSubscribe));
    await tester.pumpAndSettle();
    expect(app.billing.purchased, ['pro_monthly']);
    expect(app.analytics.named('purchase').single['product'], 'pro_monthly');
  });

  testWidgets('복원할 구매가 없으면 그렇게 알린다', (tester) async {
    final app = TestApp();
    await app.pump(tester, location: Routes.paywallFor(EvTrigger.settings));
    await tester.tap(find.text(en.paywallRestore));
    await tester.pumpAndSettle();
    expect(app.billing.restores, 1);
    expect(find.text(en.paywallRestoreNone), findsOneWidget);
  });

  group('결제 사용자 묶기 (ADR 0029)', () {
    testWidgets('서버가 있으면 결제 전에 서버 사용자 id 로 묶는다 (웹훅이 PRO 를 우리 사용자에 적게)', (tester) async {
      final app = TestApp(aiApi: FakeAiApi()..user = 'u-9');
      await app.pump(tester, location: Routes.paywallFor(EvTrigger.settings));
      await tester.tap(find.text(en.paywallStartTrial(3)));
      await tester.pumpAndSettle();
      expect(app.billing.identified, ['u-9']);
      expect(app.billing.purchased, ['pro_yearly']);
    });

    testWidgets('묶지 못해도 PRO 결제는 그대로 된다', (tester) async {
      final app = TestApp(aiApi: FakeAiApi()..userIdFails = true);
      await app.pump(tester, location: Routes.paywallFor(EvTrigger.settings));
      await tester.tap(find.text(en.paywallStartTrial(3)));
      await tester.pumpAndSettle();
      expect(app.billing.identified, isEmpty);
      expect(app.billing.purchased, ['pro_yearly']);
    });

    testWidgets('서버가 없는 빌드는 묶지 않는다', (tester) async {
      final app = TestApp();
      await app.pump(tester, location: Routes.paywallFor(EvTrigger.settings));
      await tester.tap(find.text(en.paywallStartTrial(3)));
      await tester.pumpAndSettle();
      expect(app.billing.identified, isEmpty);
    });
  });
}
