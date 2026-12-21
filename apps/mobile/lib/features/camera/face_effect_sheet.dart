import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/l10n/labels.g.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:material_ui/material_ui.dart';

/// 시트에서 고른 결과. [effect] 가 null 이면 '없음'을 고른 것.
class FaceEffectPick {
  const new(this.effect);

  final FaceEffectDef? effect;
}

/// 얼굴 효과 고르기 (설계서 19.9). 묶음 탭 + 효과 격자.
///
/// 실제 안경을 쓴 얼굴이 보이면 가상 안경 묶음은 보여주지 않는다.
/// 닫기만 하면 null 을 돌려준다.
Future<FaceEffectPick?> showFaceEffectSheet(
  BuildContext context, {
  required FaceEffectCatalog catalog,
  required FaceEffectDef? selected,
  required bool wearsGlasses,
}) => showModalBottomSheet<FaceEffectPick>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  builder: (context) =>
      _FaceEffectSheet(catalog: catalog, selected: selected, wearsGlasses: wearsGlasses),
);

class _FaceEffectSheet extends StatefulWidget {
  const new({required this.catalog, required this.selected, required this.wearsGlasses});

  final FaceEffectCatalog catalog;
  final FaceEffectDef? selected;
  final bool wearsGlasses;

  @override
  State<_FaceEffectSheet> createState() => _FaceEffectSheetState();
}

class _FaceEffectSheetState extends State<_FaceEffectSheet> {
  late final List<FaceEffectDef> _available = widget.catalog.forFace(
    wearsGlasses: widget.wearsGlasses,
  );
  late final List<FaceEffectGroup> _groups = [
    for (final g in widget.catalog.groups)
      if (_available.any((e) => e.group == g.id)) g,
  ];
  late String _group = widget.selected?.group ?? _groups.first.id;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final p = BcTheme.of(context);
    final effects = [
      for (final e in _available)
        if (e.group == _group) e,
    ];
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.45,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: BcSpace.xxl),
            child: Text(l.faceEffectTray, style: theme.textTheme.titleMedium),
          ),
          const SizedBox(height: BcSpace.md),
          SizedBox(
            height: BcSize.touchTarget,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg),
              children: [
                for (final g in _groups)
                  Padding(
                    padding: const EdgeInsets.only(right: BcSpace.sm),
                    child: ChoiceChip(
                      label: Text(faceEffectGroupLabel(l, g.id)),
                      selected: g.id == _group,
                      showCheckmark: false,
                      onSelected: (_) => setState(() => _group = g.id),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: BcSpace.sm),
          Expanded(
            child: GridView.extent(
              maxCrossAxisExtent: BcSize.gridIconMax,
              padding: const EdgeInsets.all(BcSpace.lg),
              mainAxisSpacing: BcSpace.md,
              crossAxisSpacing: BcSpace.md,
              childAspectRatio: 0.8,
              children: [
                _Tile(
                  label: l.faceEffectNone,
                  icon: Icons.block,
                  selected: widget.selected == null,
                  onTap: () => Navigator.of(context).pop(const FaceEffectPick(null)),
                ),
                for (final e in effects)
                  _Tile(
                    label: faceEffectLabel(l, e.id),
                    icon: e.isGlasses
                        ? Icons.visibility_outlined
                        : e.sparkle || e.glitter > 0
                        ? Icons.auto_awesome
                        : Icons.face_outlined,
                    pro: e.tier == ToolTier.pro,
                    selected: widget.selected?.id == e.id,
                    accent: p.accent,
                    onTap: () => Navigator.of(context).pop(FaceEffectPick(e)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const new({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.pro = false,
    this.accent,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final bool pro;
  final Color? accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: pro ? '$label, PRO' : label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(BcRadius.md),
        child: Column(
          children: [
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: p.surface,
                        borderRadius: BorderRadius.circular(BcRadius.md),
                        border: Border.all(
                          color: selected ? (accent ?? p.accent) : p.border,
                          width: selected ? 2 : 1,
                        ),
                      ),
                      child: Icon(icon, color: p.textSecondary),
                    ),
                  ),
                  if (pro)
                    Positioned(
                      top: BcSpace.xs,
                      right: BcSpace.xs,
                      child: Text(
                        'PRO',
                        style: theme.textTheme.bodySmall?.copyWith(color: p.accentText),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: BcSpace.xs),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelMedium,
            ),
          ],
        ),
      ),
    );
  }
}
