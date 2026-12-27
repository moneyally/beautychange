import 'dart:math' as math;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/testing.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/widgets/photo_pick.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_history.dart';
import 'package:beautychange/features/ai/ai_job_page.dart';
import 'package:beautychange/features/ai/ai_result_page.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:beautychange/features/templates/templates_page.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_ai_api.dart';
import 'support/test_app.dart';

AiHistoryEntry _entry(String job, {String status = 'done', List<String>? paths}) => AiHistoryEntry(
  jobId: job,
  template: 'studio_profile',
  createdAt: DateTime.utc(2026),
  paths: paths ?? (status == 'done' ? ['/fake/$job-0.png', '/fake/$job-1.png'] : const []),
  status: status,
);

void main() {
  group('보이기', () {
    testWidgets('서버 주소가 없는 빌드에서는 템플릿 탭에 AI 묶음이 보이지 않는다', (tester) async {
      final app = TestApp();
      await app.pump(tester, location: Routes.templates);
      expect(find.byType(AiCoverCard), findsNothing);
      expect(find.byTooltip(en.aiHistoryTitle), findsNothing);
      expect(
        find.byKey(const ValueKey('templates.scope.mine')),
        findsNothing,
        reason: '내 작품은 AI 가 있을 때만',
      );
    });

    testWidgets('서버가 있으면 AI 묶음이 보이고 카드를 누르면 사진 넣는 화면이 열린다', (tester) async {
      final app = TestApp(aiApi: FakeAiApi());
      await app.pump(tester);
      app.router.go(Routes.templates);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('templates.card.ai:studio_profile')), findsOneWidget);
      await tester.tap(find.text(en.aiTplStudioProfile).first);
      await tester.pumpAndSettle();
      expect(find.text(en.aiGenerateButton), findsOneWidget);
    });

    testWidgets('묶음 칩을 고르면 그 묶음 카드만 남는다', (tester) async {
      final app = TestApp(aiApi: FakeAiApi());
      await app.pump(tester);
      app.router.go(Routes.templates);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('templates.categories')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('templates.sheet.ai:couple')));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(InputChip, en.aiTplCatCouple), findsOneWidget);
      final couple = builtInAiTemplates.where((t) => t.category == 'couple').length;
      final others = builtInAiTemplates.where((t) => t.category != 'couple');
      expect(couple, greaterThan(0));
      expect(find.text(en.aiTplStudioProfile), findsNothing);
      expect(others, isNotEmpty);
    });

    testWidgets('어른에게는 템플릿이 모두 보인다', (tester) async {
      final app = TestApp(aiApi: FakeAiApi());
      await app.pump(tester);
      final listed = builtInAiTemplates.where((t) => t.listed);
      expect(app.container.read(aiTemplatesProvider), hasLength(listed.length));
      expect(builtInAiTemplates.length, greaterThan(listed.length), reason: '말로 고치기는 목록 밖');
      expect(app.container.read(aiFreeEditProvider)?.id, 'free_edit');
    });
  });

  group('만드는 중', () {
    testWidgets('작업이 실패하면 실패 문구와 다시 만들기가 보이고 묻기를 멈춘다', (tester) async {
      final api = FakeAiApi(status: 'failed', error: 'failed');
      final app = TestApp(
        aiApi: api,
        history: [_entry('job-1', status: 'pending')],
      );
      await app.pump(tester, location: Routes.aiJobWith('job-1'));
      await tester.pump(AiJobPage.poll * 3);
      expect(find.text(en.aiFailed), findsOneWidget);
      expect(find.text(en.aiRegenerate), findsOneWidget);
      final calls = api.jobCalls;
      await tester.pump(AiJobPage.poll * 3);
      expect(api.jobCalls, calls);
      expect(app.analytics.named('ai_job_fail'), hasLength(1));
    });

    testWidgets('사진 문제로 막히면 다른 사진을 넣으라고 말한다', (tester) async {
      final api = FakeAiApi(status: 'failed', error: 'blocked');
      final app = TestApp(
        aiApi: api,
        history: [_entry('job-1', status: 'pending')],
      );
      await app.pump(tester, location: Routes.aiJobWith('job-1'));
      await tester.pump(AiJobPage.poll);
      expect(find.text(en.aiBlockedSafety), findsOneWidget);
    });

    testWidgets('진행 중이면 계속 묻고 오래 걸리면 보관함 안내를 더한다', (tester) async {
      final api = FakeAiApi();
      final app = TestApp(aiApi: api);
      await app.pump(tester);
      app.router.go(Routes.aiJobWith('job-1'));
      await tester.pump();
      await tester.pump(BcMotion.sheet);
      expect(find.byType(AiWorkingVisual), findsOneWidget);
      expect(find.text(en.aiWorkingLong), findsNothing);
      await tester.pump(AiJobPage.longAfter + AiJobPage.poll * 2);
      expect(api.jobCalls, greaterThan(3));
      expect(find.text(en.aiWorkingLong), findsOneWidget);
    });

    testWidgets('가운데 칸은 그림 한가운데, 그림은 받은 자리를 다 채운다', (tester) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          // 만드는 중 화면처럼: 높이는 정해져 있고 너비는 '이만큼까지' (세로 줄 안의 Expanded).
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 300, minHeight: 500, maxHeight: 500),
              child: const AiWorkingVisual(),
            ),
          ),
        ),
      );
      final visual = tester.getRect(find.byType(AiWorkingVisual));
      expect(visual.size, const Size(300, 500));
      final tile = tester.getRect(find.byKey(const ValueKey('ai.working.tile')));
      expect((tile.center - visual.center).distance, lessThan(0.5));
      final field = find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is AiWorkingPainter,
      );
      expect(tester.getSize(field), const Size(300, 500));
    });

    testWidgets('동작 줄이기를 켜면 만드는 중 그림이 멈춰 있다', (tester) async {
      await tester.pumpWidget(
        const MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: Directionality(textDirection: TextDirection.ltr, child: AiWorkingVisual()),
        ),
      );
      AiWorkingPainter painter() => tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((w) => w.painter)
          .whereType<AiWorkingPainter>()
          .single;
      final before = painter().t;
      await tester.pump(AiWorkingVisual.period ~/ 2);
      expect(painter().t, before);
    });

    test('둘레 모양은 한 바퀴에 한 번씩 진해지고, 저마다 다른 때에 깜박인다', () {
      final shapes = AiWorkingPainter.shapes(const Size(390, 600));
      expect(shapes.length, greaterThan(60), reason: '화면을 채울 만큼');
      for (final s in shapes.take(30)) {
        var best = 0.0;
        var worst = 1.0;
        for (var i = 0; i < 100; i++) {
          final v = AiWorkingPainter.twinkle(s.phase, i / 100);
          expect(v, inInclusiveRange(0.25, 1));
          best = math.max(best, v);
          worst = math.min(worst, v);
        }
        expect(best, greaterThan(0.99));
        expect(worst, lessThan(0.26));
      }
      expect({for (final s in shapes) (s.phase * 10).floor()}.length, greaterThan(5));
      expect({for (final s in shapes) s.kind}.length, AiWorkingPainter.kinds);
    });

    test('빛은 가운데에서 바깥으로 퍼져 나간다 (먼 모양일수록 늦게 진해진다)', () {
      const size = Size(390, 600);
      final center = size.center(Offset.zero);
      final shapes = AiWorkingPainter.shapes(size);
      double avgPhase(bool Function(double r) pick) {
        final f = [
          for (final s in shapes)
            if (pick((s.at - center).distance)) s.phase,
        ];
        return f.reduce((a, b) => a + b) / f.length;
      }

      final outer = size.shortestSide / 2;
      final near = avgPhase((r) => r < outer * 0.5);
      final mid = avgPhase((r) => r >= outer * 0.55 && r < outer * 0.7);
      final far = avgPhase((r) => r > outer * 0.8);
      expect(near, lessThan(mid));
      expect(mid, lessThan(far));
    });

    test('가운데 칸 자리는 비워 두고, 바깥으로 갈수록 흐려지며, 같은 크기면 늘 같은 그림', () {
      const size = Size(390, 600);
      final center = size.center(Offset.zero);
      final hole = AiWorkingPainter.tileFor(size) * 0.9;
      final shapes = AiWorkingPainter.shapes(size);
      for (final s in shapes) {
        expect((s.at - center).distance, greaterThanOrEqualTo(hole));
        // 둥글게 퍼진다: 짧은 변 반지름을 넘지 않는다 (네모난 판이 아니게).
        expect((s.at - center).distance, lessThanOrEqualTo(size.shortestSide / 2));
        expect(s.fade, inInclusiveRange(0.06, 1));
      }
      double avg(bool Function(double r) pick) {
        final f = [
          for (final s in shapes)
            if (pick((s.at - center).distance)) s.fade,
        ];
        return f.reduce((a, b) => a + b) / f.length;
      }

      expect(avg((r) => r > 150), lessThan(avg((r) => r < 100)));
      expect(AiWorkingPainter.shapes(size), same(shapes));
      expect(AiWorkingPainter.tileFor(const Size(210, 280)), inInclusiveRange(44, 72));
    });
  });

  group('결과', () {
    testWidgets('저장을 누르면 고른 장을 사진첩에 넣고 저장했다고 말한다', (tester) async {
      final app = TestApp(aiApi: FakeAiApi(), history: [_entry('job-1')]);
      await app.pump(tester, location: Routes.aiResultWith('job-1'));
      await tester.drag(find.byType(PageView), const Offset(-400, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.aiSaveButton));
      await tester.pumpAndSettle();
      expect(app.media.saved, ['/fake/job-1-1.png']);
      expect(find.text(en.aiSavedToast), findsOneWidget);
    });

    testWidgets('사진첩에 못 넣으면 저장했다고 말하지 않는다', (tester) async {
      final app = TestApp(
        aiApi: FakeAiApi(),
        media: FakeMediaLibrary(failWith: EngineErrorCode.unknown),
        history: [_entry('job-1')],
      );
      await app.pump(tester, location: Routes.aiResultWith('job-1'));
      await tester.tap(find.text(en.aiSaveButton));
      await tester.pumpAndSettle();
      expect(find.text(en.aiSavedToast), findsNothing);
      expect(find.text(en.aiSaveFailedToast), findsOneWidget);
    });

    testWidgets('깔린 앱 바로가기를 누르면 그 앱으로 고른 장을 보낸다', (tester) async {
      final sharer = FakeSharer(targets: const [ShareTarget.kakaotalk, ShareTarget.telegram]);
      final app = TestApp(aiApi: FakeAiApi(), sharer: sharer, history: [_entry('job-1')]);
      await app.pump(tester, location: Routes.aiResultWith('job-1'));
      expect(find.text(en.shareKakaoTalk), findsOneWidget);
      await tester.tap(find.text(en.shareTelegram));
      await tester.pumpAndSettle();
      expect(sharer.shared.single.target, ShareTarget.telegram);
      expect(sharer.shared.single.path, '/fake/job-1-0.png');
      await tester.tap(find.text(en.aiShareButton));
      await tester.pumpAndSettle();
      expect(sharer.shared.last.target, isNull);
      expect(app.analytics.named('share_tap'), hasLength(2));
    });

    testWidgets('신고하면 이유와 장 번호를 보내고 그 장만 숨긴다 (앱을 나가지 않고)', (tester) async {
      final api = FakeAiApi();
      final app = TestApp(aiApi: api, history: [_entry('job-1')]);
      await app.pump(tester, location: Routes.aiResultWith('job-1'));
      await tester.drag(find.byType(PageView), const Offset(-400, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(en.aiReportTooltip));
      await tester.pumpAndSettle();
      final send = find.byKey(const ValueKey('ai.report.send'));
      expect(tester.widget<FilledButton>(send).onPressed, isNull, reason: '이유를 골라야 보낼 수 있다');
      await tester.tap(find.byKey(const ValueKey('ai.report.violent')));
      await tester.enterText(find.byKey(const ValueKey('ai.report.note')), '  무서워요 ');
      await tester.pump();
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(api.reports.single, ('job-1', 1, 'violent', '무서워요'));
      expect(find.text(en.aiReportDoneToast), findsOneWidget);
      final left = app.container.read(aiHistoryProvider).single;
      expect(left.paths, ['/fake/job-1-0.png']);
    });

    testWidgets('신고를 못 보내면 결과를 숨기지 않고 다시 하라고 말한다', (tester) async {
      final api = FakeAiApi()..reportError = const AiApiException('network');
      final app = TestApp(aiApi: api, history: [_entry('job-1')]);
      await app.pump(tester, location: Routes.aiResultWith('job-1'));
      await tester.tap(find.byTooltip(en.aiReportTooltip));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('ai.report.other')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('ai.report.send')));
      await tester.pumpAndSettle();
      expect(find.text(en.aiReportFailedToast), findsOneWidget);
      expect(app.container.read(aiHistoryProvider).single.paths, hasLength(2));
    });

    testWidgets('마지막 남은 장을 신고하면 기록째 지우고 결과 화면을 닫는다', (tester) async {
      final api = FakeAiApi();
      final app = TestApp(
        aiApi: api,
        history: [
          _entry('job-1', paths: ['/fake/job-1-0.png']),
        ],
      );
      await app.pump(tester, location: Routes.aiResultWith('job-1'));
      await tester.tap(find.byTooltip(en.aiReportTooltip));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('ai.report.sexual')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('ai.report.send')));
      await tester.pumpAndSettle();
      expect(api.reports.single.$3, 'sexual');
      expect(app.container.read(aiHistoryProvider), isEmpty);
      expect(find.byType(AiResultPage), findsNothing);
    });

    test('바로가기마다 분석 대상이 따로 있다', () {
      expect({
        for (final t in ShareTarget.values) shareTargetEvent(t),
      }, hasLength(ShareTarget.values.length));
      expect(EvTarget.values, contains(EvTarget.system));
    });
  });

  group('보관함', () {
    testWidgets('열면 만드는 중인 작업을 물어 끝난 것을 실패로 바꾼다', (tester) async {
      final api = FakeAiApi(status: 'failed', error: 'failed');
      final app = TestApp(
        aiApi: api,
        history: [
          _entry('job-1', status: 'pending'),
          _entry('job-2'),
        ],
      );
      await app.pump(tester, location: Routes.aiHistory);
      expect(api.jobCalls, 1);
      expect(find.textContaining(en.aiHistoryFailed), findsOneWidget);
    });

    testWidgets('다 된 결과를 누르면 결과 화면이 열린다', (tester) async {
      final app = TestApp(aiApi: FakeAiApi(), history: [_entry('job-2')]);
      await app.pump(tester, location: Routes.aiHistory);
      await tester.tap(find.textContaining(en.aiTplStudioProfile));
      await tester.pumpAndSettle();
      expect(find.text(en.aiSaveButton), findsOneWidget);
    });

    testWidgets('비어 있으면 빈 안내가 보인다', (tester) async {
      final app = TestApp(aiApi: FakeAiApi());
      await app.pump(tester, location: Routes.aiHistory);
      expect(find.text(en.aiHistoryEmpty), findsOneWidget);
    });
  });

  group('동의', () {
    testWidgets('동의한 뒤에만 설정에 끄는 스위치가 보이고 끄면 사라진다', (tester) async {
      final app = TestApp(aiApi: FakeAiApi(), extraPrefs: {'ai.consent.v1': true});
      await app.pump(tester, location: Routes.settings);
      final toggle = find.byKey(const ValueKey('settings.aiConsent'));
      await tester.scrollUntilVisible(toggle, 200, scrollable: find.byType(Scrollable).last);
      await Scrollable.ensureVisible(tester.element(toggle), alignment: 0.5);
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(app.container.read(aiConsentProvider), isFalse);
      expect(toggle, findsNothing);
    });

    testWidgets('사진을 다 넣고 만들기를 누르면 먼저 동의를 묻고, 나중에를 누르면 보내지 않는다', (tester) async {
      final api = FakeAiApi();
      final app = TestApp(aiApi: api, extraPrefs: {galleryPromptedKey: true})
        ..systemPickResult = '/fake/a.jpg';
      await app.pump(tester, location: Routes.aiTemplateWith('studio_profile'));
      await tester.ensureVisible(find.text(en.aiSlotAddButton).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.aiSlotAddButton).first);
      await tester.pumpAndSettle();
      expect(app.systemPicks, 1);
      final generate = find.text(en.aiGenerateButton);
      await tester.ensureVisible(generate);
      await tester.tap(generate);
      await tester.pumpAndSettle();
      expect(find.text(en.aiConsentTitle), findsOneWidget);
      await tester.tap(find.text(en.commonLater));
      await tester.pumpAndSettle();
      expect(api.created, isEmpty);
    });
  });
}
