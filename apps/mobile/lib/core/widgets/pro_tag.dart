import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:material_ui/material_ui.dart';

/// 그림 칸 구석의 PRO 표시. 어떤 사진 위에서도 읽히게 바탕을 깐다.
class ProTag extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    return DecoratedBox(
      decoration: ShapeDecoration(color: p.textPrimary, shape: const StadiumBorder()),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: BcSpace.xs),
        child: Text(
          'PRO',
          textScaler: TextScaler.noScaling,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(color: p.canvas),
        ),
      ),
    );
  }
}
