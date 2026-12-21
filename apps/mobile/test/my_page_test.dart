import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/billing/billing_service.dart';
import 'package:beautychange/core/billing/entitlements_notifier.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/test_app.dart';

Future<TestApp> _open(WidgetTester tester, {required bool pro, FakeBilling? billing}) async {
  final app = TestApp(billing: billing);
  await app.pump(tester);
  if (pro) {
    app.container.read(entitlementsProvider.notifier).entitlements = const Entitlements(
      isPro: true,
    );
  }
  app.router.go(Routes.my);
  await tester.pumpAndSettle();
  return app;
}

void main() {
  testWidgets('산 게 없으면 결제·환불 메뉴를 보이지 않는다', (tester) async {
    await _open(tester, pro: false);
    expect(find.text(en.myRefund), findsNothing);
  });

  testWidgets('구독 관리는 스토어의 이 앱 구독 화면으로 바로 보낸다', (tester) async {
    final app = await _open(tester, pro: true);
    await tester.tap(find.byKey(const ValueKey('my.pass.button')));
    await tester.pumpAndSettle();
    expect(app.billing.manages, 1);
  });

  testWidgets('환불 요청은 안내를 보여 준 뒤 스토어 환불로 넘긴다', (tester) async {
    final app = await _open(tester, pro: true);
    await tester.tap(find.text(en.myRefund));
    await tester.pumpAndSettle();
    expect(find.text(en.refundSheetTitle), findsOneWidget);
    expect(app.billing.refunds, 0, reason: '안내를 보기 전에 넘기지 않는다');

    await tester.tap(find.text(en.refundRequestButton));
    await tester.pumpAndSettle();
    expect(app.billing.refunds, 1);
    expect(find.text(en.refundSentToast), findsOneWidget);
  });

  testWidgets('안내에서 닫으면 환불로 넘어가지 않는다', (tester) async {
    final app = await _open(tester, pro: true);
    await tester.tap(find.text(en.myRefund));
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.commonClose));
    await tester.pumpAndSettle();
    expect(app.billing.refunds, 0);
  });

  testWidgets('스토어를 못 열면 다시 누르라고 알린다', (tester) async {
    final billing = FakeBilling()..refundResult = RefundOutcome.failed;
    await _open(tester, pro: true, billing: billing);
    await tester.tap(find.text(en.myRefund));
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.refundRequestButton));
    await tester.pumpAndSettle();
    expect(find.text(en.refundFailedToast), findsOneWidget);
  });
}
