// 그림 장수 세기 · 다 쓰면 묶음으로 (ADR 0076): 알약 → 남은 그림 판, 다 떨어지면 말로 돕고 대화 안 카드,
// 사면 [다시 하기], 구독 몫이 넘어가는 때만 한 기간에 한 번 한 줄.
import 'dart:typed_data';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/billing/billing_service.dart';
import 'package:beautychange/core/widgets/photo_pick.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:beautychange/features/ai/ai_thread.dart';
import 'package:beautychange/features/ai/credit_shop.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_ai_api.dart';
import 'support/test_app.dart';

/// 사진을 줄이지 않고 바로 보내는 일꾼 (시험용).
class _Jobs extends AiJobs {
  const new(super._ref, this.api);

  final FakeAiApi api;

  @override
  Future<AiJob> start({
    required AiTemplateDef template,
    required List<String> photoPaths,
    required int variants,
    required String? prompt,
    required bool consentOther,
    required String clientKey,
    List<Uint8List>? prepared,
    Uint8List? mask,
    bool answer = false,
    List<String> context = const [],
    List<String> memory = const [],
  }) => api.create(
    AiJobRequest(template: template.id, images: const [], clientKey: clientKey, prompt: prompt),
  );
}

/// 결제하면 서버 웹훅이 [credit] 만큼 넣는 것처럼 잔액을 올린다.
class _WebhookBilling extends FakeBilling {
  new(this.api, {this.credit = 10}) : super(sellCredits: true);

  final FakeAiApi api;
  final int credit;

  @override
  Future<PurchaseOutcome> purchase(StoreOffer offer) async {
    final r = await super.purchase(offer);
    if (r is Purchased) api.balance += credit;
    return r;
  }
}

void main() {
  Finder key(String k) => find.byKey(ValueKey(k));
  final ends = DateTime(2027, 1, 27, 9);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  Future<void> wait(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 40 && !done(); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(AiThread.poll);
    }
    await tester.pump(const Duration(milliseconds: 400));
    expect(done(), isTrue);
  }

  Future<TestApp> open(
    WidgetTester tester,
    FakeAiApi api, {
    bool pro = false,
    Map<String, Object> prefs = const {},
  }) async {
    final billing = _WebhookBilling(api);
    if (pro) billing.now = const Entitlements(isPro: true);
    final app = TestApp(
      aiApi: api,
      billing: billing,
      extraPrefs: {galleryPromptedKey: true, 'ai.consent.v1': true, ...prefs},
      extraOverrides: [
        aiJobsProvider.overrideWith((ref) => _Jobs(ref, api)),
        creditRefreshProvider.overrideWithValue((
          every: const Duration(milliseconds: 10),
          times: 3,
        )),
      ],
    );
    await app.pump(tester);
    app.router.go(Routes.ai);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    return app;
  }

  Future<void> say(WidgetTester tester, String words, bool Function() done) async {
    await tester.enterText(key('ai.tab.input'), words);
    await tester.pump();
    await tester.tap(key('ai.tab.send'));
    await wait(tester, done);
  }

  testWidgets('알약을 누르면 구독 몫·산 그림을 나눠 보이고 다시 채워지는 날을 적는다', (tester) async {
    final api = FakeAiApi(balance: 18)
      ..wallet = AiWallet(periodLeft: 13, periodTotal: 25, periodEndsAt: ends, bought: 5);
    await open(tester, api, pro: true);
    expect(find.text(en.aiCreditBadge(18)), findsOneWidget);
    await tester.tap(key('ai.tab.buyCredits'));
    await settle(tester);
    expect(find.text(en.picturesSheetTitle(18)), findsOneWidget);
    expect(find.text(en.picturesPeriodValue(13, 25)), findsOneWidget);
    expect(find.text(en.picturesPeriodRefill('Jan 27', 25)), findsOneWidget);
    expect(find.text(en.picturesBoughtValue(5)), findsOneWidget);
    expect(find.text(en.picturesTalkFree), findsOneWidget);
    expect(key('pictures.pro'), findsNothing, reason: '구독 중이면 PRO 권하지 않는다');
    // 묶음은 판 안에서만, 가격은 스토어 글자 그대로.
    expect(key('credits.buy.credits_10'), findsOneWidget);
  });

  testWidgets('구독이 없으면 구독 몫 대신 PRO 한 줄, 누르면 결제 화면', (tester) async {
    final api = FakeAiApi(balance: 2);
    final app = await open(tester, api);
    await tester.tap(key('ai.tab.buyCredits'));
    await settle(tester);
    expect(key('pictures.period'), findsNothing);
    expect(find.text(en.picturesBoughtValue(2)), findsOneWidget, reason: '처음 받은 것도 산 그림으로 센다');
    await tester.tap(key('pictures.pro'));
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, Routes.paywall);
  });

  testWidgets('다 떨어지면 말로 돕고 카드를 띄우고, 사면 다시 하기로 같은 말을 다시 보낸다', (tester) async {
    final api = FakeAiApi(status: 'done', balance: 0)
      ..reply = '앞머리는 눈썹 바로 아래까지 내리면 잘 어울려요.'
      ..outOfPictures = true;
    await open(tester, api);
    await say(tester, '앞머리 내려 줘', () => find.textContaining('눈썹 바로 아래').evaluate().isNotEmpty);
    expect(key('ai.turn.out.0'), findsOneWidget);
    expect(find.text(en.aiOutOfPicturesTitle), findsOneWidget);
    expect(key('ai.turn.outPro.0'), findsOneWidget, reason: '구독이 없으면 PRO 가 앞에');
    expect(find.text(en.aiOutOfPicturesBody), findsOneWidget);
    // 결제창을 저절로 띄우지 않는다 — 누를 때만.
    expect(key('pictures.sheet'), findsNothing);

    await tester.tap(key('ai.turn.outBuy.0.credits_10'));
    await settle(tester);
    expect(find.text(en.creditBuyDoneToast), findsOneWidget);
    expect(find.text(en.aiOutOfPicturesReady), findsOneWidget);

    api
      ..outOfPictures = false
      ..reply = '내려 봤어요.';
    await tester.tap(key('ai.turn.outRetry.0'));
    await wait(tester, () => find.text('내려 봤어요.').evaluate().isNotEmpty);
    expect([for (final r in api.created) r.prompt], ['앞머리 내려 줘', '앞머리 내려 줘']);
    expect(key('ai.turn.out.1'), findsNothing);
  });

  testWidgets('구독 몫이 있으면 카드에 다시 채워지는 날을 적고 PRO 는 권하지 않는다', (tester) async {
    final api = FakeAiApi(status: 'done', balance: 0)
      ..reply = '말로 알려 드릴게요.'
      ..outOfPictures = true
      ..wallet = AiWallet(periodTotal: 25, periodEndsAt: ends);
    await open(tester, api, pro: true);
    await say(tester, '앞머리', () => find.text('말로 알려 드릴게요.').evaluate().isNotEmpty);
    expect(find.text(en.aiOutOfPicturesRefill('Jan 27', 25)), findsOneWidget);
    expect(key('ai.turn.outPro.0'), findsNothing);
  });

  testWidgets('그림이 남아 있으면 카드가 없다', (tester) async {
    final api = FakeAiApi(status: 'done', balance: 3)..reply = '좋아요.';
    await open(tester, api);
    await say(tester, '안녕', () => find.text('좋아요.').evaluate().isNotEmpty);
    expect(key('ai.turn.out.0'), findsNothing);
  });

  testWidgets('구독 몫이 정한 장수만큼 남으면 그림 아래 한 줄, 같은 기간엔 다시 안 띄운다', (tester) async {
    final api = FakeAiApi(status: 'done', results: 1, balance: 3)
      ..wallet = AiWallet(periodLeft: 3, periodTotal: 25, periodEndsAt: ends);
    await open(tester, api, pro: true);
    await say(tester, '노을', () => key('ai.turn.save.0').evaluate().isNotEmpty);
    await tester.pump(const Duration(milliseconds: 100));
    expect(key('ai.turn.wallet.0'), findsOneWidget);
    expect(find.text(en.aiWalletFewLeft(3)), findsOneWidget);

    await say(tester, '하늘', () => key('ai.turn.save.1').evaluate().isNotEmpty);
    await tester.pump(const Duration(milliseconds: 100));
    expect(key('ai.turn.wallet.1'), findsNothing, reason: '한 기간에 한 번');
  });

  testWidgets('구독 몫을 다 쓰고 산 그림으로 넘어가면 한 번 알린다', (tester) async {
    final api = FakeAiApi(status: 'done', results: 1, balance: 4)
      ..wallet = AiWallet(periodTotal: 25, periodEndsAt: ends, bought: 4);
    await open(tester, api, pro: true);
    await say(tester, '노을', () => key('ai.turn.save.0').evaluate().isNotEmpty);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text(en.aiWalletSwitched), findsOneWidget);
  });

  testWidgets('구독 몫이 없으면(무료·평생) 장수 한 줄을 띄우지 않는다', (tester) async {
    final api = FakeAiApi(status: 'done', results: 1, balance: 3)
      ..wallet = const AiWallet(bought: 3);
    await open(tester, api);
    await say(tester, '노을', () => key('ai.turn.save.0').evaluate().isNotEmpty);
    await tester.pump(const Duration(milliseconds: 100));
    expect(key('ai.turn.wallet.0'), findsNothing);
  });

  test('서버 내역을 읽고, 없으면 전부 산 그림으로 본다', () {
    final me = AiMe.fromJson({
      'user_id': 'u',
      'credits': 18,
      'credits_detail': {
        'period_left': 13,
        'period_total': 25,
        'period_ends_at': '2027-01-27T00:00:00Z',
        'bought': 5,
      },
    });
    expect((me.wallet.periodLeft, me.wallet.periodTotal, me.wallet.bought), (13, 25, 5));
    expect(me.wallet.total, 18);
    expect(me.wallet.periodEndsAt?.toUtc(), DateTime.utc(2027, 1, 27));
    Map<String, Object?> job({bool? out}) => {
      'id': 'j',
      'template': 'free_edit',
      'status': 'done',
      'variants': 1,
      'credits': 0,
      'results': 0,
      'expired': false,
      'out_of_pictures': ?out,
    };
    expect(AiJob.fromJson(job(out: true)).outOfPictures, isTrue);
    expect(AiJob.fromJson(job()).outOfPictures, isFalse);
    final old = AiMe.fromJson({'user_id': 'u', 'credits': 7});
    expect((old.wallet.bought, old.wallet.hasPeriod), (7, false));
  });
}
