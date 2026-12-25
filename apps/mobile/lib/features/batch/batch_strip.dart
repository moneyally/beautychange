import 'dart:ui' as ui;

import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:material_ui/material_ui.dart';

/// 줄에 있는 사진 귀퉁이 표시: 따로 고친 사진 · 저장하지 못한 사진.
enum BatchMark { own, failed }

/// 고른 사진들 한 줄 (보정을 입힌 작은 그림). 누르면 크게 보고, 끝의 + 로 더 넣는다.
class BatchStrip extends StatelessWidget {
  const new({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelect,
    required this.onAdd,
    required this.addLabel,
  });

  final List<({ui.Image? image, String label, BatchMark? mark})> items;
  final int selected;
  final ValueChanged<int> onSelect;

  /// null = 더 못 넣는다.
  final VoidCallback? onAdd;
  final String addLabel;

  static const double _cell = 64;

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    return SizedBox(
      height: _cell,
      child: ListView.separated(
        key: const ValueKey('batch.strip'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg),
        itemCount: items.length + (onAdd == null ? 0 : 1),
        separatorBuilder: (_, _) => const SizedBox(width: BcSpace.sm),
        itemBuilder: (context, i) {
          if (i == items.length) {
            return IconButton.outlined(
              key: const ValueKey('batch.add'),
              tooltip: addLabel,
              onPressed: onAdd,
              style: IconButton.styleFrom(
                fixedSize: const Size.square(_cell),
                side: BorderSide(color: p.border),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(BcRadius.md)),
              ),
              icon: const Icon(Icons.add),
            );
          }
          final item = items[i];
          final on = i == selected;
          return Semantics(
            button: true,
            selected: on,
            label: item.label,
            excludeSemantics: true,
            child: GestureDetector(
              key: ValueKey('batch.item.$i'),
              onTap: () => onSelect(i),
              child: AnimatedContainer(
                duration: BcMotion.fast,
                width: _cell,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(BcRadius.md),
                ),
                foregroundDecoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(BcRadius.md),
                  border: Border.all(color: on ? p.accent : p.border, width: on ? 2 : 1),
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (item.image case final image?) RawImage(image: image, fit: BoxFit.cover),
                    if (item.mark case final mark?)
                      Positioned(
                        right: BcSpace.xs,
                        bottom: BcSpace.xs,
                        child: DecoratedBox(
                          decoration: BoxDecoration(color: p.accent, shape: BoxShape.circle),
                          child: Padding(
                            padding: const EdgeInsets.all(BcSpace.xxs),
                            child: Icon(
                              switch (mark) {
                                BatchMark.own => Icons.edit,
                                BatchMark.failed => Icons.priority_high,
                              },
                              key: ValueKey('batch.mark.$i.${mark.name}'),
                              size: BcSpace.md,
                              color: p.onAccent,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
