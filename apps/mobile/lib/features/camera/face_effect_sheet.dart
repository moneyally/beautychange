import 'dart:ui' as ui;

import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/l10n/labels.g.dart';
import 'package:beautychange/features/camera/fx/face_fx_thumb.dart';
import 'package:beautychange/features/camera/fx/face_model.dart';
import 'package:beautychange/features/camera/live/live_camera_engine.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:material_ui/material_ui.dart';

/// 시트에서 고른 결과. [effect] 가 null 이면 '없음'을 고른 것.
class FaceEffectPick {
  const new(this.effect) : make = false;

  /// [만들기]를 눌렀다.
  const new make() : effect = null, make = true;

  final FaceEffectDef? effect;
  final bool make;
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
  LiveThumbFrame? still,
}) => showModalBottomSheet<FaceEffectPick>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  builder: (context) => _FaceEffectSheet(
    catalog: catalog,
    selected: selected,
    wearsGlasses: wearsGlasses,
    still: still,
  ),
);

class _FaceEffectSheet extends StatefulWidget {
  const new({
    required this.catalog,
    required this.selected,
    required this.wearsGlasses,
    this.still,
  });

  /// 판을 연 순간의 내 모습. 칸마다 내 얼굴에 씌운 그림을 보여 준다 (얼굴이 없으면 견본 얼굴).
  final LiveThumbFrame? still;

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
  FacePhoto? _me;

  @override
  void initState() {
    super.initState();
    final still = widget.still;
    final face = still?.face;
    if (still == null || face == null) return;
    ui.decodeImageFromPixels(still.rgba, still.side, still.side, ui.PixelFormat.rgba8888, (image) {
      if (mounted) setState(() => _me = (image: image, face: face));
    });
  }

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
            // 글씨를 크게 쓰는 폰에서는 단추가 제목 밑으로 내려간다.
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(l.faceEffectTray, style: theme.textTheme.titleMedium),
                TextButton.icon(
                  key: const ValueKey('faceFx.make'),
                  style: TextButton.styleFrom(
                    minimumSize: const Size.square(BcSize.touchTarget),
                    padding: const EdgeInsets.symmetric(horizontal: BcSpace.sm),
                  ),
                  onPressed: () => Navigator.of(context).pop(const FaceEffectPick.make()),
                  icon: const Icon(Icons.auto_awesome_outlined, size: BcSpace.xl),
                  label: Text(widget.selected == null ? l.effectMakeStart : l.effectMakeFrom),
                ),
              ],
            ),
          ),
          const SizedBox(height: BcSpace.xs),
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
                    key: ValueKey('faceFx.${e.id}'),
                    label: faceEffectLabel(l, e.id),
                    preview: FaceFxThumb(effect: e, photo: _me),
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
    required this.selected,
    required this.onTap,
    this.icon,
    this.preview,
    super.key,
    this.pro = false,
    this.accent,
  });

  final String label;

  /// 효과 칸은 [preview](실제로 그린 그림), '없음' 칸만 [icon].
  final IconData? icon;
  final Widget? preview;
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
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(BcRadius.md),
                        child: preview ?? Icon(icon, color: p.textSecondary),
                      ),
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
