import 'package:beautychange/core/design/tokens.g.dart';
import 'package:material_ui/material_ui.dart';

/// 옆으로 미는 줄의 양 끝. 더 있는 쪽만 스르르 흐려져, 칸이 칼로 자른 듯 잘리거나 옆 단추에 붙어 보이지 않는다
/// (오너 갤럭시, 2026-12-26 — 글꼴 칸이 잘리고 묶음 이름이 ✕ 에 붙었다). 다 보이면 아무것도 안 한다.
class SideFade extends StatefulWidget {
  const new({super.key, required this.child});

  /// 가로로 미는 줄 하나.
  final Widget child;

  @override
  State<SideFade> createState() => _SideFadeState();
}

class _SideFadeState extends State<SideFade> {
  static const double _wide = BcSpace.xxl;

  /// 앞쪽·뒤쪽에 안 보이는 것이 더 있나.
  (bool, bool) _more = (false, false);

  bool _read(ScrollMetrics m) {
    if (m.axis != Axis.horizontal) return false;
    final now = (m.extentBefore > 1, m.extentAfter > 1);
    if (now != _more) setState(() => _more = now);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final (before, after) = _more;
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (n) => _read(n.metrics),
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: (n) => _read(n.metrics),
        child: ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (box) {
            final cut = box.width <= 0 ? 0.0 : (_wide / box.width).clamp(0.0, 0.5);
            const clear = Color(0x00000000);
            const solid = Color(0xFF000000);
            return LinearGradient(
              colors: [if (before) clear else solid, solid, solid, if (after) clear else solid],
              stops: [0, cut, 1 - cut, 1],
            ).createShader(box);
          },
          child: widget.child,
        ),
      ),
    );
  }
}
