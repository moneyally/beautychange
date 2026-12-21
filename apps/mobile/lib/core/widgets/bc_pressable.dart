import 'package:beautychange/core/design/tokens.g.dart';
import 'package:material_ui/material_ui.dart';

/// 누르는 동안 살짝 작아지는 공통 누름 반응 (설계서 docs/design/SCREENS_SPEC.md 0장).
/// 탭 판정은 안쪽 위젯(InkWell 등)이 그대로 한다 — 이건 손가락이 닿았는지만 본다(Listener).
/// 기기 '동작 줄이기'가 켜지면 크기를 바꾸지 않는다.
class BcPressable extends StatefulWidget {
  const new({super.key, required this.child});

  final Widget child;

  /// 누르는 동안 크기.
  static const pressedScale = 0.97;

  @override
  State<BcPressable> createState() => _BcPressableState();
}

class _BcPressableState extends State<BcPressable> {
  bool _down = false;

  void _set(bool down) {
    if (_down != down) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        scale: _down && !still ? BcPressable.pressedScale : 1,
        duration: BcMotion.fast,
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}
