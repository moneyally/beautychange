import 'package:beautychange/core/design/tokens.g.dart';
import 'package:material_ui/material_ui.dart';

/// 사진 크게 보기에서 아래로 밀어 닫기 (오너 2026-12-27 '슬라이드 다 되게'). 옆으로 넘기기(PageView)와 겹치지 않게 세로만 본다.
/// 손을 떼면 [distance] 넘게 내렸거나 빠르게 내렸을 때 [onDismiss], 아니면 제자리로 돌아온다.
class SwipeDismiss extends StatefulWidget {
  const new({super.key, required this.child, required this.onDismiss, this.distance = 120});

  final Widget child;
  final VoidCallback onDismiss;
  final double distance;

  /// 이보다 빠르게 내리면 거리가 짧아도 닫는다 (논리 픽셀/초).
  static const flingSpeed = 800.0;

  @override
  State<SwipeDismiss> createState() => _SwipeDismissState();
}

class _SwipeDismissState extends State<SwipeDismiss> {
  double _dy = 0;
  bool _dragging = false;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final fade = (1 - _dy / (widget.distance * 4)).clamp(0.4, 1.0);
    return GestureDetector(
      key: const ValueKey('swipeDismiss'),
      behavior: HitTestBehavior.translucent,
      onVerticalDragStart: (_) => setState(() => _dragging = true),
      onVerticalDragUpdate: (d) => setState(() => _dy = (_dy + d.delta.dy).clamp(0, 10000)),
      onVerticalDragEnd: (d) {
        final fast = (d.primaryVelocity ?? 0) > SwipeDismiss.flingSpeed;
        if (_dy > widget.distance || fast) {
          widget.onDismiss();
          return;
        }
        setState(() {
          _dragging = false;
          _dy = 0;
        });
      },
      onVerticalDragCancel: () => setState(() {
        _dragging = false;
        _dy = 0;
      }),
      child: AnimatedContainer(
        duration: _dragging || still ? Duration.zero : BcMotion.fast,
        curve: Curves.easeOut,
        transform: Matrix4.translationValues(0, _dy, 0),
        child: Opacity(opacity: fade, child: widget.child),
      ),
    );
  }
}
