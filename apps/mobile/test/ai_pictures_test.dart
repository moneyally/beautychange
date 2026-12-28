// 그림 장수 세기 (ADR 0076) · 플랜별 한도 (ADR 0077): 알약 → 남은 그림·오늘 대화 판, 다 떨어지면 말로 돕고
// 대화 안 카드에 한 칸 위 플랜, 그림이 다시 들어오면 [다시 하기], 구독 몫이 넘어가는 때만 한 기간에 한 번 한 줄.
// 묶음은 팔지 않는다.
import 'dart:typed_data';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/widgets/photo_pick.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:beautychange/features/ai/ai_thread.dart';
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

/// 오늘 말한 횟수를 다 쓴 서버.
class _LimitApi extends FakeAiApi {
  @override
  Future<AiJob> create(AiJobRequest req) async => throw const AiApiException('daily_limit', 429);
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
    final billing = FakeBilling();
    if (pro) billing.now = const Entitlements(isPro: true);
    final app = TestApp(
      aiApi: api,
      billing: billing,
      extraPrefs: {galleryPromptedKey: true, 'ai.consent.v1': true, ...prefs},
      extraOverrides: [aiJobsProvider.overrideWith((ref) => _Jobs(ref, api))],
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

  testWidgets('알약을 누르면 구독 몫·받은 그림·오늘 대화를 나눠 보이고 PRO 는 PRO+ 를 권한다', (tester) async {
    final api = FakeAiApi(balance: 18)
      ..wallet = AiWallet(
        periodLeft: 13,
        periodTotal: 25,
        periodEndsAt: ends,
        bought: 5,
        tier: AiTier.pro,
        chatUsed: 12,
        chatLimit: 50,
      );
    final app = await open(tester, api, pro: true);
    expect(find.text(en.aiCreditBadge(18)), findsOneWidget);
    await tester.tap(key('ai.tab.buyCredits'));
    await settle(tester);
    expect(find.text(en.picturesSheetTitle(18)), findsOneWidget);
    expect(find.text(en.picturesPeriodValue(13, 25)), findsOneWidget);
    expect(find.text(en.picturesPeriodRefill('Jan 27', 25)), findsOneWidget);
    expect(find.text(en.picturesBoughtValue(5)), findsOneWidget);
    expect(find.text(en.picturesChatValue(12, 50)), findsOneWidget);
    expect(find.text(en.picturesChatNote), findsOneWidget);
    expect(find.text(en.picturesUpgradePro), findsOneWidget);
    expect(find.textContaining('credits_'), findsNothing, reason: '묶음은 팔지 않는다');
    await tester.tap(key('pictures.upgrade'));
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, Routes.paywall);
    expect(app.router.state.uri.queryParameters['tier'], 'plus', reason: 'PRO 에겐 PRO+ 를 바로');
  });

  testWidgets('무료면 구독 몫 줄 없이 받은 그림, PRO 를 권하고 결제 화면은 PRO 쪽', (tester) async {
    final api = FakeAiApi(balance: 2);
    final app = await open(tester, api);
    await tester.tap(key('ai.tab.buyCredits'));
    await settle(tester);
    expect(key('pictures.period'), findsNothing);
    expect(find.text(en.picturesBoughtValue(2)), findsOneWidget, reason: '처음 받은 것은 받은 그림');
    expect(key('pictures.chat'), findsNothing, reason: '옛 서버(대화 수 없음)면 지어내지 않는다');
    expect(find.text(en.picturesUpgradeFree), findsOneWidget);
    await tester.tap(key('pictures.upgrade'));
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, Routes.paywall);
    expect(app.router.state.uri.queryParameters['tier'], isNull);
  });

  testWidgets('PRO+ 면 위 플랜이 없어서 권하지 않는다', (tester) async {
    final api = FakeAiApi(balance: 80)
      ..wallet = AiWallet(
        periodLeft: 80,
        periodTotal: 80,
        periodEndsAt: ends,
        tier: AiTier.plus,
        chatUsed: 0,
        chatLimit: 150,
      );
    await open(tester, api, pro: true);
    await tester.tap(key('ai.tab.buyCredits'));
    await settle(tester);
    expect(find.text(en.picturesChatValue(0, 150)), findsOneWidget);
    expect(key('pictures.upgrade'), findsNothing);
    expect(find.text(en.picturesUpgradePro), findsNothing);
  });

  testWidgets('다 떨어지면 말로 돕고 카드에 PRO, 다녀와서 그림이 들어오면 다시 하기로 같은 말을 보낸다', (tester) async {
    final api = FakeAiApi(status: 'done', balance: 0)
      ..reply = '앞머리는 눈썹 바로 아래까지 내리면 잘 어울려요.'
      ..outOfPictures = true;
    final app = await open(tester, api);
    await say(tester, '앞머리 내려 줘', () => find.textContaining('눈썹 바로 아래').evaluate().isNotEmpty);
    expect(key('ai.turn.out.0'), findsOneWidget);
    expect(find.text(en.aiOutOfPicturesTitle), findsOneWidget);
    expect(find.text(en.aiOutOfPicturesBody), findsOneWidget);
    // 결제창을 저절로 띄우지 않는다 — 누를 때만.
    expect(key('pictures.sheet'), findsNothing);
    expect(app.router.state.uri.path, Routes.ai);

    await tester.tap(key('ai.turn.outUp.0'));
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, Routes.paywall);
    api.balance = 25;
    app.router.pop();
    await tester.pumpAndSettle();
    await settle(tester);
    expect(find.text(en.aiOutOfPicturesReady), findsOneWidget, reason: '돌아오면 새로 읽는다');

    api
      ..outOfPictures = false
      ..reply = '내려 봤어요.';
    await tester.tap(key('ai.turn.outRetry.0'));
    await wait(tester, () => find.text('내려 봤어요.').evaluate().isNotEmpty);
    expect([for (final r in api.created) r.prompt], ['앞머리 내려 줘', '앞머리 내려 줘']);
    expect(key('ai.turn.out.1'), findsNothing);
  });

  testWidgets('PRO 가 다 쓰면 카드에 다시 채워지는 날과 PRO+', (tester) async {
    final api = FakeAiApi(status: 'done', balance: 0)
      ..reply = '말로 알려 드릴게요.'
      ..outOfPictures = true
      ..wallet = AiWallet(periodTotal: 25, periodEndsAt: ends, tier: AiTier.pro);
    await open(tester, api, pro: true);
    await say(tester, '앞머리', () => find.text('말로 알려 드릴게요.').evaluate().isNotEmpty);
    expect(find.text(en.aiOutOfPicturesRefill('Jan 27', 25)), findsOneWidget);
    expect(find.text(en.aiOutOfPicturesBody), findsNothing);
    expect(find.text(en.picturesPlusButton), findsOneWidget);
  });

  testWidgets('평생 PRO(기간 몫 없음)가 다 쓰면 무료용 설명 없이 PRO+ 만', (tester) async {
    final api = FakeAiApi(status: 'done', balance: 0)
      ..reply = '말로 알려 드릴게요.'
      ..outOfPictures = true
      ..wallet = const AiWallet(tier: AiTier.pro);
    await open(tester, api, pro: true);
    await say(tester, '앞머리', () => find.text('말로 알려 드릴게요.').evaluate().isNotEmpty);
    expect(find.text(en.aiOutOfPicturesBody), findsNothing, reason: "'PRO로 바꾸면' 은 무료에게만");
    expect(find.text(en.picturesPlusButton), findsOneWidget);
  });

  testWidgets('PRO+ 가 다 쓰면 카드에 날짜만, 위 플랜 단추는 없다', (tester) async {
    final api = FakeAiApi(status: 'done', balance: 0)
      ..reply = '말로 알려 드릴게요.'
      ..outOfPictures = true
      ..wallet = AiWallet(periodTotal: 80, periodEndsAt: ends, tier: AiTier.plus);
    await open(tester, api, pro: true);
    await say(tester, '앞머리', () => find.text('말로 알려 드릴게요.').evaluate().isNotEmpty);
    expect(find.text(en.aiOutOfPicturesRefill('Jan 27', 80)), findsOneWidget);
    expect(key('ai.turn.outUp.0'), findsNothing);
  });

  testWidgets('오늘 대화를 다 쓰면 다시 하기 대신 위 플랜, PRO+ 는 아무것도 권하지 않는다', (tester) async {
    final api = _LimitApi()..wallet = const AiWallet(chatUsed: 10, chatLimit: 10);
    final app = await open(tester, api);
    await say(tester, '안녕', () => key('ai.turn.daily.0').evaluate().isNotEmpty);
    expect(key('ai.turn.again.0'), findsNothing, reason: '다시 해도 같은 답이라');
    await tester.ensureVisible(key('ai.turn.dailyUp.0'));
    await tester.pumpAndSettle();
    await tester.tap(key('ai.turn.dailyUp.0'));
    await tester.pumpAndSettle();
    expect(app.router.state.uri.path, Routes.paywall);
  });

  testWidgets('PRO+ 가 오늘 대화를 다 쓰면 단추 없이 글만', (tester) async {
    final api = _LimitApi()
      ..wallet = const AiWallet(tier: AiTier.plus, chatUsed: 150, chatLimit: 150);
    await open(tester, api, pro: true);
    await say(tester, '안녕', () => key('ai.turn.daily.0').evaluate().isNotEmpty);
    expect(key('ai.turn.dailyUp.0'), findsNothing);
    expect(key('ai.turn.again.0'), findsNothing);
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

  testWidgets('구독 몫을 다 쓰고 받은 그림으로 넘어가면 한 번 알린다', (tester) async {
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

  test('서버 내역·플랜·오늘 대화를 읽고, 없으면 무료·전부 받은 그림으로 본다', () {
    final me = AiMe.fromJson(const {
      'user_id': 'u',
      'credits': 18,
      'plan': 'plus',
      'chat_today': {'used': 7, 'limit': 150},
      'credits_detail': {
        'period_left': 13,
        'period_total': 25,
        'period_ends_at': '2027-01-27T00:00:00Z',
        'bought': 5,
      },
    });
    expect((me.wallet.periodLeft, me.wallet.periodTotal, me.wallet.bought), (13, 25, 5));
    expect(me.wallet.total, 18);
    expect((me.wallet.tier, me.wallet.chatUsed, me.wallet.chatLimit), (AiTier.plus, 7, 150));
    expect(AiTier.parse('pro'), AiTier.pro);
    expect(AiTier.parse('weird'), AiTier.free, reason: '모르는 값은 무료로');
    expect((AiTier.free.next, AiTier.pro.next, AiTier.plus.next), (AiTier.pro, AiTier.plus, null));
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
    final old = AiMe.fromJson(const {'user_id': 'u', 'credits': 7});
    expect((old.wallet.bought, old.wallet.hasPeriod), (7, false));
    expect((old.wallet.tier, old.wallet.chatLimit), (AiTier.free, null));
  });
}
