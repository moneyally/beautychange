import 'package:beautychange/app/router.dart';
import 'package:beautychange/app/tab_bar.dart';
import 'package:beautychange/features/ai/ai_history.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:beautychange/features/templates/template_shelf.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_ai_api.dart';
import 'support/test_app.dart';

/// AI 탭 서랍 (ADR 0074): 고정됨 · 최근 항목 · 아래 떠 있는 줄.
void main() {
  const key = ValueKey('ai.tab.drawer');
  final drawer = find.byKey(const ValueKey('ai.drawer'));

  Future<TestApp> open(
    WidgetTester tester, {
    List<AiHistoryEntry> history = const [],
  }) async {
    final app = TestApp(
      aiApi: FakeAiApi(),
      history: history,
    );
    await app.pump(tester, location: Routes.ai);
    await tester.tap(find.byKey(key));
    await tester.pumpAndSettle();
    expect(drawer, findsOneWidget);
    return app;
  }

  testWidgets('서랍 단추는 크레딧 알약에 덮이지 않고 정말 눌린다', (tester) async {
    final app = TestApp(aiApi: FakeAiApi(balance: 123456));
    await app.pump(tester, location: Routes.ai);
    final button = find.byKey(key);
    final at = tester.getCenter(button);
    final hit = tester.hitTestOnBinding(at);
    final target = tester.renderObject(button);
    expect(hit.path.any((e) => e.target == target), isTrue, reason: '서랍 단추 위에 다른 것이 덮여 있다');
    // 크레딧 알약은 글자 폭만큼만 — 화면 반을 넘지 않는다.
    final credits = tester.getSize(find.byKey(const ValueKey('ai.tab.credits')));
    expect(
      credits.width,
      lessThan(tester.view.physicalSize.width / tester.view.devicePixelRatio / 2),
    );
  });

  testWidgets('최근 항목은 새 것부터 보이고, 끝난 작업을 누르면 결과로', (tester) async {
    final app = await open(
      tester,
      history: [
        AiHistoryEntry(
          jobId: 'new1',
          template: '',
          createdAt: DateTime.utc(2026, 12, 20),
          status: 'done',
        ),
        AiHistoryEntry(
          jobId: 'old1',
          template: '',
          createdAt: DateTime.utc(2026, 12, 2),
          status: 'failed',
        ),
      ],
    );
    final newer = tester.getTopLeft(find.byKey(const ValueKey('ai.drawer.recent.new1'))).dy;
    final older = tester.getTopLeft(find.byKey(const ValueKey('ai.drawer.recent.old1'))).dy;
    expect(newer, lessThan(older));
    expect(find.textContaining(en.aiHistoryFailed), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ai.drawer.recent.new1')));
    await tester.pumpAndSettle();
    expect(drawer, findsNothing);
    expect(app.router.state.matchedLocation, Routes.aiResult);
  });

  testWidgets('별 표시한 AI 템플릿은 고정됨에 나오고 누르면 그 템플릿으로', (tester) async {
    final app = TestApp(aiApi: FakeAiApi());
    await app.pump(tester, location: Routes.ai);
    final t = app.container.read(aiTemplatesProvider).first;
    app.container.read(templateShelfProvider.notifier).toggleFavorite(aiKey(t.id));
    await tester.tap(find.byKey(key));
    await tester.pumpAndSettle();
    expect(find.text(en.aiDrawerPinnedTitle), findsOneWidget);
    await tester.tap(find.byKey(ValueKey('ai.drawer.pin.${t.id}')));
    await tester.pumpAndSettle();
    expect(app.router.state.matchedLocation, Routes.aiTemplate);
  });

  testWidgets('별이 없으면 고정됨 제목도 없다, 기록이 없으면 비었다고 적는다', (tester) async {
    await open(tester);
    expect(find.text(en.aiDrawerPinnedTitle), findsNothing);
    expect(find.text(en.aiHistoryEmpty), findsOneWidget);
  });

  bool reaches(WidgetTester tester, Finder f) {
    final target = tester.renderObject(f);
    return tester.hitTestOnBinding(tester.getCenter(f)).path.any((e) => e.target == target);
  }

  testWidgets('서랍이 열리면 탭 알약은 숨고, 서랍 아래 단추 셋은 덮이지 않는다', (tester) async {
    final app = await open(tester);
    for (final k in ['ai.drawer.settings', 'ai.drawer.history', 'ai.drawer.new']) {
      expect(reaches(tester, find.byKey(ValueKey(k))), isTrue, reason: '$k 위에 탭 알약이 덮였다');
    }
    expect(app.container.read(tabCoveredProvider), isTrue);
    await tester.tap(find.byKey(const ValueKey('ai.drawer.new')));
    await tester.pumpAndSettle();
    expect(drawer, findsNothing);
    expect(app.container.read(tabCoveredProvider), isFalse, reason: '서랍을 닫으면 알약이 돌아온다');
    expect(reaches(tester, find.byKey(const ValueKey('tab.shutter'))), isTrue);
  });

  testWidgets('설정 단추는 서랍을 닫고 설정으로', (tester) async {
    final app = await open(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ai.drawer.settings')));
    await tester.pumpAndSettle();
    expect(app.router.state.matchedLocation, Routes.settings);
  });

  testWidgets('글씨를 아주 크게 해도 서랍 아래 줄이 넘치지 않는다', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await open(tester);
    expect(tester.takeException(), isNull);
  });
}
