import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/l10n/collage_labels.g.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/features/collage/collage_paint.dart';
import 'package:beautychange/features/editor/param_deck.dart';
import 'package:beautychange/features/editor/photo_choices.dart';
import 'package:beautychange/features/editor/swatch_row.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// 틀 고르기: 장수 칩(네컷 · 2~9) + 틀 그림 줄. 처음엔 지금 틀이 든 묶음이 펼쳐져 있다.
class CollageLayoutPanel extends StatefulWidget {
  const new({super.key, required this.collage, required this.onPick});

  final Collage collage;
  final ValueChanged<CollageLayout> onPick;

  @override
  State<CollageLayoutPanel> createState() => _CollageLayoutPanelState();
}

class _CollageLayoutPanelState extends State<CollageLayoutPanel> {
  /// 0 = 네컷, 나머지는 사진 장수.
  late int _group = _groupOf(widget.collage.layout);

  static int _groupOf(CollageLayout l) => l.strip != null ? 0 : l.photos;

  static final List<int> _groups = [
    0,
    ...{
      for (final l in builtInCollages)
        if (l.strip == null) l.photos,
    }.toList()..sort(),
  ];

  static const _cardH = 68.0;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final style = Theme.of(context).textTheme.labelSmall;
    final layouts = [
      for (final x in builtInCollages)
        if (_groupOf(x) == _group) x,
    ];
    final named = _group == 0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: BcSize.touchTarget,
          child: ListView.separated(
            key: const ValueKey('collage.groups'),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg),
            itemCount: _groups.length,
            separatorBuilder: (_, _) => const SizedBox(width: BcSpace.xs),
            itemBuilder: (context, i) => Center(
              child: ChoiceChip(
                key: ValueKey('collage.group.${_groups[i]}'),
                showCheckmark: false,
                label: Text(_groups[i] == 0 ? l.collageStripsChip : '${_groups[i]}'),
                selected: _groups[i] == _group,
                onSelected: (_) => setState(() => _group = _groups[i]),
              ),
            ),
          ),
        ),
        const SizedBox(height: BcSpace.xs),
        SizedBox(
          height: _cardH + (named ? MediaQuery.textScalerOf(context).scale(20) + BcSpace.xs : 0),
          child: ListView.separated(
            key: ValueKey('collage.layouts.$_group'),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg),
            itemCount: layouts.length,
            separatorBuilder: (_, _) => const SizedBox(width: BcSpace.md),
            itemBuilder: (context, i) {
              final x = layouts[i];
              final on = x.id == widget.collage.layout.id;
              final name = collageStripLabel(l, x.id);
              return Semantics(
                button: true,
                selected: on,
                label: name ?? l.collageLayoutItem(x.photos, i + 1),
                excludeSemantics: true,
                child: InkWell(
                  key: ValueKey('collage.layout.${x.id}'),
                  onTap: () => widget.onPick(x),
                  borderRadius: BorderRadius.circular(BcRadius.sm),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: BcSize.touchTarget),
                    child: Column(
                      children: [
                        SizedBox(
                          height: _cardH,
                          child: AspectRatio(
                            aspectRatio: x.strip?.aspect ?? widget.collage.aspect.clamp(0.7, 1.2),
                            child: CustomPaint(
                              painter: _LayoutIcon(
                                x,
                                line: on ? p.accent : p.textTertiary,
                                fill: on ? p.accentSoft : p.surface,
                              ),
                            ),
                          ),
                        ),
                        if (name != null) ...[
                          const SizedBox(height: BcSpace.xs),
                          Text(
                            name,
                            maxLines: 1,
                            style: style?.copyWith(color: on ? p.accentText : p.textSecondary),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// 틀 그림: 실제로 나뉘는 모양 그대로.
class _LayoutIcon extends CustomPainter {
  const new(this.layout, {required this.line, required this.fill});

  final CollageLayout layout;
  final Color line;
  final Color fill;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Collage.start(layout, photos: const [], aspect: 1, paper: '#FFFFFF');
    final boxes = layout.strip == null
        ? layout.node.place(CollageBox(1, 1, size.width - 2, size.height - 2), 3)
        : c.boxes(size.width, size.height);
    final stroke = Paint()
      ..color = line
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    if (layout.strip != null) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(0.75),
          const Radius.circular(BcSpace.xxs),
        ),
        stroke,
      );
    }
    for (final b in boxes) {
      final r = RRect.fromRectAndRadius(collageRect(b), const Radius.circular(BcSpace.xxs));
      canvas
        ..drawRRect(r, Paint()..color = fill)
        ..drawRRect(r, stroke);
    }
  }

  @override
  bool shouldRepaint(_LayoutIcon old) =>
      old.layout != layout || old.line != line || old.fill != fill;
}

/// 종이 비율 칩.
class CollageRatioPanel extends StatelessWidget {
  const new({super.key, required this.aspect, required this.onPick});

  final double aspect;
  final ValueChanged<double> onPick;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg, vertical: BcSpace.sm),
    child: Wrap(
      spacing: BcSpace.sm,
      runSpacing: BcSpace.xs,
      alignment: WrapAlignment.center,
      children: [
        for (final (w, h) in collageRatios)
          ChoiceChip(
            key: ValueKey('collage.ratio.${w}_$h'),
            showCheckmark: false,
            label: Text('$w:$h'),
            selected: (aspect - w / h).abs() < 0.001,
            onSelected: (_) => onPick(w / h),
          ),
      ],
    ),
  );
}

/// 여백·간격·모서리 막대 + 바탕색 + (네컷이면) 아래 글자.
class CollagePaperPanel extends StatelessWidget {
  const new({super.key, required this.collage, required this.onChanged, required this.onFooter});

  final Collage collage;
  final ValueChanged<Collage> onChanged;
  final VoidCallback onFooter;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final strip = collage.layout.strip != null;
    final start = Collage.start(
      collage.layout,
      photos: const [],
      aspect: collage.aspect,
      paper: collage.paper,
    );
    DeckItem item(String id, String label, IconData icon, int value, int first) => DeckItem(
      id: id,
      label: label,
      icon: icon,
      min: 0,
      max: 100,
      defaultValue: first,
      value: value,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SliderDeck(
            key: ValueKey('collage.deck.$strip'),
            items: [
              if (!strip) ...[
                item('margin', l.collageMargin, Icons.crop_free, collage.margin, start.margin),
                item('gap', l.collageGap, Icons.space_dashboard_outlined, collage.gap, start.gap),
              ],
              item('radius', l.collageRadius, Icons.rounded_corner, collage.radius, start.radius),
            ],
            onChanged: (id, v) => onChanged(switch (id) {
              'margin' => collage.copyWith(margin: v),
              'gap' => collage.copyWith(gap: v),
              _ => collage.copyWith(radius: v),
            }),
          ),
          Semantics(
            label: l.collagePaperColor,
            child: SwatchRow(
              colors: collagePapers,
              selected: collage.paper,
              onSelect: (hex) => onChanged(collage.copyWith(paper: hex)),
            ),
          ),
          if (strip)
            Padding(
              padding: const EdgeInsets.only(top: BcSpace.xs),
              child: OutlinedButton.icon(
                key: const ValueKey('collage.footer'),
                onPressed: onFooter,
                icon: const Icon(Icons.text_fields),
                label: Text(
                  collage.footer.trim().isEmpty ? l.collageFooter : collage.footer.trim(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 네컷 아래 글자 묻기. 그만두면 null, 비우고 완료하면 글자 없음.
Future<String?> askCollageFooter(BuildContext context, AppLocalizations l, String now) =>
    showDialog<String>(context: context, builder: (_) => _FooterDialog(l, now));

class _FooterDialog extends StatefulWidget {
  const new(this.l, this.now);

  final AppLocalizations l;
  final String now;

  @override
  State<_FooterDialog> createState() => _FooterDialogState();
}

class _FooterDialogState extends State<_FooterDialog> {
  late final _text = TextEditingController(text: widget.now);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _done() => Navigator.of(context).pop(_text.text.trim());

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.l.collageFooter),
    content: TextField(
      key: const ValueKey('collage.footer.field'),
      controller: _text,
      autofocus: true,
      maxLength: 24,
      decoration: InputDecoration(hintText: widget.l.collageFooterHint),
      onSubmitted: (_) => _done(),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(widget.l.commonCancel)),
      FilledButton(
        key: const ValueKey('collage.footer.done'),
        onPressed: _done,
        child: Text(widget.l.commonDone),
      ),
    ],
  );
}

/// 필터 고르기 + 세기. 고른 사진 하나 또는 모든 사진.
class CollageFilterPanel extends ConsumerWidget {
  const new({super.key, required this.photo, required this.onChanged});

  final CollagePhoto photo;
  final void Function(String? id, int amount) onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final id = photo.filter;
    final def = builtInFilters.where((f) => f.id == id).firstOrNull;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (def != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg),
            child: SliderDeck(
              key: ValueKey('collage.amount.$id'),
              items: [
                DeckItem(
                  id: 'amount',
                  label: l.paramAmount,
                  icon: Icons.tune,
                  min: 0,
                  max: 100,
                  defaultValue: def.rearIntensity,
                  value: photo.amount,
                ),
              ],
              onChanged: (_, v) => onChanged(id, v),
            ),
          ),
        FilterChoices(
          key: ValueKey('collage.filters.${photo.path}'),
          sourcePath: photo.path,
          face: ref.read(faceStoreProvider).cached(photo.path)?.firstOrNull,
          luts: ref.read(lutCacheProvider),
          selected: id,
          onSelect: (x) => onChanged(
            x,
            builtInFilters.where((f) => f.id == x).firstOrNull?.rearIntensity ?? 100,
          ),
        ),
      ],
    );
  }
}

/// 고른 사진 한 장에 할 수 있는 일.
class CollageCellTools extends StatelessWidget {
  const new({
    super.key,
    required this.onReplace,
    required this.onTurn,
    required this.onFlip,
    required this.onRemove,
    required this.onClose,
  });

  final VoidCallback onReplace;
  final VoidCallback onTurn;
  final VoidCallback onFlip;
  final VoidCallback onRemove;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final style = Theme.of(context).textTheme.labelSmall?.copyWith(color: p.textPrimary);
    return Padding(
      padding: const EdgeInsets.fromLTRB(BcSpace.sm, BcSpace.xs, 0, BcSpace.xs),
      child: Row(
        children: [
          for (final (id, icon, label, tap) in [
            ('replace', Icons.photo_library_outlined, l.collageReplace, onReplace),
            ('turn', Icons.rotate_90_degrees_cw_outlined, l.collageTurn, onTurn),
            ('flip', Icons.flip, l.collageFlip, onFlip),
            ('remove', Icons.delete_outline, l.collageRemove, onRemove),
          ])
            Expanded(
              child: Semantics(
                button: true,
                label: label,
                excludeSemantics: true,
                child: InkWell(
                  key: ValueKey('collage.cell.$id'),
                  onTap: tap,
                  borderRadius: BorderRadius.circular(BcRadius.md),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: BcSize.touchTarget),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(icon, size: BcSize.toolIcon, color: p.textPrimary),
                        const SizedBox(height: BcSpace.xxs),
                        Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          IconButton(
            key: const ValueKey('collage.cell.done'),
            tooltip: l.commonDone,
            onPressed: onClose,
            icon: const Icon(Icons.check),
          ),
        ],
      ),
    );
  }
}
