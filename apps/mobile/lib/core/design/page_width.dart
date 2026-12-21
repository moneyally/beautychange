import 'dart:math' as math;

import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:material_ui/material_ui.dart';

/// 넓은 화면(태블릿·폴드 안쪽·아이패드 창)에서 화면을 가운데 [BcSize.contentMax] 폭으로 모은다.
///
/// 폰(폭이 그보다 좁음)에서는 아무것도 바꾸지 않는다. Android 16+·iPadOS 26 은 큰 화면에서 세로 고정을
/// 무시하므로(ADR 0017) 어떤 창 크기에서도 폰 화면 배치를 그대로 쓰고, 남는 양옆은 바탕색으로 둔다.
/// 카메라·편집기 사진 칸처럼 화면을 꽉 채워야 하는 곳에는 쓰지 않는다.
class PageWidth extends StatelessWidget {
  const new({super.key, required this.child, this.dark = false});

  final Widget child;

  /// 어두운 화면(결제·처음 화면)이면 양옆도 어두운 바탕.
  final bool dark;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      if (box.maxWidth <= BcSize.contentMax) return child;
      return ColoredBox(
        color: dark ? BcColors.dark.canvas : BcTheme.of(context).canvas,
        child: Center(
          child: SizedBox(
            width: math.min(box.maxWidth, BcSize.contentMax),
            height: box.maxHeight,
            child: child,
          ),
        ),
      );
    },
  );
}

/// 창 너비가 폰보다 넓은가 (Material 창 크기 600dp).
bool isWideWidth(double width) => width >= BcSize.breakMedium;

/// 칸 하나가 [maxCell] 를 넘지 않게 칸 수를 정한다 (폰에서는 [min] 칸).
int gridColumns(double width, {required double maxCell, required int min, double gap = 0}) =>
    math.max(min, ((width + gap) / (maxCell + gap)).ceil());
