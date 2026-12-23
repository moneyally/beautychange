import 'dart:async';

import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/device/device_tier.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 세션 시작(session_start)과 기기 등급(perf_tier) 보내기.
///
/// 세션 = 앱을 켰을 때, 또는 [timeout](30분) 넘게 밖에 있다가 돌아왔을 때. 30분은 Firebase·GA4 기본
/// 세션 시간과 같다 (Android setSessionTimeoutDuration 기본 1800000ms, iOS setSessionTimeoutInterval 1800초).
/// 기기 등급은 앱을 켤 때 한 번 (기기가 바뀌지 않으니).
class SessionTracker {
  new(this._analytics, {DateTime Function()? clock, this.timeout = const Duration(minutes: 30)})
    : _clock = clock ?? DateTime.now;

  final Analytics _analytics;
  final DateTime Function() _clock;
  final Duration timeout;
  DateTime? _awaySince;
  bool _started = false;

  void start() {
    if (_started) return;
    _started = true;
    _analytics.sessionStart();
  }

  /// 앱이 화면에서 사라짐 (홈으로·다른 앱).
  void left() => _awaySince ??= _clock();

  /// 다시 보임. 오래 비웠으면 새 세션.
  void returned() {
    final away = _awaySince;
    _awaySince = null;
    if (away != null && _clock().difference(away) >= timeout) _analytics.sessionStart();
  }
}

/// 앱 뿌리에서 한 번 읽으면 세션을 시작하고 앱 상태를 따라간다.
final sessionTrackerProvider = Provider<SessionTracker>((ref) {
  final analytics = ref.read(analyticsProvider);
  final tracker = SessionTracker(analytics)..start();
  final listener = AppLifecycleListener(onHide: tracker.left, onShow: tracker.returned);
  ref.onDispose(listener.dispose);
  unawaited(
    ref
        .read(cameraTierProvider.future)
        .then(
          (t) => analytics.perfTier(tier: EvTier.values.byName(t.name)),
          onError: (Object _) {},
        ),
  );
  return tracker;
});
