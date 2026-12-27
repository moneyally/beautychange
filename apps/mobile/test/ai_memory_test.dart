import 'dart:typed_data';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/widgets/photo_pick.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_memory.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:beautychange/features/ai/ai_thread.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
    AiJobRequest(
      template: template.id,
      images: const [],
      clientKey: clientKey,
      prompt: prompt,
      context: context,
      memory: memory,
    ),
  );
}

void main() {
  Finder key(String k) => find.byKey(ValueKey(k));

  Future<ProviderContainer> box({bool on = true, List<String> notes = const []}) async {
    final now = DateTime.now().toIso8601String();
    SharedPreferences.setMockInitialValues({
      'ai.memory_on.v1': on,
      'ai.memory.v1':
          '[${notes.map((n) => '{"text":"$n","saved":"$now","used":"$now"}').join(',')}]',
    });
    final c = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(await SharedPreferences.getInstance()),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  List<String> texts(ProviderContainer c) => [
    for (final n in c.read(aiMemoryProvider).notes) n.text,
  ];

  test('뽑은 취향을 적는다: 고칠 줄은 바꾸고, 잊을 줄은 지우고, 같은 줄은 한 번만', () async {
    final c = await box(notes: ['긴 머리를 좋아함', '핑크를 좋아함', '웨이브를 좋아함']);
    await c
        .read(aiMemoryProvider.notifier)
        .apply(
          const [AiRemember(text: '단발을 좋아함', replaces: '긴 머리를 좋아함'), AiRemember(text: '웨이브를 좋아함')],
          ['핑크를 좋아함'],
        );
    expect(texts(c), ['단발을 좋아함', '웨이브를 좋아함'], reason: '다시 들은 줄은 새로 적힌다');
    // 다시 읽어도 그대로 (폰에 저장).
    final again = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(await SharedPreferences.getInstance()),
      ],
    );
    addTearDown(again.dispose);
    expect(texts(again), ['단발을 좋아함', '웨이브를 좋아함']);
  });

  test('꺼져 있으면 안 적고 안 보낸다, 끄면 적어 둔 것도 지운다', () async {
    final off = await box(on: false, notes: ['단발을 좋아함']);
    expect(off.read(aiMemoryProvider).sendable, isEmpty);
    await off.read(aiMemoryProvider.notifier).apply(const [AiRemember(text: '핑크를 좋아함')], []);
    expect(texts(off), isEmpty);

    final on = await box(notes: ['단발을 좋아함']);
    expect(on.read(aiMemoryProvider).sendable, ['단발을 좋아함']);
    await on.read(aiMemoryProvider.notifier).setOn(on: false);
    expect(texts(on), isEmpty);
    await on.read(aiMemoryProvider.notifier).setOn(on: true);
    expect(texts(on), isEmpty, reason: '다시 켜도 지운 것은 돌아오지 않는다');
  });

  test('넘치면 오래 안 쓴 것부터 빼고, 오래 안 쓴 줄은 저절로 지워진다', () async {
    final c = await box(notes: [for (var i = 0; i < aiMemoryMax; i++) '취향 $i']);
    final n = c.read(aiMemoryProvider.notifier)
      ..now = () => DateTime.now().add(const Duration(days: 1));
    await n.apply(const [AiRemember(text: '새 취향')], []);
    expect(texts(c), hasLength(aiMemoryMax));
    expect(texts(c), contains('새 취향'));

    final old = DateTime.now().subtract(const Duration(days: aiMemoryDays + 1)).toIso8601String();
    final fresh = DateTime.now().toIso8601String();
    SharedPreferences.setMockInitialValues({
      'ai.memory_on.v1': true,
      'ai.memory.v1':
          '[{"text":"오래됨","saved":"$old","used":"$old"},{"text":"최근","saved":"$fresh","used":"$fresh"}]',
    });
    final later = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(await SharedPreferences.getInstance()),
      ],
    );
    addTearDown(later.dispose);
    expect(texts(later), ['최근']);
  });

  test('소담에게 같이 보낸 줄은 쓴 날이 오늘로 바뀌어 다시 60일을 산다', () async {
    final c = await box(notes: ['단발을 좋아함']);
    final soon = DateTime.now().add(const Duration(days: aiMemoryDays - 1));
    final n = c.read(aiMemoryProvider.notifier)..now = () => soon;
    await n.used();
    final note = c.read(aiMemoryProvider).notes.single;
    expect(note.used, soon);
    expect(note.saved.isBefore(soon), isTrue, reason: '처음 적은 날은 그대로');
    // 폰에도 바뀐 날로 적혀 있다.
    final again = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(await SharedPreferences.getInstance()),
      ],
    );
    addTearDown(again.dispose);
    expect(again.read(aiMemoryProvider).notes.single.used, soon);
  });

  group('대화 화면', () {
    Future<void> wait(WidgetTester tester, bool Function() done) async {
      for (var i = 0; i < 40 && !done(); i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump(AiThread.poll);
      }
      await tester.pump(const Duration(milliseconds: 400));
      expect(done(), isTrue);
    }

    Future<(TestApp, FakeAiApi)> said(WidgetTester tester, {required bool on}) async {
      final api = FakeAiApi(status: 'done')
        ..reply = '좋아요, 다음에도 단발로 해 볼게요.'
        ..remember = const [AiRemember(text: '앞머리 있는 단발을 좋아함')];
      final now = DateTime.now().toIso8601String();
      final month = DateTime.now().subtract(const Duration(days: 30)).toIso8601String();
      final app = TestApp(
        aiApi: api,
        extraPrefs: {
          galleryPromptedKey: true,
          'ai.consent.v1': true,
          'ai.memory_on.v1': on,
          'ai.memory.v1': '[{"text":"핑크를 좋아함","saved":"$now","used":"$month"}]',
        },
        extraOverrides: [aiJobsProvider.overrideWith((ref) => _Jobs(ref, api))],
      );
      await app.pump(tester);
      app.router.go(Routes.ai);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.enterText(key('ai.tab.input'), '나는 앞머리 있는 단발이 좋아');
      await tester.pump();
      await tester.tap(key('ai.tab.send'));
      await wait(tester, () => find.textContaining('다음에도 단발로').evaluate().isNotEmpty);
      return (app, api);
    }

    testWidgets('켜 두면 적어 둔 것을 같이 보내고, 새 취향은 바로 적고 한 줄로 알린다', (tester) async {
      final (app, api) = await said(tester, on: true);
      expect(api.created.single.memory, ['핑크를 좋아함']);
      expect(key('ai.turn.memory.0'), findsOneWidget);
      expect(find.text(en.aiTurnRemembered('앞머리 있는 단발을 좋아함')), findsOneWidget);
      final c = ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
      expect(
        [for (final n in c.read(aiMemoryProvider).notes) n.text],
        ['핑크를 좋아함', '앞머리 있는 단발을 좋아함'],
      );
      final pink = c.read(aiMemoryProvider).notes.first;
      expect(
        DateTime.now().difference(pink.used).inMinutes,
        lessThan(1),
        reason: '같이 보낸 줄은 쓴 날이 오늘이 된다',
      );
      // 누르면 소담 기억 화면.
      await tester.tap(key('ai.turn.memory.0'));
      await tester.pumpAndSettle();
      expect(key('aiMemory.list'), findsOneWidget);
      expect(find.text('앞머리 있는 단발을 좋아함'), findsOneWidget);
      await tester.tap(key('aiMemory.remove.0'));
      await tester.pump();
      expect(find.text('핑크를 좋아함'), findsNothing);
    });

    testWidgets('꺼져 있으면 안 보내고, 기억해 둘지 묻고 동의하면 그때 적는다', (tester) async {
      final (_, api) = await said(tester, on: false);
      expect(api.created.single.memory, isEmpty);
      expect(key('ai.turn.memoryOffer.0'), findsOneWidget);
      await tester.tap(key('ai.turn.memoryYes.0'));
      await tester.pumpAndSettle();
      expect(find.text(en.aiMemoryConsentTitle), findsOneWidget, reason: '켜기 전에 한 번 묻는다');
      await tester.tap(find.text(en.aiMemoryConsentAccept).last);
      await tester.pumpAndSettle();
      expect(key('ai.turn.memory.0'), findsOneWidget);
      expect(key('ai.turn.memoryOffer.0'), findsNothing);
      final c = ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
      expect(c.read(aiMemoryProvider).on, isTrue);
      expect([for (final n in c.read(aiMemoryProvider).notes) n.text], ['앞머리 있는 단발을 좋아함']);
    });

    testWidgets('설정에서 끄면 한 번 묻고 적어 둔 것까지 지운다', (tester) async {
      final now = DateTime.now().toIso8601String();
      final app = TestApp(
        aiApi: FakeAiApi(status: 'done'),
        extraPrefs: {
          'ai.memory_on.v1': true,
          'ai.memory.v1': '[{"text":"단발을 좋아함","saved":"$now","used":"$now"}]',
        },
      );
      await app.pump(tester);
      app.router.go(Routes.settings);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(key('settings.aiMemory'), 200);
      await tester.ensureVisible(key('settings.aiMemory'));
      await tester.pumpAndSettle();
      await tester.tap(key('settings.aiMemory'));
      await tester.pumpAndSettle();
      expect(find.text('단발을 좋아함'), findsOneWidget);
      await tester.tap(key('aiMemory.on'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.aiMemoryOffConfirm));
      await tester.pumpAndSettle();
      expect(find.text('단발을 좋아함'), findsNothing);
      final c = ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
      expect(c.read(aiMemoryProvider).on, isFalse);
    });
  });
}
