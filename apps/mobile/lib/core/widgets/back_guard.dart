import 'dart:math' as math;

import 'package:beautychange/core/widgets/bc_sheet.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

/// 뒤로 가기를 그냥 보낼 수 없을 때(고치던 것이 있거나 한 단계 앞으로 가야 할 때) 쓰는 단 하나의 부품.
///
/// [canPop] 이면 시스템이 하던 대로 앞 화면으로 간다. 아니면 [onBack] 을 부른다:
/// 안드로이드는 폰의 뒤로 가기, 아이폰은 왼쪽 끝 밀기. (PopScope 만 쓰면 아이폰은 밀어도 아무 일이 없다 —
/// 막힌 화면에서는 밀기 자체가 꺼지기 때문이다.)
class BackGuard extends StatefulWidget {
  const new({super.key, required this.canPop, required this.onBack, required this.child});

  final bool canPop;
  final VoidCallback onBack;
  final Widget child;

  /// 왼쪽 끝 이만큼에서 시작한 밀기만 본다 (아이폰의 앞 화면 밀기와 같은 너비).
  static const double edge = 20;

  @override
  State<BackGuard> createState() => _BackGuardState();
}

class _BackGuardState extends State<BackGuard> {
  double _moved = 0;

  void _end(DragEndDetails d) {
    final far = _moved > MediaQuery.sizeOf(context).width / 4;
    if (far || (_moved > BackGuard.edge && d.velocity.pixelsPerSecond.dx > 300)) widget.onBack();
  }

  @override
  Widget build(BuildContext context) {
    final swipe = Theme.of(context).platform == TargetPlatform.iOS && !widget.canPop;
    return PopScope(
      canPop: widget.canPop,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) widget.onBack();
      },
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          widget.child,
          if (swipe)
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: math.max(BackGuard.edge, MediaQuery.paddingOf(context).left + BackGuard.edge),
              child: GestureDetector(
                key: const ValueKey('back.edge'),
                behavior: HitTestBehavior.translucent,
                excludeFromSemantics: true,
                dragStartBehavior: DragStartBehavior.down,
                onHorizontalDragStart: (_) => _moved = 0,
                onHorizontalDragUpdate: (d) => _moved += d.delta.dx,
                onHorizontalDragEnd: _end,
              ),
            ),
        ],
      ),
    );
  }
}

/// 고치던 것을 두고 나가도 되는지 묻는다. 나가면 true.
Future<bool> confirmLeave(BuildContext context) async {
  final l = AppLocalizations.of(context);
  final stay = await showBcSheet(
    context,
    title: l.editLeaveTitle,
    body: l.editLeaveBody,
    primary: l.editLeaveStay,
    secondary: l.collageLeaveGo,
  );
  return stay == false;
}
