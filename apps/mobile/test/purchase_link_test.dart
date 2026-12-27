// 결제 상태: 승인 대기, 스토어가 뒤늦게 알려 준 권한, PRO 를 우리 서버 사용자로 묶기, 남은 크레딧 새로 읽기.

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/billing/billing_service.dart';
import 'package:beautychange/core/billing/entitlements_notifier.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_thread.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purchases_flutter/purchases_flutter.dart' show PurchasesErrorCode;

import 'support/fake_ai_api.dart';
import 'support/test_app.dart';

/// 기기를 등록하기 전에는 사용자를 모르는 서버. [online] 이 false 면 아무것도 안 닿는다.
class _NeedsDevice extends FakeAiApi {
  bool ready = false;
  bool online = true;
  int asked = 0;

  @override
  Future<void> ensureDevice({int? birthYear}) async {
    if (!online) throw const AiApiException('network');
    ready = true;
  }

  @override
  Future<String> userId() async =>
      ready ? await super.userId() : throw const AiApiException('unauthorized', 401);

  @override
  Future<int> credits() async {
    asked++;
    if (!online) throw const AiApiException('network');
    return await super.credits();
  }
}

/// 결제 창을 여는 순간 누구로 묶여 있었는지 적어 둔다.
class _OrderBilling extends FakeBilling {
  List<String>? boundWhenBought;

  @override
  Future<PurchaseOutcome> purchase(StoreOffer offer) async {
    boundWhenBought = [...identified];
    return await super.purchase(offer);
  }
}

Future<void> _background(WidgetTester tester) async {
  [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ].forEach(tester.binding.handleAppLifecycleStateChanged);
  await tester.pumpAndSettle();
}

void main() {
  final paywall = Routes.paywallFor(EvTrigger.home);

  test('스토어 오류 가운데 승인 대기는 실패가 아니다', () {
    PurchaseOutcome of(PurchasesErrorCode c) => RevenueCatBillingService.purchaseError(
      PlatformException(code: '${PurchasesErrorCode.values.indexOf(c)}'),
    );
    expect(of(PurchasesErrorCode.paymentPendingError), isA<PurchasePending>());
    expect(of(PurchasesErrorCode.purchaseCancelledError), isA<PurchaseCancelled>());
    expect(of(PurchasesErrorCode.storeProblemError), isA<PurchaseFailed>());
  });

  testWidgets('승인 대기면 기다리라고 하고, 승인되면 앱을 다시 안 켜도 PRO 가 켜진다', (tester) async {
    final app = TestApp(billing: FakeBilling(purchaseResult: const PurchasePending()));
    await app.pump(tester, location: paywall);
    await tester.tap(find.text(en.paywallStartTrial(3)));
    await tester.pumpAndSettle();
    expect(find.text(en.purchaseWaiting), findsOneWidget);
    expect(find.text(en.paywallPurchaseFailed), findsNothing);
    expect(app.container.read(entitlementsProvider).isPro, isFalse);
    app.billing.updates.add(const Entitlements(isPro: true));
    await tester.pumpAndSettle();
    expect(app.container.read(entitlementsProvider).isPro, isTrue);
  });

  testWidgets('AI 를 한 번도 안 연 사람도 살 때 서버 사용자로 묶인다', (tester) async {
    final billing = _OrderBilling();
    final app = TestApp(aiApi: _NeedsDevice()..user = 'u-7', billing: billing);
    await app.pump(tester, location: paywall);
    await tester.tap(find.text(en.paywallStartTrial(3)));
    await tester.pumpAndSettle();
    expect(billing.boundWhenBought, ['u-7'], reason: '사기 전에 묶여야 첫 결제 알림부터 우리 사용자다');
  });

  testWidgets('못 묶고 산 사람은 앱에 돌아올 때 묶는다. 한 번 묶이면 또 안 한다', (tester) async {
    final api = _NeedsDevice()
      ..user = 'u-8'
      ..online = false;
    final app = TestApp(aiApi: api);
    await app.pump(tester, location: paywall);
    await tester.tap(find.text(en.paywallStartTrial(3)));
    await tester.pumpAndSettle();
    expect(app.billing.purchased, hasLength(1));
    expect(app.billing.identified, isEmpty);
    api.online = true;
    await _background(tester);
    expect(app.billing.identified, ['u-8']);
    await _background(tester);
    expect(app.billing.identified, ['u-8']);
  });

  testWidgets('PRO 가 아니면 돌아와도 묶지 않는다', (tester) async {
    final app = TestApp(aiApi: _NeedsDevice());
    await app.pump(tester);
    await _background(tester);
    expect(app.billing.identified, isEmpty);
  });

  group('남은 크레딧', () {
    const consent = <String, Object>{'ai.consent.v1': true};
    final credits = find.byKey(const ValueKey('ai.tab.credits'));

    testWidgets('템플릿을 못 만들어 돌려받으면 바로 다시 만들 수 있는 숫자로 바뀐다', (tester) async {
      final api = FakeAiApi(balance: 0);
      final app = TestApp(aiApi: api, extraPrefs: consent);
      await app.pump(tester, location: Routes.aiTemplateWith('studio_profile'));
      expect(find.text(en.aiOutOfCredits), findsOneWidget);
      // 다른 곳에서 돌던 작업이 실패해 크레딧을 돌려받는다.
      app.container
          .read(aiThreadProvider.notifier)
          .adopt(
            jobId: 'j1',
            template: 'studio_profile',
            photos: const [],
            prompt: 'x',
            sentAt: DateTime.utc(2026),
          );
      api
        ..status = 'failed'
        ..balance = 50;
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      await tester.pumpAndSettle();
      expect(app.container.read(aiThreadProvider).single.status, AiTurnStatus.failed);
      expect(find.text(en.aiOutOfCredits), findsNothing);
    });

    testWidgets('오프라인으로 켰어도 앱에 돌아오면 다시 읽는다', (tester) async {
      final api = _NeedsDevice()..online = false;
      final app = TestApp(aiApi: api, extraPrefs: consent);
      await app.pump(tester, location: Routes.ai);
      // 저절로 다시 해 보기가 다 끝날 때까지.
      await tester.pump(const Duration(minutes: 2));
      await tester.pumpAndSettle(const Duration(seconds: 7));
      expect(credits, findsNothing);
      api.online = true;
      await _background(tester);
      expect(credits, findsOneWidget);
    });

    testWidgets('다른 탭에 갔다 와도 다시 읽는다', (tester) async {
      final api = FakeAiApi(balance: 3);
      final app = TestApp(aiApi: api, extraPrefs: consent);
      await app.pump(tester);
      app.router.go(Routes.ai);
      await tester.pumpAndSettle();
      expect(find.text(en.aiCreditBadge(3)), findsOneWidget);
      api.balance = 40;
      app.router.go(Routes.home);
      await tester.pumpAndSettle();
      app.router.go(Routes.ai);
      await tester.pumpAndSettle();
      expect(find.text(en.aiCreditBadge(40)), findsOneWidget);
    });
  });
}
