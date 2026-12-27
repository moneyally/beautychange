import 'dart:typed_data';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/l10n/ai_labels.g.dart';
import 'package:beautychange/core/widgets/photo_pick.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_run_line.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:beautychange/features/ai/ai_thread.dart';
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
  }) => api.create(
    AiJobRequest(
      template: template.id,
      images: [for (final _ in photoPaths) Uint8List(1)],
      clientKey: clientKey,
      variants: variants,
      prompt: prompt,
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
    final want = idSpec == null ? Routes.ai : Routes.aiJob;
    for (var i = 0; i < 60 && app.router.state.matchedLocation != want; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    return app;
  }

  testWidgets('템플릿 만들기 → AI 대화창에 그 자리에서 만드는 칸이 생기고, 다 되면 그 칸에 저장·공유', (tester) async {
    final api = FakeAiApi();
    final app = await make(tester, api);
    expect(app.router.state.matchedLocation, Routes.ai, reason: '따로 작업 화면으로 가지 않는다');
    final turn = app.container.read(aiThreadProvider).single;
    expect(turn.status, AiTurnStatus.making);
    expect((api.created.length, turn.jobId != null), (1, true));
    expect(turn.prompt, aiTemplateLabel(en, 'studio_profile'), reason: '말 칸에 템플릿 이름');
    expect(find.byKey(ValueKey('ai.run.${turn.id}')), findsOneWidget);
    expect(find.byKey(const ValueKey('ai.run.dots')), findsOneWidget);

    api
      ..status = 'done'
      ..results = 1;
    for (var i = 0; i < 20 && app.container.read(aiThreadProvider).single.active; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(AiThread.poll);
    }
    final done = app.container.read(aiThreadProvider).single;
    expect(done.status, AiTurnStatus.done);
    expect(done.endedAt, isNotNull);
    await tester.pump();
    expect(find.text(en.aiRunDone), findsOneWidget, reason: '끝나면 접힌 한 줄로');
    expect(find.byKey(const ValueKey('ai.run.dots')), findsNothing, reason: '끝나면 점이 멈춘다');
  });

  testWidgets('증명사진에서 온 템플릿은 크기 맞추기가 있어 예전처럼 작업 화면으로', (tester) async {
    final app = await make(tester, FakeAiApi(), idSpec: 'resume_3x4');
    expect(app.router.state.matchedLocation, Routes.aiJob);
    expect(app.container.read(aiThreadProvider), isEmpty);
  });

  group('진행 줄', () {
    final t0 = DateTime(2026, 12, 27, 9);
    AiTurn turn({DateTime? queued, DateTime? drawing, DateTime? ended, AiTurnStatus? status}) =>
        AiTurn(
          id: 1,
          photo: '/fake/a.jpg',
          prompt: 'x',
          clientKey: 'k',
          status: status ?? (queued == null ? AiTurnStatus.sending : AiTurnStatus.making),
          sentAt: t0,
          queuedAt: queued,
          drawingAt: drawing,
          endedAt: ended,
        );

    test('지금 단계는 실제 시각으로만: 보내기 → 차례 기다리기 → 그리기 → 끝', () {
      expect(aiRunCurrent(turn()), AiRunStep.send);
      expect(aiRunCurrent(turn(queued: t0)), AiRunStep.queue);
      expect(aiRunCurrent(turn(queued: t0, drawing: t0)), AiRunStep.draw);
      expect(
        aiRunCurrent(turn(queued: t0, drawing: t0, ended: t0, status: AiTurnStatus.done)),
        isNull,
      );
    });

    test('걸린 시간은 1분 아래면 초, 넘으면 분·초', () {
      expect(aiRunElapsed(en, t0, t0.add(const Duration(seconds: 12))), en.aiRunSeconds(12));
      expect(aiRunElapsed(en, t0, t0.add(const Duration(seconds: 75))), en.aiRunMinutes(1, 15));
      expect(aiRunElapsed(en, t0, null), '');
    });

    testWidgets('서버(AI)가 쓴 한 줄이 있으면 첫 줄이 그 말이고, 펼치면 단계·한 줄·넣은 사진이 보인다', (tester) async {
      final t = turn(queued: t0, drawing: t0).copyWith(notes: ['얼굴 방향을 맞추는 중']);
      await tester.pumpWidget(_bare(AiRunLine(turn: t)));
      expect(find.text('얼굴 방향을 맞추는 중'), findsOneWidget);
      expect(find.byKey(const ValueKey('ai.run.steps.1')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('ai.run.1')));
      await tester.pump(const Duration(milliseconds: 300));
      for (final s in AiRunStep.values) {
        expect(find.byKey(ValueKey('ai.run.step.${s.name}')), findsOneWidget);
      }
      expect(find.byKey(const ValueKey('ai.run.note.0')), findsOneWidget);
      expect(find.text(en.aiRunInput), findsOneWidget);
    });

    testWidgets('서버가 한 줄을 안 주면 지어내지 않고 단계 이름만', (tester) async {
      await tester.pumpWidget(_bare(AiRunLine(turn: turn(queued: t0))));
      expect(find.text(en.aiRunQueued), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ai.run.1')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const ValueKey('ai.run.note.0')), findsNothing);
    });
  });
}
