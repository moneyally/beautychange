// 그림 장수 화면 찍기 (디자인 점검용, ADR 0076): 남은 그림 판 · 다 떨어짐 카드 · 사고 난 뒤 · 넘어갈 때 한 줄.
//   flutter test test_shots/ai_pictures_shot_test.dart --update-goldens [--dart-define=SHOT_DARK=true]
import 'dart:io';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_history.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:beautychange/features/ai/ai_thread.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test/support/fake_ai_api.dart';
import '../test/support/test_app.dart';

const _dark = bool.fromEnvironment('SHOT_DARK');

class _Seed extends AiThread {
  new(this.turns);

  final List<AiTurn> turns;

  @override
  List<AiTurn> build() => turns;
}

void main() {
  setUpAll(() async {
    Future<void> load(String family, List<String> files) async {
      final loader = FontLoader(family);
      for (final f in files) {
        final bytes = File(f).readAsBytesSync();
        loader.addFont(Future.syncValue(ByteData.sublistView(bytes)));
      }
      await loader.load();
    }

    await load('MaterialIcons', [
      '${Platform.environment['FLUTTER_ROOT'] ?? '/opt/flutter'}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);
    await load('Pretendard', [
      for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) 'assets/fonts/Pretendard-$w.otf',
    ]);
    await load('GowunBatang', ['assets/fonts/decor/GowunBatang.ttf']);
  });

  final root = Directory.current.path;
  final photo = '$root/assets/ai_covers/cafe_snap.webp';
  final ends = DateTime(2027, 1, 27, 9);
  AiTurn out() => AiTurn(
    id: 0,
    photos: [photo],
    prompt: '앞머리 내려 줘',
    clientKey: 'k',
    status: AiTurnStatus.done,
    jobId: 'j0',
    agent: true,
    reply: '지금은 그림이 없어서 말로 알려 드릴게요. 앞머리는 **눈썹 바로 아래**까지 내리고, 가운데를 살짝 갈라 주면 얼굴이 부드러워 보여요.',
    outOfPictures: true,
  );
  AiTurn made() => AiTurn(
    id: 0,
    photos: [photo],
    prompt: '노을 지는 하늘로 바꿔 줘',
    clientKey: 'k',
    status: AiTurnStatus.done,
    jobId: 'j',
    agent: true,
    reply: '하늘을 노을빛으로 바꿨어요.',
    walletNote: AiWalletNote.fewLeft,
  );

  Future<TestApp> open(
    WidgetTester tester, {
    required List<AiTurn> turns,
    required int balance,
    AiWallet? wallet,
    bool pro = false,
  }) async {
    tester.platformDispatcher.localesTestValue = const [Locale('ko', 'KR')];
    tester.platformDispatcher.localeTestValue = const Locale('ko', 'KR');
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetDevicePixelRatio);
    final billing = FakeBilling();
    if (pro) billing.now = const Entitlements(isPro: true);
    final app = TestApp(
      settings: const AppSettings(
        onboardingDone: true,
        birthYear: 1998,
        themeMode: _dark ? AppThemeMode.dark : AppThemeMode.light,
      ),
      aiApi: FakeAiApi(balance: balance)..wallet = wallet,
      billing: billing,
      history: [
        AiHistoryEntry(
          jobId: 'j',
          template: 'free_edit',
          createdAt: DateTime(2026, 12, 25),
          paths: [photo],
          status: 'done',
        ),
      ],
      extraOverrides: [aiThreadProvider.overrideWith(() => _Seed(turns))],
    );
    await app.pump(tester);
    app.router.go(Routes.ai);
    await tester.pump();
    await tester.binding.setSurfaceSize(const Size(390, 844));
    await settle(tester);
    return app;
  }

  Future<void> shot(WidgetTester tester, String name) async {
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('out/$name${_dark ? '_dark' : ''}.png'),
    );
    await tester.pumpWidget(const SizedBox());
  }

  testWidgets('pics_1_sheet', (tester) async {
    await open(
      tester,
      turns: const [],
      balance: 18,
      pro: true,
      wallet: AiWallet(
        periodLeft: 13,
        periodTotal: 25,
        periodEndsAt: ends,
        bought: 5,
        tier: AiTier.pro,
        chatUsed: 12,
        chatLimit: 50,
      ),
    );
    await tester.tap(find.byKey(const ValueKey('ai.tab.buyCredits')));
    await settle(tester);
    await shot(tester, 'pics_1_sheet');
  });

  testWidgets('pics_2_sheet_free', (tester) async {
    await open(
      tester,
      turns: const [],
      balance: 2,
      wallet: const AiWallet(bought: 2, chatUsed: 3, chatLimit: 10),
    );
    await tester.tap(find.byKey(const ValueKey('ai.tab.buyCredits')));
    await settle(tester);
    await shot(tester, 'pics_2_sheet_free');
  });

  testWidgets('pics_3_out', (tester) async {
    await open(tester, turns: [out()], balance: 0);
    await shot(tester, 'pics_3_out');
  });

  testWidgets('pics_4_out_pro', (tester) async {
    await open(
      tester,
      turns: [out()],
      balance: 0,
      pro: true,
      wallet: AiWallet(periodTotal: 25, periodEndsAt: ends, tier: AiTier.pro),
    );
    await shot(tester, 'pics_4_out_pro');
  });

  testWidgets('pics_5_ready', (tester) async {
    await open(tester, turns: [out()], balance: 10);
    await shot(tester, 'pics_5_ready');
  });

  testWidgets('pics_7_daily', (tester) async {
    await open(
      tester,
      turns: [
        const AiTurn(
          id: 0,
          photos: [],
          prompt: '앞머리 어떻게 잘라',
          clientKey: 'k',
          status: AiTurnStatus.failed,
          problem: AiProblem.dailyLimit,
          agent: true,
        ),
      ],
      balance: 0,
      wallet: const AiWallet(chatUsed: 10, chatLimit: 10),
    );
    await shot(tester, 'pics_7_daily');
  });

  testWidgets('pics_8_paywall', (tester) async {
    final app = await open(tester, turns: const [], balance: 2);
    app.router.go(Routes.paywallFor(EvTrigger.creditsEmpty));
    await settle(tester);
    // 상품이 늦게 들어오면 단추 글자색이 바뀌는 중일 수 있다 — 다 바뀐 뒤 찍는다.
    await tester.pump(const Duration(seconds: 1));
    await shot(tester, 'pics_8_paywall');
  });

  testWidgets('pics_9_paywall_plus', (tester) async {
    final app = await open(tester, turns: const [], balance: 2);
    app.router.go(Routes.paywallFor(EvTrigger.creditsEmpty, plus: true));
    await settle(tester);
    // 상품이 늦게 들어오면 단추 글자색이 바뀌는 중일 수 있다 — 다 바뀐 뒤 찍는다.
    await tester.pump(const Duration(seconds: 1));
    await shot(tester, 'pics_9_paywall_plus');
  });

  testWidgets('pics_6_note', (tester) async {
    await open(tester, turns: [made()], balance: 3, pro: true);
    await shot(tester, 'pics_6_note');
  });
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await tester.pump(const Duration(milliseconds: 60));
  }
}
