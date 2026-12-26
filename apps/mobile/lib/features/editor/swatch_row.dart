import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/widgets/side_fade.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// 색 동그라미 줄 (화장 팔레트·글자·낙서·프레임). 동그라미 BcSize.swatch, 누르는 칸 48dp.
/// 색 이름은 화면에 쓰지 않고 접근성 라벨로 몇 번째 색인지만 읽어 준다.
class SwatchRow extends StatelessWidget {
  const new({super.key, required this.colors, required this.selected, required this.onSelect});

  final List<String> colors;
  final String? selected;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final t = BcTheme.of(context);
    return SizedBox(
      height: BcSize.touchTarget,
      child: SideFade(
        child: ListView.separated(
          key: const ValueKey('editor.swatches'),
          scrollDirection: Axis.horizontal,
          itemCount: colors.length,
          separatorBuilder: (_, _) => const SizedBox(width: BcSpace.xs),
          itemBuilder: (context, i) {
            final hex = colors[i];
            final on = hex.toUpperCase() == selected?.toUpperCase();
            final color = Color(0xFF000000 | int.parse(hex.substring(1), radix: 16));
            return Semantics(
              selected: on,
              button: true,
              label: l.makeupSwatch(i + 1),
              child: InkResponse(
                key: ValueKey('editor.swatch.$hex'),
                onTap: () => onSelect(hex),
                radius: BcSize.touchTarget / 2,
                child: SizedBox.square(
                  dimension: BcSize.touchTarget,
                  child: Center(
                    child: AnimatedContainer(
                      duration: BcMotion.fast,
                      width: BcSize.swatch,
                      height: BcSize.swatch,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: on ? t.accent : t.border,
                          width: on ? 2.5 : 1,
                          strokeAlign: BorderSide.strokeAlignOutside,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
