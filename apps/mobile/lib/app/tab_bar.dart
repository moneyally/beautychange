import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/widgets/bc_fade.dart';
import 'package:beautychange/core/widgets/bc_pressable.dart';
import 'package:material_ui/material_ui.dart';

/// 아래 탭 한 칸.
typedef BcTab = ({String label, IconData icon, IconData selectedIcon});

/// 아래 탭 줄 (오너 2026-12-25 '심플하게', ADR 0060): 선 아이콘만, 고른 칸은 꽉 찬 아이콘 + 옅은 회색 알약.
/// 한가운데는 카메라를 여는 셔터. 칸을 나누는 선은 없고 위로 지나가는 내용이 부드럽게 사라진다.
/// 이름은 안 그리지만 읽어 주기와 길게 누르기로 나온다.
class BcTabBar extends StatelessWidget {
  const new({
    super.key,
    required this.tabs,
    required this.selected,
    required this.onTap,
    required this.shutterLabel,
    required this.onShutter,
  });

  final List<BcTab> tabs;
  final int selected;
  final ValueChanged<int> onTap;

  /// 셔터의 읽어 주기 이름.
  final String shutterLabel;
  final VoidCallback onShutter;

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    final left = (tabs.length / 2).ceil();
    Widget tab(int i) => Expanded(
      child: _Tab(tab: tabs[i], selected: i == selected, onTap: () => onTap(i)),
    );
    return CustomPaint(
      painter: BcFadePainter(p.canvas),
      child: ColoredBox(
        color: p.canvas,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: BcSpace.sm, vertical: BcSpace.xs),
            child: Row(
              children: [
                // 셔터가 늘 한가운데 오게 양쪽을 같은 너비로 나눈다 (탭이 셋이어도).
                Expanded(child: Row(children: [for (var i = 0; i < left; i++) tab(i)])),
                _Shutter(label: shutterLabel, onTap: onShutter),
                Expanded(child: Row(children: [for (var i = left; i < tabs.length; i++) tab(i)])),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const new({required this.tab, required this.selected, required this.onTap});

  final BcTab tab;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    return Tooltip(
      message: tab.label,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        selected: selected,
        label: tab.label,
        child: BcPressable(
          child: GestureDetector(
            key: ValueKey('tab.${tab.label}'),
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: SizedBox(
              height: BcSize.touchTarget + BcSpace.sm,
              child: Center(
                child: AnimatedContainer(
                  duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : BcMotion.fast,
                  width: BcSize.tabPillW,
                  height: BcSize.tabPillH,
                  decoration: ShapeDecoration(
                    color: selected ? p.surfaceSelected : p.surfaceSelected.withValues(alpha: 0),
                    shape: const StadiumBorder(),
                  ),
                  child: Icon(
                    selected ? tab.selectedIcon : tab.icon,
                    size: BcSize.tabIcon,
                    color: selected ? p.textPrimary : p.textSecondary,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Shutter extends StatelessWidget {
  const new({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        label: label,
        child: BcPressable(
          child: GestureDetector(
            key: const ValueKey('tab.shutter'),
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Container(
              width: BcSize.tabShutter,
              height: BcSize.tabShutter,
              margin: const EdgeInsets.symmetric(horizontal: BcSpace.xs, vertical: BcSpace.xs),
              padding: const EdgeInsets.all(BcSpace.xs),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: p.textPrimary, width: 2.5),
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(shape: BoxShape.circle, color: p.textPrimary),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
