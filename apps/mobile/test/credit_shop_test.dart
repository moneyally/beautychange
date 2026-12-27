// 크레딧 사기 (ADR 0025): 서버 사용자 id 로 결제 사용자를 묶은 뒤에만 팔고, 크레딧은 서버(웹훅)가 넣는다.
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/billing/billing_service.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:beautychange/features/ai/credit_shop.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_ai_api.dart';
import 'support/test_app.dart';

/// 결제하면 서버 웹훅이 [credit] 만큼 넣는 것처럼 잔액을 올린다.
class _WebhookBilling extends FakeBilling {
  new(this.api, {this.credit = 10, super.purchaseResult}) : super(sellCredits: true);

  final FakeAiApi api;
  final int credit;

  @override
  Future<PurchaseOutcome> purchase(StoreOffer offer) async {
    final r = await super.purchase(offer);
    if (r is Purchased) api.balance += credit;
    return r;
  }
}

final List<Override> _fastRefresh = [
  creditRefreshProvider.overrideWithValue((every: const Duration(milliseconds: 10), times: 3)),
];

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

Future<(TestApp, FakeAiApi, FakeBilling)> _open(
  WidgetTester tester, {
  FakeBilling Function(FakeAiApi api)? billing,
  int balance = 0,
}) async {
  final api = FakeAiApi(balance: balance);
  final b = billing?.call(api) ?? _WebhookBilling(api);
  final app = TestApp(
    aiApi: api,
    billing: b,
    extraPrefs: {'ai.consent.v1': true},
    extraOverrides: _fastRefresh,
  );
  await app.pump(tester, location: Routes.aiTemplateWith('studio_profile'));
  await _settle(tester);
  return (app, api, b);
}

Future<void> _buy10(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('ai.template.buyCredits')));
  await _settle(tester);
  expect(find.byKey(const ValueKey('pictures.sheet')), findsOneWidget);
  await tester.tap(find.byKey(const ValueKey('credits.buy.credits_10')));
  await _settle(tester);
}

void main() {
  testWidgets('크레딧이 모자라면 사기 버튼 → 묶음 고르기 → 서버 사용자로 묶고 결제 → 들어오면 알림·잔액 새로', (tester) async {
    final (app, _, billing) = await _open(tester);
    expect(find.text(en.creditPackLabel(10)), findsNothing);
    await tester.tap(find.byKey(const ValueKey('ai.template.buyCredits')));
    await _settle(tester);
    // 가격은 스토어 문자열 그대로, 적은 묶음부터
    expect(find.text(r'$2.99'), findsOneWidget);
    final y10 = tester.getTopLeft(find.text(en.creditPackLabel(10))).dy;
    final y50 = tester.getTopLeft(find.text(en.creditPackLabel(50))).dy;
    expect(y10, lessThan(y50));
    await tester.tap(find.byKey(const ValueKey('credits.buy.credits_10')));
    await _settle(tester);
    expect(billing.identified, ['u-1']);
    expect(billing.purchased, ['credits_10']);
    expect(find.text(en.creditBuyDoneToast), findsOneWidget);
    expect(app.container.read(aiCreditsProvider).value, 10);
    // 모자람 줄과 사기 버튼이 사라진다
    expect(find.byKey(const ValueKey('ai.template.buyCredits')), findsNothing);
  });

  testWidgets('결제 사용자를 서버 사용자로 못 묶으면 결제하지 않는다', (tester) async {
    final (_, _, billing) = await _open(tester);
    billing.identifyOk = false;
    await _buy10(tester);
    expect(billing.purchased, isEmpty);
    expect(find.text(en.creditBuyFailedToast), findsOneWidget);
  });

  testWidgets('결제 창을 닫으면 아무 말도 안 한다', (tester) async {
    final (_, _, billing) = await _open(
      tester,
      billing: (api) => _WebhookBilling(api, purchaseResult: const PurchaseCancelled()),
    );
    await _buy10(tester);
    expect(billing.purchased, ['credits_10']);
    expect(find.text(en.creditBuyFailedToast), findsNothing);
    expect(find.text(en.creditBuyPendingToast), findsNothing);
  });

  testWidgets('서버가 늦으면 들어왔다고 하지 않는다 (앱이 크레딧을 만들지 않음)', (tester) async {
    final (app, _, _) = await _open(tester, billing: (api) => _WebhookBilling(api, credit: 0));
    await _buy10(tester);
    expect(find.text(en.creditBuyDoneToast), findsNothing);
    expect(app.container.read(aiCreditsProvider).value, 0);
  });

  testWidgets('살 수 있는 크레딧이 없으면(스토어 없음) 사기 버튼을 숨긴다', (tester) async {
    await _open(tester, billing: (_) => FakeBilling());
    expect(find.text(en.aiOutOfCredits), findsOneWidget);
    expect(find.byKey(const ValueKey('ai.template.buyCredits')), findsNothing);
  });

  testWidgets('크레딧이 넉넉하면 사기 버튼이 없다', (tester) async {
    await _open(tester, balance: 50);
    expect(find.byKey(const ValueKey('ai.template.buyCredits')), findsNothing);
  });

  testWidgets('AI 탭 그림 알약을 누르면 남은 그림 판', (tester) async {
    final api = FakeAiApi(balance: 3);
    final app = TestApp(
      aiApi: api,
      billing: _WebhookBilling(api),
      extraPrefs: {'ai.consent.v1': true},
      extraOverrides: _fastRefresh,
    );
    await app.pump(tester, location: Routes.ai);
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('ai.tab.buyCredits')));
    await _settle(tester);
    expect(find.byKey(const ValueKey('pictures.sheet')), findsOneWidget);
    expect(find.text(en.picturesSheetTitle(3)), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const ValueKey('ai.tab.buyCredits'))).height,
      greaterThanOrEqualTo(48),
    );
  });
}
