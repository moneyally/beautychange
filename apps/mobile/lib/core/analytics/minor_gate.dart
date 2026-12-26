import 'package:beautychange/core/analytics/events.g.dart';

/// 만 14세 미만이면 이벤트를 버리는 싱크 (개인정보 처리방침 8장, 설계서 17.3).
///
/// 나이는 온보딩에서 정해지고 바뀔 수 있어서 보낼 때마다 다시 묻는다. 나이를 고르기 전([isUnknown])의 이벤트는
/// 아직 누구 것인지 모르니 기기 안에 들고만 있다가, 써도 되는 나이면 이어서 보내고 아니면 [drop] 으로 버린다
/// (앱을 끄면 그대로 사라진다).
class MinorGateSink implements AnalyticsSink {
  new(this._inner, {required this.isMinor, required this.isUnknown});

  final AnalyticsSink _inner;
  final bool Function() isMinor;
  final bool Function() isUnknown;

  final _held = <(String, Map<String, Object>)>[];

  @override
  void track(String event, Map<String, Object> props) {
    if (isMinor()) return drop();
    if (isUnknown()) return _held.add((event, props));
    for (final (e, p) in _held) {
      _inner.track(e, p);
    }
    drop();
    _inner.track(event, props);
  }

  /// 들고 있던 것을 버린다.
  void drop() => _held.clear();
}
