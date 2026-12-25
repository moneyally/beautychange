import 'package:beautychange/core/analytics/debug_sink.dart';
import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/analytics/server_sink.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 출시 빌드 + 서버 주소가 있으면 우리 서버로, 아니면 로그만 (개발하며 누른 것이 통계에 섞이지 않게).
AnalyticsSink appAnalyticsSink(Ref ref, {bool release = kReleaseMode}) {
  final api = ref.watch(aiApiProvider);
  if (!release || api == null) return DebugAnalyticsSink();
  final sink = ServerAnalyticsSink(api.sendEvents);
  // 앱을 내릴 때 남은 것을 보낸다.
  final life = AppLifecycleListener(onHide: sink.flush);
  ref
    ..onDispose(life.dispose)
    ..onDispose(sink.dispose);
  return sink;
}
