import 'dart:async';
import 'dart:math' as math;

import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// 회전 판: 90° 돌리기·뒤집기·자동 수평 한 줄 + 밀어서 맞추는 각도 자 (0.1° 단위).
class RotatePanel extends StatefulWidget {
  const new({super.key, required this.draft, required this.controller});

  final ToolDraft draft;
  final EditorController controller;

  @override
  State<RotatePanel> createState() => _RotatePanelState();
}

class _RotatePanelState extends State<RotatePanel> {
  LevelResult? _said;
  bool _finding = false;

  Future<void> _auto() async {
    setState(() {
      _finding = true;
      _said = null;
    });
    final said = await widget.controller.autoLevel();
    if (!mounted) return;
    if (said == LevelResult.turned) unawaited(HapticFeedback.lightImpact());
    setState(() {
      _finding = false;
      _said = said;
    });
  }

  void _do(VoidCallback act) {
    unawaited(HapticFeedback.selectionClick());
    if (_said != null) setState(() => _said = null);
    act();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final c = widget.controller;
    final params = widget.draft.params;
    final tilt = splitAngle((params['angle'] as num?) ?? 0).tilt;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TiltRuler(
          value: tilt,
          onChanged: (v) {
            if (_said != null) setState(() => _said = null);
            c.setTilt(v);
          },
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: BcSpace.xs),
          child: Text(
            switch (_said) {
              LevelResult.turned => l.levelTurned,
              LevelResult.already => l.levelAlready,
              LevelResult.unknown => l.levelUnknown,
              null => l.levelHint,
            },
            key: const ValueKey('rotate.said'),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: p.textSecondary),
          ),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Act(
              id: 'left',
              icon: Icons.rotate_90_degrees_ccw_outlined,
              label: l.rotateLeft,
              tip: l.rotateLeftTip,
              onTap: () => _do(() => c.turnQuarter(-1)),
            ),
            _Act(
              id: 'right',
              icon: Icons.rotate_90_degrees_cw_outlined,
              label: l.rotateRight,
              tip: l.rotateRightTip,
              onTap: () => _do(() => c.turnQuarter(1)),
            ),
            _Act(
              id: 'auto',
              icon: Icons.straighten,
              label: l.levelAuto,
              tip: l.levelAutoTip,
              busy: _finding,
              onTap: _finding ? null : () => unawaited(_auto()),
            ),
            _Act(
              id: 'flipH',
              icon: Icons.flip,
              label: l.rotateFlipH,
              tip: l.paramFlipH,
              onTap: () => _do(() => c.flipPhoto(vertical: false)),
            ),
            _Act(
              id: 'flipV',
              icon: Icons.flip,
              quarterTurns: 1,
              label: l.rotateFlipV,
              tip: l.paramFlipV,
              onTap: () => _do(() => c.flipPhoto(vertical: true)),
            ),
          ],
        ),
      ],
    );
  }
}

class _Act extends StatelessWidget {
  const new({
    required this.id,
    required this.icon,
    required this.label,
    required this.tip,
    required this.onTap,
    this.quarterTurns = 0,
    this.busy = false,
  });

  final String id;
  final IconData icon;
  final int quarterTurns;
  final String label;

  /// 화면 읽어 주기용 긴 이름.
  final String tip;
  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    return Expanded(
      child: Semantics(
        button: true,
        enabled: onTap != null,
        label: tip,
        excludeSemantics: true,
        onTap: onTap,
        child: InkResponse(
          key: ValueKey('rotate.$id'),
          radius: BcSize.touchTarget / 2,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: BcSize.touchTarget),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox.square(
                  dimension: BcSize.deckIcon,
                  child: Center(
                    child: busy
                        ? const SizedBox.square(
                            dimension: BcSize.toolIcon * 0.75,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : RotatedBox(
                            quarterTurns: quarterTurns,
                            child: Icon(icon, size: BcSize.toolIcon, color: p.textPrimary),
                          ),
                  ),
                ),
                const SizedBox(height: BcSpace.xxs),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(color: p.textSecondary),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 손가락으로 미는 각도 자. 왼쪽으로 밀면 시계 방향으로 기운다. 0 을 지날 때 톡, 두 번 누르면 0.
class TiltRuler extends StatefulWidget {
  const new({super.key, required this.value, required this.onChanged});

  final double value;
  final ValueChanged<double> onChanged;

  /// 1° 의 너비. 손가락 1px = 0.1° 라 세밀하게 맞출 수 있다.
  static const degree = 10.0;

  @override
  State<TiltRuler> createState() => _TiltRulerState();
}

class _TiltRulerState extends State<TiltRuler> {
  double _at = 0;

  void _set(double v) {
    final next = (v.clamp(-maxTilt, maxTilt) * 10).round() / 10;
    if (next == widget.value) return;
    if (next == 0 || next.sign != widget.value.sign && widget.value != 0) {
      unawaited(HapticFeedback.selectionClick());
    }
    widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final v = widget.value;
    String say(double x) => '${x.toStringAsFixed(1)}°';
    return Semantics(
      slider: true,
      label: l.levelTilt,
      value: say(v),
      increasedValue: say(math.min(maxTilt, v + 1)),
      decreasedValue: say(math.max(-maxTilt, v - 1)),
      onIncrease: () => _set(v + 1),
      onDecrease: () => _set(v - 1),
      excludeSemantics: true,
      child: GestureDetector(
        key: const ValueKey('rotate.ruler'),
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: (_) => _at = v,
        onHorizontalDragUpdate: (d) {
          _at = (_at - d.delta.dx / TiltRuler.degree).clamp(-maxTilt, maxTilt);
          _set(_at);
        },
        onDoubleTap: () => _set(0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              say(v),
              key: const ValueKey('rotate.value'),
              textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.4),
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: v == 0 ? p.textSecondary : p.accentText,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            SizedBox(
              height: BcSize.touchTarget - BcSpace.md,
              width: double.infinity,
              child: CustomPaint(
                painter: _RulerPainter(value: v, tick: p.textSecondary, mark: p.accent),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RulerPainter extends CustomPainter {
  const new({required this.value, required this.tick, required this.mark});

  final double value;
  final Color tick;
  final Color mark;

  @override
  void paint(Canvas canvas, Size size) {
    final mid = size.width / 2;
    final y = size.height / 2;
    final line = Paint()..strokeCap = StrokeCap.round;
    canvas
      ..save()
      ..clipRect(Offset.zero & size);
    for (var d = -maxTilt.toInt(); d <= maxTilt; d++) {
      final x = mid + (d - value) * TiltRuler.degree;
      if (x < 0 || x > size.width) continue;
      final big = d % 5 == 0;
      // 가장자리로 갈수록 옅게 (자가 계속 이어진다는 느낌).
      final edge = 1 - ((x - mid).abs() / mid).clamp(0.0, 1.0);
      line
        ..strokeWidth = big ? 1.6 : 1
        ..color = tick.withValues(alpha: tick.a * (0.15 + 0.85 * edge));
      final half = d == 0 ? 9.0 : (big ? 7.0 : 4.0);
      canvas.drawLine(Offset(x, y - half), Offset(x, y + half), line);
    }
    canvas
      ..restore()
      ..drawLine(
        Offset(mid, y - 13),
        Offset(mid, y + 13),
        Paint()
          ..color = mark
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round,
      );
  }

  @override
  bool shouldRepaint(_RulerPainter old) =>
      old.value != value || old.tick != tick || old.mark != mark;
}
