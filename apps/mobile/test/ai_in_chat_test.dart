import 'dart:typed_data';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/l10n/ai_labels.g.dart';
import 'package:beautychange/core/widgets/photo_pick.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_history.dart';
import 'package:beautychange/features/ai/ai_run_line.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:beautychange/features/ai/ai_thread.dart';
import 'package:beautychange/features/ai/prompt_paste.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_ai_api.dart';
import 'support/test_app.dart';

/// 템플릿 [만들기]도 AI 대화창 안에서 바로 만든다 (오너 2026-12-27 '따로 화면 말고 채팅창에서').
/// 사진 줄이기(진짜 그림 풀기)를 건너뛰고 바로 서버에 보낸다. 나머지(묻기·받기)는 진짜 그대로.
class _NoResizeJobs extends AiJobs {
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
      images: [for (final _ in photoPaths) Uint8List(1)],
      clientKey: clientKey,
      variants: variants,
      prompt: prompt,
      consentOther: consentOther,
      answer: answer,
      context: context,
      memory: memory,
    ),
  );
}

Widget _bare(Widget child) => MaterialApp(
  theme: buildTheme(Brightness.light),
  locale: const Locale('en'),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: Center(child: child)),
);

void main() {
  Future<void> waitFor(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 60 && !done(); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<TestApp> make(WidgetTester tester, FakeAiApi api, {String? idSpec}) async {
    final app = TestApp(
      aiApi: api,
      extraPrefs: {galleryPromptedKey: true, 'ai.consent.v1': true},
      extraOverrides: [aiJobsProvider.overrideWith((ref) => _NoResizeJobs(ref, api))],
    )..systemPickResult = '/fake/a.jpg';
    await app.pump(tester, location: Routes.aiTemplateWith('studio_profile', idSpec: idSpec));
    await tester.ensureVisible(find.text(en.aiSlotAddButton).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.aiSlotAddButton).first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(en.aiGenerateButton));
    await tester.tap(find.text(en.aiGenerateButton));
    await tester.pump();
    // 사진 줄이기·올리기는 진짜 시간에 끝난다.
    await waitFor(tester, () => app.router.state.matchedLocation == Routes.ai);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    return app;
  }

  Future<void> finish(WidgetTester tester, TestApp app) async {
    for (var i = 0; i < 20 && app.container.read(aiThreadProvider).any((t) => t.active); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(AiThread.poll);
    }
    await tester.pump();
  }

  testWidgets('템플릿 만들기 → AI 대화창에 그 자리에서 만드는 칸이 생기고, 다 되면 그 칸에 저장·공유', (tester) async {
    final api = FakeAiApi();
    final app = await make(tester, api);
    expect(app.router.state.matchedLocation, Routes.ai, reason: '따로 작업 화면으로 가지 않는다');
    final turn = app.container.read(aiThreadProvider).single;
    expect(turn.status, AiTurnStatus.making);
    expect((api.created.length, turn.jobId != null, turn.template), (1, true, 'studio_profile'));
    expect(turn.prompt, aiTemplateLabel(en, 'studio_profile'), reason: '말 칸에 템플릿 이름');
    expect(find.byKey(ValueKey('ai.run.${turn.id}')), findsOneWidget);
    expect(find.byKey(const ValueKey('ai.run.dots')), findsOneWidget);
    expect(find.text(en.aiAssistantName), findsOneWidget, reason: '소담 이름표');

    api
      ..status = 'done'
      ..results = 1;
    await finish(tester, app);
    final done = app.container.read(aiThreadProvider).single;
    expect(done.status, AiTurnStatus.done);
    expect(done.endedAt, isNotNull);
    expect(find.text(en.aiRunDone), findsOneWidget, reason: '끝나면 접힌 한 줄로');
    expect(find.byKey(const ValueKey('ai.run.dots')), findsNothing, reason: '끝나면 점이 멈춘다');
    expect(find.byKey(ValueKey('ai.turn.save.${done.id}')), findsOneWidget);
    expect(find.byKey(ValueKey('ai.turn.idPhoto.${done.id}')), findsNothing);
  });

  testWidgets('증명사진에서 온 템플릿도 대화가 이어받고, 다 되면 그 칸에 [증명사진으로 맞추기]', (tester) async {
    final api = FakeAiApi();
    final app = await make(tester, api, idSpec: 'resume_3x4');
    expect(app.router.state.matchedLocation, Routes.ai);
    final turn = app.container.read(aiThreadProvider).single;
    expect(turn.idSpec, 'resume_3x4');
    api
      ..status = 'done'
      ..results = 1;
    await finish(tester, app);
    final button = find.byKey(ValueKey('ai.turn.idPhoto.${turn.id}'));
    expect(button, findsOneWidget);
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(app.router.state.matchedLocation, Routes.idPhotoEdit, reason: '결과 사진으로 바로 크기 맞추기');
    expect(app.router.state.uri.queryParameters['spec'], 'resume_3x4');
  });

  group('소담에게 말하기', () {
    Future<TestApp> tab(WidgetTester tester, FakeAiApi api, {List<String>? picks}) async {
      final app = TestApp(
        aiApi: api,
        extraPrefs: {galleryPromptedKey: true, 'ai.consent.v1': true},
        extraOverrides: [aiJobsProvider.overrideWith((ref) => _NoResizeJobs(ref, api))],
      )..systemPicksResult = picks;
      await app.pump(tester);
      app.router.go(Routes.ai);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      return app;
    }

    Future<void> say(WidgetTester tester, String words) async {
      await tester.enterText(find.byKey(const ValueKey('ai.tab.input')), words);
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('ai.tab.send')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('사진 두 장 + 말: 다른 사람 동의를 묻고, 보낸 사진은 격자·말은 말풍선, 소담 한 줄·답이 흐르고 다 되면 결과', (
      tester,
    ) async {
      final api = FakeAiApi();
      final app = await tab(tester, api, picks: ['/fake/a.jpg', '/fake/b.jpg']);
      await tester.tap(find.byKey(const ValueKey('ai.tab.photo')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const ValueKey('ai.plus.photo')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const ValueKey('ai.tab.photoChip.0')), findsOneWidget);
      expect(find.byKey(const ValueKey('ai.tab.photoChip.1')), findsOneWidget);
      expect(app.systemPickMax, aiAgentMaxPhotos, reason: '남은 칸만큼 고른다');

      await say(tester, '둘이 같은 옷 입혀 줘');
      expect(find.text(en.aiOthersConsentTitle), findsOneWidget, reason: '두 장부터는 동의');
      await tester.tap(find.text(en.aiOthersConsentButton));
      await tester.pump();
      await waitFor(tester, () => app.container.read(aiThreadProvider).isNotEmpty);
      await waitFor(tester, () => api.created.isNotEmpty);
      expect(api.created.single.images, hasLength(2));
      expect(api.created.single.consentOther, isTrue);
      expect(api.created.single.template, 'free_edit');

      final turn = app.container.read(aiThreadProvider).single;
      expect(turn.agent, isTrue);
      expect(
        find.byKey(ValueKey('ai.turn.photo.${turn.id}.1')),
        findsOneWidget,
        reason: '보낸 사진 격자',
      );
      api
        ..notes = ['두 사람 옷을 맞추는 중이에요']
        ..reply = '둘 다 **하얀 니트**로 맞춰 볼게요.';
      await tester.pump(AiThread.poll);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(AiThread.poll);
      expect(find.text('두 사람 옷을 맞추는 중이에요'), findsOneWidget, reason: '진행 줄 = 소담이 쓴 마지막 한 줄');
      expect(
        find.byKey(ValueKey('ai.turn.reply.${turn.id}')),
        findsOneWidget,
        reason: '답이 흐르는 중에도 보인다',
      );

      api
        ..status = 'done'
        ..results = 2;
      await finish(tester, app);
      final done = app.container.read(aiThreadProvider).single;
      expect(
        find.byKey(ValueKey('ai.turn.result.${done.id}.1')),
        findsOneWidget,
        reason: '결과 두 장 격자',
      );
      expect(find.text(en.aiSaveAllButton), findsOneWidget);
    });

    testWidgets('물어보기만 하면 그림 없이 답만: 답했어요 · 저장 없음 · 보관함에 안 남는다', (tester) async {
      final api = FakeAiApi(status: 'done')..reply = '긴 머리에는 **웨이브**가 잘 어울려요.';
      final app = await tab(tester, api);
      await say(tester, '나 무슨 머리 어울려?');
      await waitFor(tester, () => api.created.isNotEmpty);
      expect(api.created.single.images, isEmpty, reason: '사진 없이도 보낸다');
      await finish(tester, app);
      final turn = app.container.read(aiThreadProvider).single;
      expect(turn.status, AiTurnStatus.done);
      expect(find.text(en.aiRunAnswered), findsOneWidget);
      expect(find.byKey(ValueKey('ai.turn.save.${turn.id}')), findsNothing);
      expect(find.byKey(ValueKey('ai.turn.replyCopy.${turn.id}')), findsOneWidget);
      expect(app.container.read(aiHistoryProvider), isEmpty);
    });

    testWidgets('하루 횟수를 다 쓰면 무엇이 안 됐는지와 언제 되는지 말한다', (tester) async {
      final api = _DailyLimitApi();
      final app = await tab(tester, api);
      await say(tester, '안녕');
      await waitFor(tester, () => app.container.read(aiThreadProvider).any((t) => !t.active));
      expect(find.text(en.aiDailyLimitTitle), findsOneWidget);
      expect(find.text(en.picturesChatNote), findsOneWidget, reason: '언제 다시 되는지');
      expect(find.text(en.aiRunFailed), findsNothing, reason: '고장처럼 보이지 않게');
    });

    testWidgets('붙여넣기: 복사한 사진이면 사진으로 붙고, 다섯째 장은 넣지 않고 알린다', (tester) async {
      final api = FakeAiApi();
      var n = 0;
      final app = TestApp(
        aiApi: api,
        extraPrefs: {galleryPromptedKey: true, 'ai.consent.v1': true},
        clipboardImage: () async => Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1]),
        extraOverrides: [
          pastedPhotoStoreProvider.overrideWithValue((b) async => '/fake/pasted-${n++}.png'),
        ],
      );
      await app.pump(tester);
      app.router.go(Routes.ai);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      for (var i = 0; i < aiAgentMaxPhotos; i++) {
        await tester.tap(find.byKey(const ValueKey('ai.paste')));
        await tester.pump();
        await tester.pump();
      }
      for (var i = 0; i < aiAgentMaxPhotos; i++) {
        expect(find.byKey(ValueKey('ai.tab.photoChip.$i')), findsOneWidget);
      }
      await tester.tap(find.byKey(const ValueKey('ai.paste')));
      await tester.pump();
      await tester.pump();
      expect(find.text(en.aiPhotosMaxToast(aiAgentMaxPhotos)), findsOneWidget);
      expect(n, aiAgentMaxPhotos, reason: '넘친 장은 파일로 두지도 않는다');
      await tester.pump(const Duration(milliseconds: 400)); // 입력창이 다 커진 뒤
      await tester.tap(find.byKey(const ValueKey('ai.tab.photoRemove.1')));
      await tester.pump();
      expect(find.byKey(const ValueKey('ai.tab.photoChip.${aiAgentMaxPhotos - 1}')), findsNothing);
    });

    testWidgets('붙여넣은 것이 사진 형식이 아니면 붙이지 않고 알린다', (tester) async {
      final app = TestApp(
        aiApi: FakeAiApi(),
        extraPrefs: {galleryPromptedKey: true, 'ai.consent.v1': true},
        clipboardImage: () async => Uint8List.fromList([1, 2, 3]),
      );
      await app.pump(tester);
      app.router.go(Routes.ai);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const ValueKey('ai.paste')));
      await tester.pump();
      await tester.pump();
      expect(find.text(en.aiPasteImageFailedToast), findsOneWidget);
      expect(find.byKey(const ValueKey('ai.tab.photoChip.0')), findsNothing);
    });
  });

  test('사진 형식은 머리 몇 바이트로 (서버가 받는 png·jpg·webp 만)', () {
    expect(photoExtOf(Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0])), 'png');
    expect(photoExtOf(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0])), 'jpg');
    expect(
      photoExtOf(Uint8List.fromList([0x52, 0x49, 0x46, 0x46, 0, 0, 0, 0, 0x57, 0x45, 0x42, 0x50])),
      'webp',
    );
    expect(
      photoExtOf(Uint8List.fromList([0x47, 0x49, 0x46, 0x38])),
      isNull,
      reason: 'gif 는 서버가 안 받는다',
    );
    expect(photoExtOf(Uint8List(0)), isNull);
  });

  group('진행 줄', () {
    final t0 = DateTime(2026, 12, 27, 9);
    AiTurn turn({DateTime? queued, DateTime? drawing, DateTime? ended, AiTurnStatus? status}) =>
        AiTurn(
          id: 1,
          photos: const ['/fake/a.jpg'],
          prompt: 'x',
          clientKey: 'k',
          status: status ?? (queued == null ? AiTurnStatus.sending : AiTurnStatus.making),
          sentAt: t0,
          queuedAt: queued,
          drawingAt: drawing,
          endedAt: ended,
        );

    test('지금 단계는 실제 시각으로만: 보내기 → 차례 기다리기 → 하기 → 끝', () {
      expect(aiRunCurrent(turn()), AiRunStep.send);
      expect(aiRunCurrent(turn(queued: t0)), AiRunStep.queue);
      expect(aiRunCurrent(turn(queued: t0, drawing: t0)), AiRunStep.work);
      expect(
        aiRunCurrent(turn(queued: t0, drawing: t0, ended: t0, status: AiTurnStatus.done)),
        isNull,
      );
    });

    test('첫 줄 글: 소담 한 줄 → 없으면 단계 (소담은 생각하는 중, 템플릿은 그리는 중) → 끝나면 결과', () {
      final working = turn(queued: t0, drawing: t0);
      expect(aiRunTitle(en, working), en.aiRunDrawing);
      expect(aiRunTitle(en, working.copyWith(notes: ['앞머리를 보는 중'])), '앞머리를 보는 중');
      final agent = AiTurn(
        id: 2,
        photos: const [],
        prompt: 'x',
        clientKey: 'k',
        status: AiTurnStatus.making,
        sentAt: t0,
        queuedAt: t0,
        drawingAt: t0,
        agent: true,
      );
      expect(aiRunTitle(en, agent), en.aiRunThinking);
      final done = turn(queued: t0, drawing: t0, ended: t0, status: AiTurnStatus.done);
      expect(aiRunTitle(en, done), en.aiRunDone);
      expect(aiRunTitle(en, done, answered: true), en.aiRunAnswered);
    });

    test('걸린 시간은 1분 아래면 초, 넘으면 분·초', () {
      expect(aiRunElapsed(en, t0, t0.add(const Duration(seconds: 12))), en.aiRunSeconds(12));
      expect(aiRunElapsed(en, t0, t0.add(const Duration(seconds: 75))), en.aiRunMinutes(1, 15));
      expect(aiRunElapsed(en, t0, null), '');
    });

    testWidgets('누르면 시트가 올라와 단계·한 줄·생각·넣은 사진을 보이고, 밀어 내리면 닫힌다', (tester) async {
      final api = FakeAiApi()
        ..notes = ['얼굴 방향을 맞추는 중이에요']
        ..thinking = '앞머리 길이를 먼저 보고 있어요.';
      final app = TestApp(aiApi: api, extraPrefs: {'ai.consent.v1': true});
      await app.pump(tester);
      app.container
          .read(aiThreadProvider.notifier)
          .adopt(
            jobId: 'j1',
            template: 'free_edit',
            photos: const ['/fake/a.jpg', '/fake/b.jpg'],
            prompt: 'x',
            sentAt: DateTime.now(),
          );
      app.router.go(Routes.ai);
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 400));
      final t = app.container.read(aiThreadProvider).single;
      expect(find.text('얼굴 방향을 맞추는 중이에요'), findsOneWidget);
      await tester.tap(find.byKey(ValueKey('ai.run.${t.id}')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byKey(ValueKey('ai.run.sheet.${t.id}')), findsOneWidget);
      for (final s in AiRunStep.values) {
        expect(find.byKey(ValueKey('ai.run.step.${s.name}')), findsOneWidget);
      }
      expect(find.byKey(const ValueKey('ai.run.note.0')), findsOneWidget);
      expect(find.byKey(ValueKey('ai.run.thinking.${t.id}')), findsOneWidget);
      expect(find.text(en.aiRunInput), findsOneWidget);
      // 생각이 더 오면 열어 둔 시트도 따라 바뀐다.
      api.thinking = '배경은 그대로 두기로 했어요.';
      await tester.pump(AiThread.poll);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(AiThread.poll);
      expect(find.text('배경은 그대로 두기로 했어요.'), findsOneWidget);
      await tester.fling(find.text('배경은 그대로 두기로 했어요.'), const Offset(0, 600), 1500);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byKey(ValueKey('ai.run.sheet.${t.id}')), findsNothing, reason: '밀어 내리면 닫힌다');
    });

    testWidgets('소담이 한 줄을 안 주면 지어내지 않고 단계 이름만', (tester) async {
      await tester.pumpWidget(_bare(AiRunLine(turn: turn(queued: t0))));
      expect(find.text(en.aiRunQueued), findsOneWidget);
    });
  });
}

/// 소담 하루 횟수를 다 쓴 서버.
class _DailyLimitApi extends FakeAiApi {
  @override
  Future<AiJob> create(AiJobRequest req) async => throw const AiApiException('daily_limit', 429);
}
