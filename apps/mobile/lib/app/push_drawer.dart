import 'dart:async';

import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/widgets/back_guard.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// 옆 서랍이 열려 있는지 (ADR 0074). 탭 화면 어디서든 열고 닫는다.
class SidebarOpen extends Notifier<bool> {
  @override
  bool build() => false;

  // 켜기·끄기 두 값뿐이라 이름 있는 인자가 더 읽기 쉽다.
  // ignore: use_setters_to_change_properties
  void set({required bool on}) => state = on;
}

final sidebarOpenProvider = NotifierProvider<SidebarOpen, bool>(SidebarOpen.new);

/// 미는 서랍 (ADR 0074): 열리면 화면 전체(아래 탭 알약까지)가 오른쪽으로 밀려나 둥근 카드처럼 걸치고,
/// 그 아래에서 서랍이 나온다. 어두운 막은 깔지 않는다.
/// 왼쪽 끝에서 오른쪽으로 밀면 열리고, 밀려난 화면을 누르거나 왼쪽으로 밀면 닫힌다.
/// 열려 있으면 뒤로 가기(안드로이드 뒤로·아이폰 왼쪽 끝 밀기)는 서랍만 닫는다.
class PushDrawer extends ConsumerStatefulWidget {
  const new({super.key, required this.enabled, required this.drawer, required this.child});

  /// 이 탭에서만 열린다 (다른 탭으로 가면 닫힌다).
  final bool enabled;
  final Widget drawer;
  final Widget child;

  /// 서랍 폭 = 화면의 이만큼 (넓은 화면은 [maxWidth] 까지).
  static const double widthFactor = 0.86;
  static const double maxWidth = 360;

  /// 왼쪽 끝 이만큼에서 시작한 밀기로 연다.
  static const double edge = 24;

  @override
  ConsumerState<PushDrawer> createState() => _PushDrawerState();
}

class _PushDrawerState extends ConsumerState<PushDrawer> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: BcMotion.sheet);

  double _width(BuildContext context) =>
      (MediaQuery.sizeOf(context).width * PushDrawer.widthFactor).clamp(0, PushDrawer.maxWidth);

  void _to({required bool open}) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    if (reduce) {
      _c.value = open ? 1 : 0;
    } else {
      unawaited(open ? _c.forward() : _c.reverse());
    }
  }

  void _set({required bool open}) => ref.read(sidebarOpenProvider.notifier).set(on: open);

  @override
  void didUpdateWidget(PushDrawer old) {
    super.didUpdateWidget(old);
    if (!widget.enabled && ref.read(sidebarOpenProvider)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _set(open: false);
      });
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _drag(DragUpdateDetails d) => _c.value += d.delta.dx / _width(context);

  void _release(DragEndDetails d) {
    final v = d.velocity.pixelsPerSecond.dx;
    final open = v.abs() > 300 ? v > 0 : _c.value > 0.5;
    // 같은 값이면 알림이 안 가니 애니메이션은 여기서 직접 맞춘다.
    _to(open: open);
    _set(open: open);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(sidebarOpenProvider, (_, open) => _to(open: open));
    final p = BcTheme.of(context);
    final width = _width(context);
    final open = ref.watch(sidebarOpenProvider);
    return BackGuard(
      canPop: !open,
      onBack: () => _set(open: false),
      child: AnimatedBuilder(
        animation: _c,
        child: widget.child,
        builder: (context, child) {
          final t = Curves.easeOutCubic.transform(_c.value.clamp(0, 1));
          final shown = _c.value > 0;
          return ColoredBox(
            color: p.canvas,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (shown)
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: width,
                    child: GestureDetector(
                      onHorizontalDragUpdate: _drag,
                      onHorizontalDragEnd: _release,
                      child: widget.drawer,
                    ),
                  ),
                Transform.translate(
                  offset: Offset(width * t, 0),
                  child: DecoratedBox(
                    position: DecorationPosition.foreground,
                    decoration: ShapeDecoration(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(BcRadius.xl * t),
                        side: shown ? BorderSide(color: p.border) : BorderSide.none,
                      ),
                    ),
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(BcRadius.xl * t),
                        ),
                        shadows: shown
                            ? [BoxShadow(color: p.shadow, blurRadius: BcSpace.xxl * t)]
                            : const [],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(BcRadius.xl * t),
                        child: IgnorePointer(ignoring: shown, child: child),
                      ),
                    ),
                  ),
                ),
                // 밀려난 화면: 누르면 닫히고, 왼쪽으로 밀면 따라 닫힌다.
                if (shown)
                  Positioned(
                    left: width * t,
                    top: 0,
                    bottom: 0,
                    right: 0,
                    child: Semantics(
                      button: true,
                      label: MaterialLocalizations.of(context).modalBarrierDismissLabel,
                      child: GestureDetector(
                        key: const ValueKey('sidebar.scrim'),
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _set(open: false),
                        onHorizontalDragUpdate: _drag,
                        onHorizontalDragEnd: _release,
                      ),
                    ),
                  ),
                // 닫혀 있을 때 왼쪽 끝에서 밀면 연다 (미는 동안에도 남아 있어야 손을 떼는 순간을 받는다).
                if (widget.enabled && !open)
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: PushDrawer.edge,
                    child: GestureDetector(
                      key: const ValueKey('sidebar.edge'),
                      // 이 띠 안에선 서랍만 받는다 (밑의 옆으로 넘기는 줄과 다투지 않게).
                      behavior: HitTestBehavior.opaque,
                      excludeFromSemantics: true,
                      dragStartBehavior: DragStartBehavior.down,
                      onHorizontalDragUpdate: _drag,
                      onHorizontalDragEnd: _release,
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
