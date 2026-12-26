import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/l10n/labels.g.dart';
import 'package:beautychange/core/widgets/back_guard.dart';
import 'package:beautychange/core/widgets/bc_sheet.dart';
import 'package:beautychange/core/widgets/bc_top_bar.dart';
import 'package:beautychange/features/camera/effect_words.dart';
import 'package:beautychange/features/camera/fx/face_fx_thumb.dart';
import 'package:beautychange/features/camera/fx/face_model.dart';
import 'package:beautychange/features/camera/fx/fx_mix.dart';
import 'package:beautychange/features/camera/live/live_camera_engine.dart';
import 'package:beautychange/features/editor/param_deck.dart';
import 'package:beautychange/features/editor/swatch_row.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// 직접 만든 효과는 아직 이름이 없다 → '내가 만든 효과'.
String faceEffectName(AppLocalizations l, FaceEffectDef e) =>
    e.mix == null ? faceEffectLabel(l, e.id) : l.effectMadeName;

/// 내 효과 만들기 (ADR 0066): 카메라가 비친 채 아래 판에서 조각을 하나씩 골라 섞는다.
///
/// 바꿀 때마다 [onChanged] → 카메라 속 내 얼굴에 바로. [저장]하면 만든 것, 그만두면 null.
Future<EffectMix?> showEffectMaker(
  BuildContext context, {
  required EffectMix start,
  required FaceEffectCatalog catalog,
  required ValueChanged<EffectMix> onChanged,
  required bool wearsGlasses,
  required bool isPro,
  EffectWriter? byWords,
  LiveThumbFrame? still,
  math.Random? luck,
}) => showModalBottomSheet<EffectMix>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  // 얼굴이 어두워지면 색을 못 고른다. 얼굴을 잘못 건드려 만들던 것이 사라지지도 않게.
  barrierColor: Colors.transparent,
  isDismissible: false,
  enableDrag: false,
  showDragHandle: false,
  builder: (_) => EffectMakerPanel(
    start: start,
    catalog: catalog,
    onChanged: onChanged,
    wearsGlasses: wearsGlasses,
    isPro: isPro,
    byWords: byWords,
    still: still,
    luck: luck,
  ),
);

/// 만드는 판의 높이 (카메라가 이만큼 위로 올라간다).
double effectMakerHeight(BuildContext context) =>
    BcSpace.md * 2 +
    BcSpace.sm * 3 +
    BcSize.touchTarget * 4 +
    BcSize.makerPiece +
    MediaQuery.paddingOf(context).bottom;

class EffectMakerPanel extends StatefulWidget {
  const new({
    super.key,
    required this.start,
    required this.catalog,
    required this.onChanged,
    required this.wearsGlasses,
    required this.isPro,
    this.byWords,
    this.still,
    this.luck,
  });

  final EffectMix start;
  final FaceEffectCatalog catalog;
  final ValueChanged<EffectMix> onChanged;
  final bool wearsGlasses;
  final bool isPro;

  /// 말로 만들기 (ADR 0068). 서버가 없으면 null → 단추가 없다.
  final EffectWriter? byWords;
  final LiveThumbFrame? still;
  final math.Random? luck;

  @override
  State<EffectMakerPanel> createState() => _EffectMakerPanelState();
}

class _EffectMakerPanelState extends State<EffectMakerPanel> {
  /// 고르는 순서 = 많이 찾는 순서. 진짜 안경을 썼으면 안경은 빼고.
  late final List<MixSlot> _slots = [
    if (!widget.wearsGlasses) MixSlot.glasses,
    MixSlot.glitter,
    MixSlot.blush,
    MixSlot.gems,
    MixSlot.charm,
    MixSlot.falling,
  ];
  late EffectMix _mix = widget.wearsGlasses
      ? widget.start.put(MixSlot.glasses, null)
      : widget.start;
  late MixSlot _slot = _slots.firstWhere(
    (s) => _mix.pieces.containsKey(s),
    orElse: () => _slots.first,
  );
  MixTune? _tune;
  FacePhoto? _me;

  /// 주사위를 굴린 수 (같은 자리에서 조각이 바뀌어도 줄을 새로 맞춘다).
  int _rolls = 0;

  @override
  void initState() {
    super.initState();
    _open(_slot);
    final still = widget.still;
    final face = still?.face;
    if (still == null || face == null) return;
    ui.decodeImageFromPixels(still.rgba, still.side, still.side, ui.PixelFormat.rgba8888, (image) {
      if (mounted) setState(() => _me = (image: image, face: face));
    });
  }

  /// 고른 조각이 화면 밖이면 무엇을 쓰고 있는지 모른다 → 자리를 열 때 그 조각이 보이는 데서 시작한다.
  ScrollController _row = ScrollController();
  final Map<MixSlot, GlobalKey> _chips = {for (final s in MixSlot.values) s: GlobalKey()};

  @override
  void dispose() {
    _row.dispose();
    super.dispose();
  }

  void _open(MixSlot slot) {
    _slot = slot;
    // 자리를 옮기면 색부터 (가장 많이 만지는 것).
    _tune = null;
    _lineUp();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final chip = _chips[_slot]?.currentContext;
      if (chip != null && chip.mounted) {
        Scrollable.ensureVisible(chip, alignment: 0.5, duration: BcMotion.fast);
      }
    });
  }

  void _lineUp() {
    final at = _piecesHere().indexWhere((e) => e.id == _piece?.from);
    const step = BcSize.makerPiece + BcSpace.sm;
    final old = _row;
    _row = ScrollController(initialScrollOffset: math.max(0, at * step));
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  List<FaceEffectDef> _piecesHere() {
    final now = _piece;
    final list = FxMix.choices(_slot);
    final known = now == null || list.any((e) => e.id == now.from);
    return [
      // 고른 효과에만 있던 조각(곰의 볼 반짝이 같은 것)도 맨 앞에 보인다.
      if (!known) ?widget.catalog.byId(now.from),
      ...list,
    ];
  }

  MixPiece? get _piece => _mix.pieces[_slot];
  bool get _changed => _mix != widget.start;

  void _set(EffectMix next) {
    if (next == _mix) return;
    setState(() => _mix = next);
    widget.onChanged(next);
  }

  void _pick(FaceEffectDef? from) {
    unawaited(HapticFeedback.selectionClick());
    final now = _piece;
    // 다른 조각으로 바꿔도 고른 색·크기는 이어진다 (분홍 안경을 찾는 중이면 계속 분홍).
    _set(
      _mix.put(
        _slot,
        from == null
            ? null
            : now == null
            ? MixPiece(from.id)
            : MixPiece(
                from.id,
                color: now.color,
                lens: now.lens,
                amount: now.amount,
                size: now.size,
              ),
      ),
    );
  }

  /// 주사위: 두세 자리를 아무 조각으로. 무료로 쓰는 사람에겐 무료 조각만 나온다.
  void _shuffle() {
    unawaited(HapticFeedback.mediumImpact());
    final next = FxMix.surprise(
      widget.luck ?? math.Random(),
      slots: _slots,
      pro: widget.isPro,
      not: _mix,
    );
    _swap(next);
  }

  void _byWords(EffectWriter by) =>
      unawaited(showEffectWords(context, now: _mix, by: by, onMade: _swap));

  /// 여러 자리가 한 번에 바뀌었다 (주사위·말로 만들기) → 바뀐 것이 있는 자리를 연다.
  void _swap(EffectMix next) {
    setState(() {
      _mix = next;
      _rolls++;
      _open(_slots.firstWhere(next.pieces.containsKey, orElse: () => _slot));
    });
    widget.onChanged(next);
  }

  Future<void> _leave() async {
    if (_changed) {
      final l = AppLocalizations.of(context);
      final stay = await showBcSheet(
        context,
        title: l.effectMakeLeaveTitle,
        body: l.effectMakeLeaveBody,
        primary: l.editLeaveStay,
        secondary: l.collageLeaveGo,
      );
      if (stay != false || !mounted) return;
    }
    Navigator.of(context).pop();
  }

  static String _slotName(AppLocalizations l, MixSlot s) => switch (s) {
    MixSlot.glasses => l.effectSlotGlasses,
    MixSlot.glitter => l.effectSlotGlitter,
    MixSlot.blush => l.effectSlotBlush,
    MixSlot.gems => l.effectSlotGems,
    MixSlot.charm => l.effectSlotCharm,
    MixSlot.falling => l.effectSlotFalling,
  };

  String _tuneName(AppLocalizations l, MixTune t) => switch (t) {
    MixTune.color => _slot == MixSlot.glasses ? l.effectTuneFrame : l.effectTuneColor,
    MixTune.lens => l.effectTuneLens,
    MixTune.amount => _slot == MixSlot.blush ? l.effectTuneStrength : l.effectTuneAmount,
    MixTune.size => l.effectTuneSize,
  };

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return BackGuard(
      canPop: !_changed,
      onBack: () => unawaited(_leave()),
      child: SingleChildScrollView(
        key: const ValueKey('maker'),
        padding: EdgeInsets.only(
          top: BcSpace.md,
          bottom: BcSpace.md + MediaQuery.paddingOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg),
              child: Row(
                children: [
                  IconButton(
                    key: const ValueKey('maker.close'),
                    style: bcRoundStyle(BcTheme.of(context)),
                    tooltip: l.commonClose,
                    onPressed: _leave,
                    icon: const Icon(Icons.close),
                  ),
                  const SizedBox(width: BcSpace.sm),
                  Expanded(
                    child: Text(
                      l.effectMakeTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  if (widget.byWords case final by?) ...[
                    IconButton(
                      key: const ValueKey('maker.words'),
                      style: bcRoundStyle(BcTheme.of(context)),
                      tooltip: l.effectWordsOpen,
                      onPressed: () => _byWords(by),
                      icon: const Icon(Icons.chat_bubble_outline),
                    ),
                    const SizedBox(width: BcSpace.xs),
                  ],
                  IconButton(
                    key: const ValueKey('maker.shuffle'),
                    style: bcRoundStyle(BcTheme.of(context)),
                    tooltip: l.effectMakeShuffle,
                    onPressed: _shuffle,
                    icon: const Icon(Icons.casino_outlined),
                  ),
                  const SizedBox(width: BcSpace.xs),
                  BcSaveButton(
                    key: const ValueKey('maker.save'),
                    label: l.commonSave,
                    onPressed: _mix.isEmpty ? null : () => Navigator.of(context).pop(_mix),
                  ),
                ],
              ),
            ),
            const SizedBox(height: BcSpace.sm),
            _slotRow(l),
            const SizedBox(height: BcSpace.sm),
            _pieceRow(l),
            const SizedBox(height: BcSpace.sm),
            _tuneArea(l, theme),
          ],
        ),
      ),
    );
  }

  Widget _slotRow(AppLocalizations l) {
    final p = BcTheme.of(context);
    return SizedBox(
      height: BcSize.touchTarget,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg),
        child: Row(
          children: [
            for (final s in _slots)
              Padding(
                key: _chips[s],
                padding: const EdgeInsets.only(right: BcSpace.sm),
                child: ChoiceChip(
                  key: ValueKey('maker.slot.${s.name}'),
                  label: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_slotName(l, s)),
                      // 고른 자리에는 점 (지금 무엇무엇을 섞었는지 한눈에).
                      if (_mix.pieces.containsKey(s))
                        Container(
                          key: ValueKey('maker.slot.${s.name}.on'),
                          width: BcSpace.sm - BcSpace.xxs,
                          height: BcSpace.sm - BcSpace.xxs,
                          margin: const EdgeInsets.only(left: BcSpace.xs),
                          decoration: BoxDecoration(color: p.accent, shape: BoxShape.circle),
                        ),
                    ],
                  ),
                  selected: s == _slot,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => _open(s)),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _pieceRow(AppLocalizations l) {
    final now = _piece;
    final all = _piecesHere();
    return SizedBox(
      height: BcSize.makerPiece,
      child: ListView.separated(
        key: ValueKey('maker.pieces.${_slot.name}.$_rolls'),
        controller: _row,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg),
        itemCount: all.length + 1,
        separatorBuilder: (_, _) => const SizedBox(width: BcSpace.sm),
        itemBuilder: (context, i) {
          if (i == 0) {
            return _PieceTile(
              key: const ValueKey('maker.piece.none'),
              label: l.effectSlotNone,
              selected: now == null,
              onTap: () => _pick(null),
            );
          }
          final e = all[i - 1];
          return _PieceTile(
            key: ValueKey('maker.piece.${e.id}'),
            label: faceEffectLabel(l, e.id),
            pro: e.tier == ToolTier.pro,
            selected: now?.from == e.id,
            onTap: () => _pick(e),
            child: FaceFxThumb(
              effect: widget.catalog.ofMix(EffectMix({_slot: MixPiece(e.id)}))!,
              photo: _me,
              // 눈가 반짝이도 보이게 바짝 (귀·흩날림은 얼굴 둘레까지).
              room: _slot == MixSlot.charm || _slot == MixSlot.falling ? 1.32 : 0.98,
            ),
          );
        },
      ),
    );
  }

  Widget _tuneArea(AppLocalizations l, ThemeData theme) {
    final now = _piece;
    const height = BcSize.touchTarget * 2;
    if (now == null) {
      return SizedBox(
        height: height,
        child: _mix.isEmpty
            ? Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: BcSpace.xxl),
                      child: Text(
                        l.effectMakeHint,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: BcTheme.of(context).textSecondary,
                        ),
                      ),
                    ),
                  ),
                  // 말풍선만 보고는 모를 수 있어 처음엔 글자로도 둔다.
                  if (widget.byWords case final by?)
                    TextButton.icon(
                      key: const ValueKey('maker.wordsFirst'),
                      onPressed: () => _byWords(by),
                      icon: const Icon(Icons.chat_bubble_outline, size: BcSize.backIcon),
                      label: Text(l.effectWordsOpen),
                    ),
                ],
              )
            : null,
      );
    }
    final tunes = [
      for (final t in MixTune.values)
        if (FxMix.tunesOf(_slot, now.from).contains(t)) t,
    ];
    final tune = tunes.contains(_tune) ? _tune! : tunes.first;
    final p = BcTheme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (final t in tunes)
              TextButton(
                key: ValueKey('maker.tune.${t.name}'),
                style: TextButton.styleFrom(
                  minimumSize: const Size.square(BcSize.touchTarget),
                  padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg),
                  foregroundColor: t == tune ? p.textPrimary : p.textSecondary,
                  textStyle: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: t == tune ? FontWeight.w700 : FontWeight.w400,
                  ),
                ),
                onPressed: () => setState(() => _tune = t),
                child: Text(_tuneName(l, t)),
              ),
          ],
        ),
        switch (tune) {
          MixTune.color || MixTune.lens => _colors(l, now, lens: tune == MixTune.lens),
          MixTune.amount || MixTune.size => Padding(
            padding: const EdgeInsets.symmetric(horizontal: BcSpace.sm),
            child: SliderDeck(
              key: ValueKey('maker.deck.${tune.name}'),
              items: [
                DeckItem(
                  id: tune.name,
                  label: _tuneName(l, tune),
                  min: 0,
                  max: 100,
                  defaultValue: 50,
                  value: tune == MixTune.size ? now.size : now.amount,
                ),
              ],
              onChanged: (_, v) => _set(
                _mix.put(
                  _slot,
                  tune == MixTune.size ? now.copyWith(size: v) : now.copyWith(amount: v),
                ),
              ),
            ),
          ),
        },
      ],
    );
  }

  Widget _colors(AppLocalizations l, MixPiece now, {required bool lens}) {
    final value = lens ? now.lens : now.color;
    void put(String? c) =>
        _set(_mix.put(_slot, lens ? now.copyWith(lens: () => c) : now.copyWith(color: () => c)));
    return Row(
      children: [
        const SizedBox(width: BcSpace.sm),
        IconButton(
          key: const ValueKey('maker.color.original'),
          tooltip: l.effectTuneOriginal,
          onPressed: value == null ? null : () => put(null),
          icon: const Icon(Icons.format_color_reset_outlined),
        ),
        Expanded(
          child: SwatchRow(
            colors: FxMix.colorsFor(_slot),
            selected: value,
            onSelect: (c) {
              unawaited(HapticFeedback.selectionClick());
              put(c);
            },
          ),
        ),
      ],
    );
  }
}

/// 조각 한 칸: 내 얼굴에 그 조각만 얹은 그림.
class _PieceTile extends StatelessWidget {
  const new({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.pro = false,
    this.child,
  });

  final String label;
  final bool selected;
  final bool pro;
  final VoidCallback onTap;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: pro ? '$label, PRO' : label,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: BcSize.makerPiece,
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(BcRadius.md),
            border: Border.all(color: selected ? p.accent : p.border, width: selected ? 2.5 : 1),
          ),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(BcRadius.md),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [
              child ?? Icon(Icons.block, color: p.textSecondary),
              if (pro)
                Positioned(
                  top: BcSpace.xs,
                  right: BcSpace.xs,
                  child: DecoratedBox(
                    decoration: ShapeDecoration(color: p.textPrimary, shape: const StadiumBorder()),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: BcSpace.xs),
                      child: Text(
                        'PRO',
                        textScaler: TextScaler.noScaling,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(color: p.canvas),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
