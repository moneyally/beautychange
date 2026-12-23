// 세션 시작(session_start)·기기 등급(perf_tier) 분석.
import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/analytics/session_tracker.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/test_app.dart';

void main() {
  test('켤 때 한 번, 30분 넘게 비웠다 돌아오면 새 세션 (잠깐 다녀오면 그대로)', () {
    final sink = RecordingSink();
    var now = DateTime(2026, 12, 23, 10);
    final t = SessionTracker(Analytics(sink), clock: () => now)
      ..start()
      ..start(); // 두 번 불러도 한 번
    expect(sink.named('session_start'), hasLength(1));

    t.left();
    now = now.add(const Duration(minutes: 5));
    t.returned();
    expect(sink.named('session_start'), hasLength(1));

    t.left();
    now = now.add(const Duration(minutes: 29));
    t.left(); // 밖에 있는 동안 또 불려도 처음 나간 때로 잰다
    now = now.add(const Duration(minutes: 2));
    t.returned();
    expect(sink.named('session_start'), hasLength(2));

    t.returned(); // 나간 적 없이 돌아옴 = 그대로
    expect(sink.named('session_start'), hasLength(2));
  });

  testWidgets('앱을 켜면 세션 시작과 기기 등급을 보내고, 오래 숨었다 보이면 다시 세션', (tester) async {
    final app = TestApp();
    await app.pump(tester);
    expect(app.analytics.named('session_start'), hasLength(1));
    expect(app.analytics.named('perf_tier').single['tier'], isIn(['q1', 'q2', 'q3']));

    final tracker = app.container.read(sessionTrackerProvider);
    expect(tracker.timeout, const Duration(minutes: 30));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    // 가짜 시계가 아니라 실제 시간이라 바로 돌아온 것 = 새 세션 아님.
    expect(app.analytics.named('session_start'), hasLength(1));
  });
}
