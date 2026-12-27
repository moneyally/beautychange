import 'dart:typed_data';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/widgets/photo_pick.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_ask_card.dart';
import 'package:beautychange/features/ai/ai_composer.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:beautychange/features/ai/ai_thread.dart';
import 'package:beautychange/features/ai/prompt_paste.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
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
  }) => api.create(
    AiJobRequest(
      template: template.id,
      images: [for (final _ in photoPaths) Uint8List(1)],
      clientKey: clientKey,
      variants: variants,
      prompt: prompt,
      consentOther: consentOther,
      answer: answer,
    ),
  );
}

const _cards = [
  AiAsk(
    question: '앞머리는 어떤 느낌이 좋아요?',
    options: [
      AiAskOption(label: '시스루', detail: '이마가 살짝 보이게'),
      AiAskOption(label: '풀뱅'),
    ],
  ),
  AiAsk(
    question: '색도 바꿀까요?',
    options: [
      AiAskOption(label: '갈색'),
      AiAskOption(label: '그대로'),
    ],
  ),
];

void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  final card = find.byKey(const ValueKey('ai.ask.card'));

  Future<void> wait(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 40 && !done(); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(AiThread.poll);
    }
    await tester.pump(const Duration(milliseconds: 400));
    expect(done(), isTrue);
  }

  /// 말 하나 보내면 소담이 카드 두 장으로 되묻는 데까지.
  Future<(TestApp, FakeAiApi)> asked(WidgetTester tester) async {
    final api = FakeAiApi(status: 'done')
      ..ask = _cards
      ..reply = '하나만 여쭤볼게요.';
    final app = TestApp(
      aiApi: api,
      extraPrefs: {galleryPromptedKey: true, 'ai.consent.v1': true},
      extraOverrides: [
        aiJobsProvider.overrideWith((ref) => _Jobs(ref, api)),
        clipboardImageProvider.overrideWithValue(() async => null),
      ],
    );
    await app.pump(tester);
    app.router.go(Routes.ai);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.enterText(find.byKey(const ValueKey('ai.tab.input')), '앞머리 해 줘');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('ai.tab.send')));
    await wait(tester, () => card.evaluate().isNotEmpty);
    return (app, api);
  }

  test('카드 답은 앞 말 + 질문마다 고른 것, 서버 말 상한 안 (답은 다 남기고 앞 말을 줄인다)', () {
    final p = aiAnswerPrompt('앞머리 해 줘', [('앞머리는?', '시스루'), ('색은?', '갈색')]);
    expect(p, startsWith('앞머리 해 줘'));
    expect(p, contains('- 앞머리는? → 시스루'));
    expect(p, contains('- 색은? → 갈색'));
    final long = aiAnswerPrompt('가' * 600, [('q' * 60, 'a' * aiAskTypedMax)]);
    expect(long.characters.length, lessThanOrEqualTo(aiPromptMaxChars));
    expect(long, contains('a' * aiAskTypedMax), reason: '답은 잘리지 않는다');
    expect(long, contains('…'), reason: '앞 말을 줄였다는 표시');
  });

  test('서버 카드 글을 받을 때 질문 없는 장·고를 것 하나뿐인 장은 버린다', () {
    final got = AiAsk.listFrom([
      {
        'question': '앞머리?',
        'options': [
          {'label': '시스루', 'detail': '살짝'},
          {'label': '풀뱅'},
        ],
      },
      {
        'question': '',
        'options': [
          {'label': 'a'},
          {'label': 'b'},
        ],
      },
      {
        'question': '하나뿐',
        'options': [
          {'label': 'a'},
        ],
      },
      'x',
    ]);
    expect(got, hasLength(1));
    expect(got.single.options.first, const AiAskOption(label: '시스루', detail: '살짝'));
    expect(AiAsk.listFrom(null), isEmpty);
  });

  testWidgets('소담이 물으면 입력창 자리에 카드: 소담이 쓴 질문·고를 것, 밀어서 넘기고, 고른 답을 같은 말 뒤에 붙여 보낸다', (tester) async {
    final (app, api) = await asked(tester);
    final first = app.container.read(aiThreadProvider).single;
    expect(first.ask, _cards);
    expect(find.byType(AiComposer), findsNothing, reason: '카드가 입력창 자리를 쓴다');
    expect(find.text(en.aiRunAsked), findsOneWidget);
    expect(find.text('하나만 여쭤볼게요.'), findsOneWidget);
    expect(find.text(en.aiAskPage(1, 2)), findsOneWidget);
    expect(find.text('이마가 살짝 보이게'), findsOneWidget);
    final next = find.byKey(const ValueKey('ai.ask.next'));
    expect(tester.widget<FilledButton>(next).onPressed, isNull, reason: '고르기 전엔 못 넘긴다');

    await tester.tap(find.byKey(const ValueKey('ai.ask.option.0.0')));
    await tester.pump();
    await tester.tap(next);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('색도 바꿀까요?'), findsOneWidget);
    expect(find.text(en.aiAskSendButton), findsOneWidget, reason: '마지막 장은 보내기');

    // 오른쪽으로 밀면 앞 장, 왼쪽으로 밀면 다시 뒤 장. 고른 것은 남아 있다.
    await tester.fling(find.text('색도 바꿀까요?'), const Offset(300, 0), 1500);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('앞머리는 어떤 느낌이 좋아요?'), findsOneWidget);
    expect(tester.widget<FilledButton>(next).onPressed, isNotNull, reason: '고른 것이 남아 있다');
    await tester.fling(find.text('앞머리는 어떤 느낌이 좋아요?'), const Offset(-300, 0), 1500);
    await tester.pump(const Duration(milliseconds: 400));

    // 둘째는 직접 쓴다.
    await tester.enterText(find.byKey(const ValueKey('ai.ask.type.1')), '애쉬 브라운');
    await tester.pump();
    api.ask = const [];
    await tester.tap(next);
    await tester.pump(const Duration(milliseconds: 400));

    final sent = api.created.last;
    expect(api.created, hasLength(2));
    expect(sent.answer, isTrue, reason: '서버가 또 묻지 않게');
    expect(sent.prompt, startsWith('앞머리 해 줘'));
    expect(sent.prompt, contains('→ 시스루'));
    expect(sent.prompt, contains('→ 애쉬 브라운'));
    final turns = app.container.read(aiThreadProvider);
    expect(turns.first.askClosed, isTrue);
    expect(turns.last.prompt, '시스루 · 애쉬 브라운', reason: '말풍선엔 고른 것만');
    expect(card, findsNothing);
    expect(find.byType(AiComposer), findsOneWidget);
  });

  testWidgets('✕ 로 닫으면 입력창이 돌아오고, [답하기]로 다시 연다. 모두 건너뛰면 보내지 않는다', (tester) async {
    final (app, api) = await asked(tester);
    final id = app.container.read(aiThreadProvider).single.id;
    await tester.tap(find.byKey(const ValueKey('ai.ask.close')));
    await tester.pump(const Duration(milliseconds: 400));
    expect(card, findsNothing);
    expect(find.byType(AiComposer), findsOneWidget);
    await tester.tap(find.byKey(ValueKey('ai.turn.askOpen.$id')));
    await tester.pump(const Duration(milliseconds: 400));
    expect(card, findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ai.ask.skip')));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const ValueKey('ai.ask.skip')));
    await tester.pump(const Duration(milliseconds: 400));
    expect(card, findsNothing);
    expect(api.created, hasLength(1), reason: '아무것도 안 골랐으면 보내지 않는다');
    expect(find.text('색도 바꿀까요?'), findsOneWidget, reason: '닫은 뒤엔 물은 것을 대화에 남긴다');
  });

  testWidgets('카드에 답한 말을 [다시]로 보내면 서버엔 같은 긴 말·답 표시를 그대로', (tester) async {
    final (app, api) = await asked(tester);
    api
      ..ask = const []
      ..reply = '알겠어요.';
    await tester.tap(find.byKey(const ValueKey('ai.ask.option.0.1')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('ai.ask.next')));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const ValueKey('ai.ask.skip')));
    await wait(
      tester,
      () => api.created.length == 2 && !app.container.read(aiThreadProvider).last.active,
    );
    final answered = app.container.read(aiThreadProvider).last;
    expect(answered.prompt, '풀뱅');
    await tester.tap(find.byKey(ValueKey('ai.turn.again.${answered.id}')));
    await wait(tester, () => api.created.length == 3);
    expect(api.created.last.prompt, api.created[1].prompt);
    expect(api.created.last.answer, isTrue);
    expect(app.container.read(aiThreadProvider).last.prompt, '풀뱅');
  });
}
