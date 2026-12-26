import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:beautychange/app/bootstrap.dart';
import 'package:beautychange/core/billing/entitlements_notifier.dart';
import 'package:beautychange/features/camera/live/live_report.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// 가게에 올리기 전에 폰에 바로 깔아 써 보는 앱의 시작점 (`.github/workflows/ios_app.yml`, docs/IPHONE_TRY.md).
/// 결제 가게가 아직 없어서 PRO 도구를 열어 두고, 화면 구석에 속도 숫자를 띄운다. 출시 앱은 `main.dart` 로만 굽는다.
Future<void> main() => bootstrap(
  extra: [entitlementsProvider.overrideWith(TryEntitlements.new)],
  wrap: (app) => TryMeter(child: app),
);

class TryEntitlements extends EntitlementsNotifier {
  @override
  Entitlements build() => const Entitlements(isPro: true, lifetime: true);

  /// 결제 가게가 없어 다시 읽으면 무료가 된다 → 그대로 둔다.
  @override
  Future<void> reload() async {}
}

/// 화면 오른쪽 위의 작은 숫자 (2초마다). 찍어서 보내면 진짜 폰에서 무엇이 느린지 읽는다.
///
/// 화면 = 1초에 그린 장 · 계산/그리기 = 한 장에 걸린 ms (가운데값, 느린 5%) · 카메라 = 1초에 들어온 장면 ·
/// 얼굴 = 찾은 수, 한 번에 걸린 ms, 어느 찾기로.
class TryMeter extends StatefulWidget {
  const new({super.key, required this.child});

  final Widget child;

  @override
  State<TryMeter> createState() => _TryMeterState();
}

class _TryMeterState extends State<TryMeter> {
  static const _every = Duration(seconds: 2);
  final _frames = <FrameTiming>[];
  late final Timer _timer;
  int _seen = 0;
  int _looks = 0;
  int _lookMs = 0;
  String _text = '';

  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addTimingsCallback(_frames.addAll);
    _timer = Timer.periodic(_every, (_) => _read());
  }

  @override
  void dispose() {
    _timer.cancel();
    SchedulerBinding.instance.removeTimingsCallback(_frames.addAll);
    super.dispose();
  }

  void _read() {
    if (_frames.isEmpty) return;
    String ms(Duration Function(FrameTiming) of) {
      final v = [for (final f in _frames) of(f).inMicroseconds / 1000]..sort();
      String at(double q) => v[math.min(v.length - 1, (v.length * q).floor())].toStringAsFixed(0);
      return '${at(0.5)}~${at(0.95)}';
    }

    final r = liveReport;
    final looks = r.looks - _looks;
    final each = looks > 0 ? ' (${(r.lookMs - _lookMs) ~/ looks}ms ×${looks / 2})' : '';
    final faces = '${r.faces < 0 ? '-' : r.faces}$each';
    final lines = [
      '화면 ${_frames.length ~/ 2} · 계산 ${ms((f) => f.buildDuration)} · 그리기 ${ms((f) => f.rasterDuration)}',
      if (r.frames != _seen)
        '카메라 ${r.source ?? ''} ${r.frameSize} ${(r.frames - _seen) ~/ 2} · 얼굴 $faces · ${r.meshTrouble == null ? '점' : '윤곽'}',
      if (r.meshTrouble case final t?) t.substring(0, math.min(70, t.length)),
      if (r.trouble case final t?) t.substring(0, math.min(70, t.length)),
    ];
    _frames.clear();
    _seen = r.frames;
    _looks = r.looks;
    _lookMs = r.lookMs;
    setState(() => _text = lines.join('\n'));
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: Stack(
      children: [
        widget.child,
        Positioned(
          right: 4,
          // 카메라 위쪽 안내 글('얼굴이 보이면 효과가 나타나요')을 가리지 않게 그 아래로.
          top: 168,
          child: IgnorePointer(
            child: ColoredBox(
              color: const Color(0x99000000),
              child: Padding(
                padding: const EdgeInsets.all(3),
                child: Text(
                  _text,
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    color: Color(0xFFFFFFFF),
                    fontSize: 10,
                    height: 1.3,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}
