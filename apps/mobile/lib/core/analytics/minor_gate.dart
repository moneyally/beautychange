import 'package:beautychange/core/analytics/events.g.dart';

/// 만 14세 미만이면 이벤트를 버리는 싱크 (개인정보 처리방침 8장, 설계서 17.3).
///
/// 나이는 온보딩에서 정해지고 바뀔 수 있어서 보낼 때마다 다시 묻는다.
class MinorGateSink implements AnalyticsSink {
  const new(this._inner, {required this.isMinor});

  final AnalyticsSink _inner;
  final bool Function() isMinor;

  @override
  void track(String event, Map<String, Object> props) {
    if (isMinor()) return;
    _inner.track(event, props);
  }
}
