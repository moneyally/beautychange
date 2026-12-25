import 'dart:math' as math;

import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/features/camera/camera_controller.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// 셔터를 이만큼 누르고 있으면 동영상 (기본 길게 누르기 0.5초는 카메라에선 늦다).
const videoHoldFor = Duration(milliseconds: 350);

/// 자물쇠 칸의 너비.
const double videoLockWidth = 88;

/// 누른 채 옆으로 이만큼 밀면 고정된다.
const double videoLockDrag = 72;

/// 0:07 모양.
String recordingClock(Duration d) {
  final s = d.inSeconds;
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

/// 화면 맨 위 작은 시간: 깜빡이는 빨간 점 + 0:07. 소리를 못 담고 있으면 그것도 적는다.
class RecordingTime extends StatelessWidget {
  const new({super.key, required this.clock, required this.sound});

  /// 0~1 = 최대 길이까지.
  final AnimationController clock;
  final bool sound;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final style = Theme.of(context).textTheme.labelMedium?.copyWith(
      color: p.onCamera,
      // 숫자가 바뀔 때마다 옆으로 흔들리지 않게.
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.camera.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(BcRadius.pill),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: BcSpace.md, vertical: BcSpace.xs),
        child: AnimatedBuilder(
          animation: clock,
          builder: (context, _) {
            final at = (clock.duration ?? Duration.zero) * clock.value;
            final lit = MediaQuery.disableAnimationsOf(context) || at.inMilliseconds % 1000 < 600;
            return FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.circle,
                    size: BcSpace.sm,
                    color: p.danger.withValues(alpha: lit ? 1 : 0.25),
                  ),
                  const SizedBox(width: BcSpace.xs),
                  Text(recordingClock(at), key: const ValueKey('camera.video.time'), style: style),
                  if (!sound) ...[
                    const SizedBox(width: BcSpace.sm),
                    Icon(Icons.mic_off_outlined, size: BcSpace.lg, color: p.onCamera),
                    const SizedBox(width: BcSpace.xxs),
                    Text(l.cameraVideoNoSound, style: style),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// 셔터 둘레: 찍은 만큼 차오르는 빨간 띠, 가운데 네모(그만 찍기).
class RecordingRing extends StatelessWidget {
  const new({super.key, required this.clock, required this.locked});

  final AnimationController clock;
  final bool locked;

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    return SizedBox.square(
      key: const ValueKey('camera.video.ring'),
      dimension: BcSize.shutter,
      child: AnimatedBuilder(
        animation: clock,
        builder: (_, child) => CustomPaint(
          painter: _RingPainter(clock.value, p.danger, p.onCamera.withValues(alpha: 0.35)),
          child: child,
        ),
        child: Center(
          child: AnimatedContainer(
            duration: BcMotion.fast,
            width: locked ? BcSpace.xxl : BcSize.shutter * 0.68,
            height: locked ? BcSpace.xxl : BcSize.shutter * 0.68,
            decoration: BoxDecoration(
              color: p.danger,
              borderRadius: BorderRadius.circular(locked ? BcRadius.sm : BcSize.shutter),
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const new(this.value, this.color, this.track);

  final double value;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    const w = 5.0;
    final r = (Offset.zero & size).deflate(w / 2);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round;
    canvas
      ..drawOval(r, line..color = track)
      ..drawArc(r, -math.pi / 2, math.pi * 2 * value, false, line..color = color);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.value != value || old.color != color;
}

/// 셔터 오른쪽 자물쇠: 손가락이 가까워질수록 또렷해지고, 닿으면 고정된다.
class RecordingLock extends StatelessWidget {
  const new({super.key, required this.near});

  /// 0 = 셔터 위, 1 = 고정되는 자리.
  final double near;

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    return Column(
      key: const ValueKey('camera.video.lock'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: BcSize.touchTarget,
          height: BcSize.touchTarget,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: p.onCamera.withValues(alpha: 0.18 + 0.6 * near.clamp(0, 1)),
          ),
          child: Icon(Icons.lock_outline, color: near >= 0.6 ? p.camera : p.onCamera),
        ),
        const SizedBox(height: BcSpace.xxs),
        // 큰 글씨·작은 폰에서도 화면 밖으로 안 나가게 줄여 맞춘다.
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            AppLocalizations.of(context).cameraVideoLock,
            maxLines: 1,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(color: p.onCamera),
          ),
        ),
      ],
    );
  }
}

/// 셔터를 누르고 있는 동안의 손짓. [Recording] 상태는 카메라 상태 담당이 갖는다.
class ShutterHold {
  const new({required this.onStart, required this.onMove, required this.onEnd});

  final VoidCallback onStart;

  /// 처음 누른 자리에서 옮긴 만큼.
  final ValueChanged<Offset> onMove;
  final VoidCallback onEnd;
}
