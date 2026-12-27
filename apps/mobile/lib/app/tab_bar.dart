import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/widgets/bc_glass.dart';
import 'package:beautychange/core/widgets/bc_pressable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// 탭 화면 위에 서랍(AI 탭)이 열려 있다 → 떠 있는 탭 알약을 숨긴다 (알약이 서랍 아래 줄을 덮지 않게).
/// 알약 자리(아래 여백)는 그대로 두어 탭 화면이 출렁이지 않는다.
class TabCovered extends Notifier<bool> {
  @override
  bool build() => false;

  // 켜기·끄기 두 값뿐이라 이름 있는 인자가 더 읽기 쉽다.
  // ignore: use_setters_to_change_properties
  void set({required bool on}) => state = on;
}

final tabCoveredProvider = NotifierProvider<TabCovered, bool>(TabCovered.new);

/// 아래 탭 한 칸.
typedef BcTab = ({String label, IconData icon, IconData selectedIcon});

/// 아래 탭 줄 (ADR 0060·0074): 선 아이콘만, 고른 칸은 꽉 찬 아이콘 + 옅은 회색 알약.
/// 한가운데는 카메라를 여는 셔터. 줄 전체가 떠 있는 유리 알약이고, 내용은 그 밑으로 지나간다(`extendBody`).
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
    // 떠 있는 유리 알약 (ADR 0074): 내용이 밑으로 지나가며 흐려 보이고, 알약 뒤 아래쪽은 바탕색으로 스며든다.
    final bottom = MediaQuery.paddingOf(context).bottom;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [p.canvas.withValues(alpha: 0), p.canvas],
          stops: const [0, 0.6],
        ),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          BcSpace.lg,
          BcSpace.xl,
          BcSpace.lg,
          bottom > 0 ? bottom : BcSpace.md,
        ),
        child: BcGlass(
          padding: const EdgeInsets.symmetric(horizontal: BcSpace.xs),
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
