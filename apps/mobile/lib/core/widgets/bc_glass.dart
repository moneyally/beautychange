import 'dart:ui' as ui;

import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:material_ui/material_ui.dart';

/// 떠 있는 유리 (ADR 0074): 반투명 바탕 + 뒤 흐림 + 얇은 테두리 + 옅은 그림자.
/// 아래 탭·입력 막대·사진 위 단추처럼 내용 위에 뜨는 것에만 쓴다.
/// 기기 '고대비'가 켜져 있으면 흐림 없이 불투명하게 (반투명 글자는 읽기 어렵다).
class BcGlass extends StatelessWidget {
  const new({super.key, required this.child, this.shape = const StadiumBorder(), this.padding});

  final Widget child;
  final ShapeBorder shape;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    final plain = MediaQuery.highContrastOf(context);
    final edge = switch (shape) {
      final OutlinedBorder s => s.copyWith(side: BorderSide(color: p.glassEdge)),
      _ => shape,
    };
    final face = DecoratedBox(
      decoration: ShapeDecoration(color: plain ? p.surfaceRaised : p.glass, shape: edge),
      child: padding == null ? child : Padding(padding: padding!, child: child),
    );
    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: shape,
        shadows: [BoxShadow(color: p.shadow, blurRadius: BcSpace.lg, offset: const Offset(0, 2))],
      ),
      child: ClipPath(
        clipper: ShapeBorderClipper(shape: shape, textDirection: Directionality.maybeOf(context)),
        child: plain
            ? face
            : BackdropFilter(
                filter: ui.ImageFilter.blur(
                  sigmaX: BcSize.glassBlur / 2,
                  sigmaY: BcSize.glassBlur / 2,
                ),
                child: face,
              ),
      ),
    );
  }
}
