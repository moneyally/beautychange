import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/testing.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_history.dart';
import 'package:beautychange/features/ai/ai_thread.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_ai_api.dart';
import 'support/test_app.dart';

const Map<String, Object> _consent = {'ai.consent.v1': true};

AiHistoryEntry _entry(String job, String status, {String template = 'studio_profile'}) =>
    AiHistoryEntry(
      jobId: job,
      template: template,
      createdAt: DateTime.utc(2026),
      paths: status == 'done' ? ['/fake/$job-0.png'] : const [],
      status: status,
    );

/// 공유 창을 열지 못하는 기기.
class _BrokenSharer extends FakeSharer {
  @override
  Future<bool> share(String path, {String mime = 'image/png', ShareTarget? target}) async =>
      throw const EngineException(EngineErrorCode.busy);
}

/// 이 작업을 모르는 서버 (로그아웃·다른 계정).
class _LostApi extends FakeAiApi {
  @override
  Future<AiJob> job(String id) async => throw const AiApiException('not_found', 404);
}

/// 만드는 중 화면은 계속 움직여서 정해진 만큼만 흘린다.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  group('보관함 지우기', () {
    testWidgets('확인하면 기록이 사라지고 알린다, 취소하면 그대로', (tester) async {
      final app = TestApp(
        aiApi: FakeAiApi(),
        extraPrefs: _consent,
        history: [_entry('j1', 'done'), _entry('j2', 'failed')],
      );
      await app.pump(tester, location: Routes.aiHistory);
      await tester.tap(find.byKey(const ValueKey('ai.history.delete.j1')));
      await tester.pumpAndSettle();
      expect(find.text(en.aiHistoryDeleteTitle), findsOneWidget);
      await tester.tap(find.text(en.commonCancel));
      await tester.pumpAndSettle();
      expect(app.container.read(aiHistoryProvider), hasLength(2));

      await tester.tap(find.byKey(const ValueKey('ai.history.delete.j1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.aiHistoryDeleteButton));
      await tester.pumpAndSettle();
      expect(app.container.read(aiHistoryProvider).map((e) => e.jobId), ['j2']);
      expect(find.text(en.aiHistoryDeletedToast), findsOneWidget);
    });

    testWidgets('만드는 중인 기록에는 지우기 버튼이 없다', (tester) async {
      final app = TestApp(
        aiApi: FakeAiApi(),
        extraPrefs: _consent,
        history: [_entry('j3', 'pending')],
      );
      await app.pump(tester, location: Routes.aiHistory);
      expect(find.byKey(const ValueKey('ai.history.delete.j3')), findsNothing);
    });
  });

  group('지금 계정으로 못 찾는 작업', () {
    testWidgets('계속 만드는 중으로 두지 않고 지울 수 있다', (tester) async {
      final app = TestApp(
        aiApi: _LostApi(),
        extraPrefs: _consent,
        history: [_entry('j1', 'pending')],
      );
      await app.pump(tester, location: Routes.aiHistory);
      expect(app.container.read(aiHistoryProvider).single.status, 'missing');
      expect(find.textContaining(en.aiHistoryPending), findsNothing);
      expect(find.byKey(const ValueKey('ai.history.delete.j1')), findsOneWidget);
    });

    testWidgets('만든 계정으로 돌아오면 보관함을 열 때 다시 받는다', (tester) async {
      final app = TestApp(
        aiApi: FakeAiApi(status: 'failed'),
        extraPrefs: _consent,
        history: [_entry('j1', 'missing')],
      );
      await app.pump(tester, location: Routes.aiHistory);
      expect(app.container.read(aiHistoryProvider).single.status, 'failed');
    });

    testWidgets('만드는 중인 칸을 누르면 대화가 이어받고, 못 찾으면 까닭을 말한다 (돌려줬다고 하지 않는다)', (tester) async {
      final app = TestApp(aiApi: _LostApi(), extraPrefs: _consent);
      await app.pump(tester);
      // 보관함을 열기 전에 못 찾음으로 바뀌지 않게, 대화로 바로 붙인다 (보관함 칸이 하는 일과 같다).
      app.container
          .read(aiThreadProvider.notifier)
          .adopt(
            jobId: 'j1',
            template: 'studio_profile',
            photos: const [],
            prompt: en.aiTplStudioProfile,
            sentAt: DateTime.now(),
          );
      app.router.go(Routes.ai);
      await _settle(tester);
      expect(find.text(en.aiMissing), findsOneWidget);
      expect(find.text(en.aiFailed), findsNothing);
    });
  });

  group('실패 뒤 다시 만들기', () {
    testWidgets('보관함에서 만드는 중인 칸 → 대화 → 실패하면 [다시]는 그 템플릿 화면으로 (소담에게 보내지 않는다)', (tester) async {
      final api = FakeAiApi();
      final app = TestApp(aiApi: api, extraPrefs: _consent, history: [_entry('j9', 'pending')]);
      await app.pump(tester, location: Routes.aiHistory);
      await tester.tap(find.textContaining(en.aiTplStudioProfile));
      await _settle(tester);
      expect(app.router.state.matchedLocation, Routes.ai);
      final turn = app.container.read(aiThreadProvider).single;
      expect((turn.jobId, turn.template), ('j9', 'studio_profile'));
      api
        ..status = 'failed'
        ..error = 'failed';
      await tester.pump(AiThread.poll);
      await tester.pump(AiThread.poll);
      expect(app.container.read(aiThreadProvider).single.status, AiTurnStatus.failed);
      await tester.tap(find.byKey(ValueKey('ai.turn.again.${turn.id}')));
      await _settle(tester);
      expect(app.router.state.matchedLocation, Routes.aiTemplate);
      expect(app.router.state.uri.queryParameters['id'], 'studio_profile');
      expect(api.created, isEmpty, reason: '대화에서 템플릿 작업을 새로 보내지 않는다');
    });

    testWidgets('보관함 실패 칸: 목록 템플릿은 그 템플릿 화면, 지우기·말로 고치기는 AI 탭 (마스크·말 없이 보내지 않게)', (tester) async {
      AiHistoryEntry failed(String job, String template) =>
          _entry(job, 'failed', template: template);
      final app = TestApp(
        aiApi: FakeAiApi(),
        extraPrefs: _consent,
        history: [failed('e1', 'erase'), failed('s1', 'studio_profile')],
      );
      await app.pump(tester, location: Routes.aiHistory);
      await tester.tap(find.textContaining(en.aiTplErase));
      await tester.pumpAndSettle();
      expect(app.router.state.matchedLocation, Routes.ai);

      app.router.go(Routes.aiHistory);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining(en.aiTplStudioProfile));
      await tester.pumpAndSettle();
      expect(app.router.state.uri.toString(), Routes.aiTemplateWith('studio_profile'));
    });
  });

  testWidgets('공유가 안 되면 저장 실패가 아니라 공유 실패라고 알린다', (tester) async {
    final app = TestApp(
      aiApi: FakeAiApi(),
      sharer: _BrokenSharer(),
      extraPrefs: _consent,
      history: [_entry('j1', 'done')],
    );
    await app.pump(tester, location: Routes.aiResultWith('j1'));
    await tester.tap(find.text(en.aiShareButton));
    await tester.pumpAndSettle();
    expect(find.text(en.aiShareFailedToast), findsOneWidget);
    expect(find.text(en.aiSaveFailedToast), findsNothing);
  });
}
