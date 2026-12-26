import 'dart:async';

import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/features/camera/guide/view_guide.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// 구도 도우미가 미리보기 위에 그리는 것 (ADR 0067): 가운데 동그라미와 거기로 옮길 점, 맞으면 톡 진동. 그것뿐이다 —
/// 상자·선·점수를 늘어놓으면 찍는 사람이 화면이 아니라 표시를 보게 된다.
class GuideOverlay extends StatefulWidget {
  const new({super.key, required this.view});

  final ValueListenable<GuideView> view;

  @override
  State<GuideOverlay> createState() => _GuideOverlayState();
}

class _GuideOverlayState extends State<GuideOverlay> {
  GuideStep _was = GuideStep.look;

  /// 방금 맞았다는 표시를 보여 주는 동안. 곧 사라진다 — 찍을 때 얼굴 한가운데를 가리지 않게.
  Timer? _cheer;

  @override
  void initState() {
    super.initState();
    widget.view.addListener(_changed);
  }

  @override
  void didUpdateWidget(GuideOverlay old) {
    super.didUpdateWidget(old);
    if (old.view == widget.view) return;
    old.view.removeListener(_changed);
    widget.view.addListener(_changed);
  }

  @override
  void dispose() {
    _cheer?.cancel();
    widget.view.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    final now = widget.view.value.step;
    // 옮겨서 맞았을 때만. 처음부터 좋았던 장면에서 갑자기 떨리면 놀란다.
    if (now != _was) {
      _cheer?.cancel();
      _cheer = null;
      if (now == GuideStep.good && _was == GuideStep.move) {
        unawaited(HapticFeedback.mediumImpact());
        _cheer = Timer(BcMotion.focusRing, () => setState(() => _cheer = null));
      }
      _was = now;
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.view.value;
    final p = BcTheme.of(context);
    final still = MediaQuery.disableAnimationsOf(context);
    final good = v.step == GuideStep.good;
    final shade = [BoxShadow(color: p.camera.withValues(alpha: 0.25), blurRadius: BcSpace.sm)];
    return IgnorePointer(
      child: ExcludeSemantics(
        child: AnimatedOpacity(
          duration: still ? Duration.zero : BcMotion.fast,
          opacity: v.step == GuideStep.move || _cheer != null ? 1 : 0,
          child: LayoutBuilder(
            builder: (context, box) => Stack(
              children: [
                Center(
                  child: AnimatedContainer(
                    key: const ValueKey('guide.ring'),
                    duration: still ? Duration.zero : BcMotion.fast,
                    width: BcSize.guideRing,
                    height: BcSize.guideRing,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: good ? p.onCamera : p.camera.withValues(alpha: 0.12),
                      border: Border.all(color: p.onCamera, width: 2.5),
                      boxShadow: shade,
                    ),
                    child: good ? Icon(Icons.check, color: p.camera, size: BcSpace.xxl) : null,
                  ),
                ),
                if (v.dot case final dot?)
                  // 점은 화면 흐름(1초에 15번)을 부드럽게 따라간다.
                  AnimatedPositioned(
                    key: const ValueKey('guide.dot'),
                    duration: still ? Duration.zero : ViewGuide.watchEvery,
                    left: dot.dx * (box.maxWidth - BcSize.guideDot),
                    top: dot.dy * (box.maxHeight - BcSize.guideDot),
                    child: Container(
                      width: BcSize.guideDot,
                      height: BcSize.guideDot,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: p.accent,
                        border: Border.all(color: p.onCamera, width: 2),
                        boxShadow: shade,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 셔터 위 한 줄: 점을 맞추라는 말, 맞았다는 말.
class GuideNote extends StatelessWidget {
  const new({super.key, required this.view});

  final ValueListenable<GuideView> view;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ValueListenableBuilder(
      valueListenable: view,
      builder: (context, v, _) {
        final l = AppLocalizations.of(context);
        final p = BcTheme.of(context);
        if (v.step == GuideStep.look) return const SizedBox.shrink();
        return Semantics(
          liveRegion: true,
          child: Text(
            v.step == GuideStep.good ? l.guideGood : l.guideMove,
            key: const ValueKey('guide.note'),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: p.onCamera,
              shadows: [Shadow(color: p.camera.withValues(alpha: 0.6), blurRadius: BcSpace.xs)],
            ),
          ),
        );
      },
    ),
  );
}
