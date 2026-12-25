import 'dart:async';
import 'dart:math';

import 'package:beautychange/core/analytics/events.g.dart';

/// 이벤트를 모아 우리 서버로 보낸다 (ADR 0047).
///
/// 누구인지 알 수 있는 값은 붙이지 않는다: 출입증·기기 번호 없이, 앱을 켤 때마다 새로 만드는 [session] 만.
/// 기기에 저장하지 않는다 — 못 보낸 채 앱이 꺼지면 그 몇 개는 잃는다 (통계라 괜찮다).
class ServerAnalyticsSink implements AnalyticsSink {
  new(this._send, {String? session, DateTime Function()? clock})
    : session = session ?? newSession(),
      _clock = clock ?? DateTime.now;

  /// 서버로 한 묶음 보내기. 실패하면 던진다.
  final Future<void> Function(String session, List<Map<String, Object>> events) _send;
  final String session;
  final DateTime Function() _clock;

  /// 이만큼 모이면, 또는 첫 이벤트 뒤 [wait] 이 지나면 보낸다 (통신을 자주 깨우면 배터리를 쓴다).
  static const full = 20;
  static const wait = Duration(seconds: 30);

  /// 한 번에 보내는 수 (서버 상한과 같다)·들고 있는 수.
  static const batch = 50;
  static const keep = 200;

  final _queue = <({String name, Map<String, Object> props, DateTime at})>[];
  Timer? _timer;
  bool _sending = false;

  @override
  void track(String event, Map<String, Object> props) {
    _queue.add((name: event, props: props, at: _clock()));
    if (_queue.length > keep) _queue.removeRange(0, _queue.length - keep);
    if (_queue.length >= full) {
      unawaited(flush());
    } else {
      _timer ??= Timer(wait, flush);
    }
  }

  /// 모아 둔 것을 보낸다. 못 보내면 그대로 두었다가 다음에 함께 보낸다.
  Future<void> flush() async {
    _timer?.cancel();
    _timer = null;
    if (_sending || _queue.isEmpty) return;
    _sending = true;
    final part = _queue.take(batch).toList();
    final now = _clock();
    try {
      await _send(session, [
        for (final e in part)
          {
            'name': e.name,
            if (e.props.isNotEmpty) 'props': e.props,
            'ago_ms': max(0, now.difference(e.at).inMilliseconds),
          },
      ]);
      // 보내는 사이 넘쳐서 앞이 잘렸을 수 있다 → 보낸 것만 지운다.
      _queue.removeWhere(part.contains);
    } on Object {
      // 오프라인·서버 오류: 다음 이벤트나 앱을 내릴 때 다시.
    } finally {
      _sending = false;
    }
  }

  void dispose() => _timer?.cancel();

  /// 무작위 UUID v4.
  static String newSession() {
    final r = Random.secure();
    final b = [for (var i = 0; i < 16; i++) r.nextInt(256)];
    b[6] = b[6] & 0x0F | 0x40;
    b[8] = b[8] & 0x3F | 0x80;
    final h = b.map((v) => v.toRadixString(16).padLeft(2, '0')).join();
    return [
      h.substring(0, 8),
      h.substring(8, 12),
      h.substring(12, 16),
      h.substring(16, 20),
      h.substring(20), //
    ].join('-');
  }
}
