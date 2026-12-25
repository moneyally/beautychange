import 'package:beautychange/app/analytics_sink.dart';
import 'package:beautychange/core/analytics/debug_sink.dart';
import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/analytics/server_sink.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_ai_api.dart';

/// 이용 통계를 모아 보내기 (ADR 0047).
void main() {
  testWidgets('30초 모아 한 번에, 언제 일어났는지는 지금부터 거꾸로 적어 보낸다', (tester) async {
    final sent = <(String, List<Map<String, Object>>)>[];
    var now = DateTime(2026, 12, 25, 12);
    final sink = ServerAnalyticsSink((s, e) async => sent.add((s, e)), clock: () => now);
    addTearDown(sink.dispose);
    sink.track('session_start', const {});
    now = now.add(const Duration(seconds: 10));
    sink.track('launch_film', const {'action': 'shown'});
    await tester.pump(const Duration(seconds: 29));
    expect(sent, isEmpty);
    now = now.add(const Duration(seconds: 20));
    await tester.pump(const Duration(seconds: 1));
    expect(sent.single.$2, [
      {'name': 'session_start', 'ago_ms': 30000},
      {
        'name': 'launch_film',
        'props': {'action': 'shown'},
        'ago_ms': 20000,
      },
    ]);
    // 비었으면 다시 보내지 않는다.
    await tester.pump(const Duration(minutes: 5));
    expect(sent, hasLength(1));
  });

  testWidgets('많이 모이면 바로, 못 보내면 들고 있다가 다음에 함께', (tester) async {
    var fail = true;
    final sent = <List<Map<String, Object>>>[];
    final sink = ServerAnalyticsSink((_, e) async {
      if (fail) throw const AiApiException('network');
      sent.add(e);
    });
    addTearDown(sink.dispose);
    for (var i = 0; i < ServerAnalyticsSink.full; i++) {
      sink.track('session_start', const {});
    }
    await tester.pump();
    expect(sent, isEmpty);
    fail = false;
    sink.track('onboarding_complete', const {});
    await tester.pump();
    expect(sent.single, hasLength(ServerAnalyticsSink.full + 1));
    expect(sent.single.last['name'], 'onboarding_complete');
  });

  testWidgets('오래 못 보내도 끝없이 쌓지 않고, 한 번에 50개까지만 보낸다', (tester) async {
    var fail = true;
    final sent = <List<Map<String, Object>>>[];
    final sink = ServerAnalyticsSink((_, e) async {
      if (fail) throw const AiApiException('network');
      sent.add(e);
    });
    addTearDown(sink.dispose);
    for (var i = 0; i < 500; i++) {
      sink.track('session_start', const {});
      await tester.pump();
    }
    fail = false;
    for (var i = 0; i < 10; i++) {
      await sink.flush();
    }
    expect(sent.map((e) => e.length), everyElement(lessThanOrEqualTo(ServerAnalyticsSink.batch)));
    expect(sent.fold(0, (n, e) => n + e.length), ServerAnalyticsSink.keep);
  });

  test('번호는 켤 때마다 새로 만든 UUID', () {
    final a = ServerAnalyticsSink.newSession();
    expect(a, matches(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'));
    expect(ServerAnalyticsSink.newSession(), isNot(a));
  });

  testWidgets('출시 빌드이고 서버가 있을 때만 보낸다. 앱을 내리면 남은 것을 보낸다', (tester) async {
    final api = FakeAiApi();
    AnalyticsSink sinkOf({required bool release, AiApi? api}) {
      final p = Provider<AnalyticsSink>((ref) => appAnalyticsSink(ref, release: release));
      final c = ProviderContainer(overrides: [aiApiProvider.overrideWithValue(api)]);
      addTearDown(c.dispose);
      return c.read(p);
    }

    expect(sinkOf(release: false, api: api), isA<DebugAnalyticsSink>());
    expect(sinkOf(release: true), isA<DebugAnalyticsSink>());
    Analytics(sinkOf(release: true, api: api)).onboardingComplete();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pump();
    expect(api.sentEvents.single.$2.single['name'], 'onboarding_complete');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });
}
