import 'package:beautychange/core/analytics/events.g.dart';
import 'package:flutter/foundation.dart';

/// 분석 SDK 연결 전 기본 싱크. 디버그 빌드에서만 로그를 남기고, 릴리스에서는 버린다.
///
/// 속성 값은 tracking_plan.yaml 이 허용한 것만 들어온다 (얼굴·사진 데이터 금지, 설계서 17.3).
class DebugAnalyticsSink implements AnalyticsSink {
  final List<(String, Map<String, Object>)> events = [];

  @override
  void track(String event, Map<String, Object> props) {
    if (!kDebugMode) return;
    events.add((event, props));
    debugPrint('[analytics] $event $props');
  }
}
