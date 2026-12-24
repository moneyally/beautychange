import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:material_ui/material_ui.dart';

/// 글자 탭 한 줄 (편집기 묶음·필터 분류): 고른 것만 포인트 색 + 아래 짧은 줄. 고른 탭이 늘 보이게 스스로 넘긴다.
class EditorTabs extends StatefulWidget {
  const new({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelect,
    required this.keyPrefix,
    this.small = false,
  });

  /// (id, 보이는 이름).
  final List<(String, String)> labels;
  final String? selected;
  final ValueChanged<String> onSelect;

  /// 탭 키 = `<keyPrefix>.<id>`.
  final String keyPrefix;

  /// 판 안쪽 분류처럼 작은 글자.
  final bool small;

  @override
  State<EditorTabs> createState() => _EditorTabsState();
}

class _EditorTabsState extends State<EditorTabs> {
  final _keys = <String, GlobalKey>{};

  @override
  void initState() {
    super.initState();
    _reveal(animate: false);
  }

  @override
  void didUpdateWidget(EditorTabs old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected) _reveal();
  }

  void _reveal({bool animate = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final at = _keys[widget.selected]?.currentContext;
      if (!mounted || at == null) return;
      Scrollable.ensureVisible(
        at,
        alignment: 0.5,
        duration: animate && !MediaQuery.disableAnimationsOf(context)
            ? BcMotion.sheet
            : Duration.zero,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    final theme = Theme.of(context).textTheme;
    final style = widget.small ? theme.labelMedium : theme.labelLarge;
    return SizedBox(
      height: BcSize.touchTarget,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: BcSpace.sm),
        child: Row(
          children: [
            for (final (id, label) in widget.labels)
              Semantics(
                key: _keys.putIfAbsent(id, GlobalKey.new),
                button: true,
                selected: id == widget.selected,
                label: label,
                excludeSemantics: true,
                child: InkWell(
                  key: ValueKey('${widget.keyPrefix}.$id'),
                  onTap: () => widget.onSelect(id),
                  borderRadius: BorderRadius.circular(BcRadius.sm),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: BcSize.touchTarget,
                      minHeight: BcSize.touchTarget,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: BcSpace.md),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            label,
                            maxLines: 1,
                            style: style?.copyWith(
                              color: id == widget.selected ? p.accentText : p.textSecondary,
                            ),
                          ),
                          const SizedBox(height: BcSpace.xxs),
                          AnimatedContainer(
                            duration: BcMotion.fast,
                            width: id == widget.selected ? BcSpace.lg : 0,
                            height: 2,
                            decoration: BoxDecoration(
                              color: p.accentText,
                              borderRadius: BorderRadius.circular(BcRadius.pill),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
