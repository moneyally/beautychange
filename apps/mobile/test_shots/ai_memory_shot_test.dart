// 소담 기억 화면 찍기 (디자인 점검용): 대화 속 한 줄 · 기억 화면 · 켜기 전 묻는 창.
//   flutter test test_shots/ai_memory_shot_test.dart --update-goldens [--dart-define=SHOT_DARK=true]
import 'dart:io';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/features/ai/ai_memory.dart';
import 'package:beautychange/features/ai/ai_thread.dart';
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
  });

  final root = Directory.current.path;
  final photo = '$root/assets/ai_covers/cafe_snap.webp';
  AiTurn said({required bool remembered}) => AiTurn(
    id: 0,
    photos: [photo],
    prompt: '나는 앞머리 있는 단발이 좋아. 이 사진도 그렇게 해 줘',
    clientKey: 'k',
    status: AiTurnStatus.done,
    jobId: 'j',
    agent: true,
    reply: '앞머리 살린 단발로 바꿔 봤어요. 길이는 턱선에 맞췄어요.',
    remember: const [AiRemember(text: '앞머리 있는 단발을 좋아함')],
    remembered: remembered,
  );
  final now = DateTime.now();
  String notes(List<(String, int)> rows) =>
      '[${rows.map((r) {
        final d = now.subtract(Duration(days: r.$2)).toIso8601String();
        return '{"text":"${r.$1}","saved":"$d","used":"$d"}';
      }).join(',')}]';

  Future<TestApp> open(
    WidgetTester tester, {
    required List<AiTurn> turns,
    required bool on,
    String saved = '[]',
  }) async {
    tester.platformDispatcher.localesTestValue = const [Locale('ko', 'KR')];
    tester.platformDispatcher.localeTestValue = const Locale('ko', 'KR');
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetDevicePixelRatio);
    final app = TestApp(
      settings: const AppSettings(
        onboardingDone: true,
        birthYear: 1998,
        themeMode: _dark ? AppThemeMode.dark : AppThemeMode.light,
      ),
      aiApi: FakeAiApi(),
      extraPrefs: {'ai.memory_on.v1': on, 'ai.memory.v1': saved},
      extraOverrides: [aiThreadProvider.overrideWith(() => _Seed(turns))],
    );
    await app.pump(tester);
    await tester.binding.setSurfaceSize(const Size(390, 844));
    return app;
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> shot(WidgetTester tester, String name) async {
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('out/$name${_dark ? '_dark' : ''}.png'),
    );
    await tester.pumpWidget(const SizedBox());
  }

  testWidgets('mem_1_remembered', (tester) async {
    final app = await open(tester, turns: [said(remembered: true)], on: true);
    app.router.go(Routes.ai);
    await settle(tester);
    await shot(tester, 'mem_1_remembered');
  });

  testWidgets('mem_2_offer', (tester) async {
    final app = await open(tester, turns: [said(remembered: false)], on: false);
    app.router.go(Routes.ai);
    await settle(tester);
    await shot(tester, 'mem_2_offer');
  });

  testWidgets('mem_3_consent', (tester) async {
    final app = await open(tester, turns: [said(remembered: false)], on: false);
    app.router.go(Routes.ai);
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('ai.turn.memoryYes.0')));
    await settle(tester);
    await shot(tester, 'mem_3_consent');
  });

  testWidgets('mem_4_page', (tester) async {
    final app = await open(
      tester,
      turns: const [],
      on: true,
      saved: notes([
        ('앞머리 있는 단발을 좋아함', 0),
        ('쿨톤이라 핑크 립을 좋아함', 3),
        ('진한 화장은 싫어함', 12),
        ('사진은 필름 느낌을 좋아함', 30),
      ]),
    );
    app.router.go(Routes.aiMemory);
    await settle(tester);
    await shot(tester, 'mem_4_page');
  });

  testWidgets('mem_5_empty', (tester) async {
    final app = await open(tester, turns: const [], on: false);
    app.router.go(Routes.aiMemory);
    await settle(tester);
    await shot(tester, 'mem_5_empty');
  });
}
