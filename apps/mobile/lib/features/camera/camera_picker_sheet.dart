import 'dart:async';
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/l10n/camera_labels.g.dart';
import 'package:beautychange/core/l10n/labels.g.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/features/camera/camera_controller.dart';
import 'package:beautychange/features/camera/face_fx/face_fx_thumb.dart';
import 'package:beautychange/features/camera/face_fx/face_model.dart';
import 'package:beautychange/features/camera/live/live_camera_engine.dart';
import 'package:beautychange/features/camera/look_bake.dart';
import 'package:beautychange/features/editor/editor_tabs.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:beautychange/features/templates/filter_thumbs.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// 카메라 고르는 판 (docs/design/CAMERA_REMODEL_PLAN.md ②): 지금 비친 내 모습 한 장에 입힌 카드들.
///
/// 판 위로 카메라가 그대로 보이고, 카드를 누르면 바로 바뀐다 (닫지 않아도 견줘 볼 수 있게).
/// [카메라] 탭 = 묶음, 옆 탭 = 필터 전부. 막대는 카메라면 진하기·입자, 필터면 세기 하나.
Future<void> showCameraPicker(BuildContext context, {LiveThumbFrame? still}) =>
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: false,
      // 위에 보이는 카메라 색을 그대로 봐야 해서 어둡게 덮지 않는다.
      barrierColor: Colors.transparent,
      backgroundColor: Colors.transparent,
      builder: (context) => Theme(
        data: buildTheme(Brightness.dark),
        child: CameraPickerSheet(still: still),
      ),
    );

/// 판 높이. 찍기 화면은 그동안 이만큼을 비워 미리보기를 통째로 위에 보여 준다.
double cameraPickerHeight(BuildContext context) => MediaQuery.sizeOf(context).height * 0.56;

class CameraPickerSheet extends ConsumerStatefulWidget {
  const new({super.key, this.still});

  /// 판을 연 순간의 프레임. 없으면(실시간 카메라가 아님) 견본 사진.
  final LiveThumbFrame? still;

  @override
  ConsumerState<CameraPickerSheet> createState() => _CameraPickerSheetState();
}

class _CameraPickerSheetState extends ConsumerState<CameraPickerSheet> {
  static const _mine = 'mine';
  static const _cameras = 'camera';
  static const _favorites = 'favorite';

  late String _tab = _tabOf(ref.read(cameraControllerProvider).slot);
  final _scroll = ScrollController();
  _StillCards? _cards;

  static String _tabOf(FilterSlot s) => s.saved != null
      ? _mine
      : s.camera != null || s.isOriginal
      ? _cameras
      : s.favorite
      ? _favorites
      : s.filter!.category;

  @override
  void initState() {
    super.initState();
    if (widget.still case final still?) {
      _cards = _StillCards(still, ref.read(lutCacheProvider));
    }
  }

  @override
  void dispose() {
    _cards?.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final s = ref.watch(cameraControllerProvider);
    final slots = [
      for (final (i, slot) in s.order.slots.indexed)
        if (_tabOf(slot) == _tab) (i, slot),
    ];
    return Container(
      key: const ValueKey('camera.picker'),
      height: cameraPickerHeight(context),
      decoration: BoxDecoration(
        color: p.surfaceRaised,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(BcRadius.xl)),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: EditorTabs(
                    keyPrefix: 'camera.picker.tab',
                    labels: [
                      if (s.order.slots.any((x) => x.saved != null)) (_mine, l.myEffectTitle),
                      (_cameras, l.cameraPickerCameras),
                      if (s.order.slots.any((x) => x.favorite))
                        (_favorites, l.templatesScopeFavorites),
                      for (final c in builtInFilterCategories) (c.id, filterCategoryLabel(l, c.id)),
                    ],
                    selected: _tab,
                    onSelect: (id) => setState(() {
                      _tab = id;
                      if (_scroll.hasClients) _scroll.jumpTo(0);
                    }),
                  ),
                ),
                IconButton(
                  tooltip: l.commonClose,
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.expand_more),
                ),
              ],
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) => GridView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(
                    BcSpace.lg,
                    BcSpace.sm,
                    BcSpace.lg,
                    BcSpace.lg,
                  ),
                  gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: BcSize.gridThumbMax,
                    mainAxisSpacing: BcSpace.md,
                    crossAxisSpacing: BcSpace.sm,
                    mainAxisExtent: _cardHeight(context, box.maxWidth),
                  ),
                  itemCount: slots.length,
                  itemBuilder: (context, i) {
                    final (index, slot) = slots[i];
                    return _LookCard(
                      key: ValueKey('camera.pick.${slot.id ?? 'original'}'),
                      slot: slot,
                      layer: s.layerAt(index),
                      cards: _cards,
                      selected: index == s.index,
                      onTap: () {
                        unawaited(HapticFeedback.selectionClick());
                        unawaited(ref.read(cameraControllerProvider.notifier).selectIndex(index));
                      },
                    );
                  },
                ),
              ),
            ),
            _Knobs(state: s),
          ],
        ),
      ),
    );
  }

  /// 정사각 그림 + 이름 한 줄. 한 줄에 몇 칸이 드는지는 격자가 정하므로 같은 셈으로 칸 너비를 구한다.
  double _cardHeight(BuildContext context, double room) {
    final width = room - BcSpace.lg * 2;
    final n = (width / (BcSize.gridThumbMax + BcSpace.sm)).ceil().clamp(1, 99);
    final cell = (width - BcSpace.sm * (n - 1)) / n;
    final style = Theme.of(context).textTheme.labelMedium;
    final line =
        MediaQuery.textScalerOf(context).scale(style?.fontSize ?? BcType.caption.size) *
        (style?.height ?? 1.4);
    return cell + BcSpace.xs + line.ceilToDouble();
  }
}

/// 카드 하나: 내 모습에 입힌 그림 + 이름. 고른 것은 흰 테두리 (사진 색을 해치지 않게).
class _LookCard extends ConsumerWidget {
  const new({
    super.key,
    required this.slot,
    required this.layer,
    required this.cards,
    required this.selected,
    required this.onTap,
  });

  final FilterSlot slot;
  final FilterLayer layer;
  final _StillCards? cards;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final label = slotLabel(l, slot);
    final pro = slot.filter?.isPro ?? false;
    final still = cards;
    final face = switch (slot.saved?.faceEffect) {
      final id? => ref.read(faceEffectCatalogProvider).byId(id),
      null => null,
    };
    return Semantics(
      button: true,
      selected: selected,
      label: [label, if (pro) 'PRO'].join(', '),
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(BcRadius.md),
        child: Column(
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(BcRadius.md),
                    child: ColoredBox(
                      color: p.surface,
                      child: face != null
                          ? (still == null
                                ? FaceFxThumb(effect: face)
                                : ListenableBuilder(
                                    listenable: still,
                                    builder: (context, _) => FaceFxThumb(
                                      effect: face,
                                      photo: still.faceFor(slot, layer),
                                    ),
                                  ))
                          : still == null
                          ? _SampleLook(slot: slot)
                          : ListenableBuilder(
                              listenable: still,
                              builder: (context, _) => _picture(still.imageFor(slot, layer)),
                            ),
                    ),
                  ),
                  if (selected)
                    DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(color: p.onCamera, width: 2.5),
                        borderRadius: BorderRadius.circular(BcRadius.md),
                      ),
                    ),
                  if (pro)
                    Positioned(
                      left: BcSpace.xs,
                      top: BcSpace.xs,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: p.accent,
                          borderRadius: BorderRadius.circular(BcRadius.pill),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: BcSpace.xs),
                          child: Text(
                            'PRO',
                            textScaler: TextScaler.noScaling,
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(color: p.onAccent),
                          ),
                        ),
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
              style: Theme.of(context).textTheme.labelMedium
                  ?.copyWith(color: selected ? p.textPrimary : p.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

/// 종이 테두리를 두른 카메라는 그림이 세로로 길다 → 잘리지 않게 통째로 넣는다.
Widget _picture(ui.Image? image) => image == null
    ? const SizedBox.expand()
    : RawImage(image: image, fit: image.width == image.height ? BoxFit.cover : BoxFit.contain);

/// 견본 사진 카드 (실시간 카메라가 아닐 때).
class _SampleLook extends ConsumerStatefulWidget {
  const new({required this.slot});

  final FilterSlot slot;

  @override
  ConsumerState<_SampleLook> createState() => _SampleLookState();
}

class _SampleLookState extends ConsumerState<_SampleLook> {
  ui.Image? _image;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final thumbs = ref.read(filterThumbsProvider);
    try {
      final image = await switch ((widget.slot.camera, widget.slot.filter)) {
        (final c?, _) => thumbs.ofCamera(c),
        (_, final f?) => thumbs.of(f),
        _ => thumbs.sample(),
      };
      if (mounted && image != null) setState(() => _image = image);
    } on Object {
      return; // 못 읽으면 이름만 보인다.
    }
  }

  @override
  Widget build(BuildContext context) => _picture(_image);
}

/// 판을 연 순간의 내 모습 한 장에 입힌 카드들. 보이는 칸만, 한 번에 하나씩 굽는다.
/// 막대를 움직여도 카드는 다시 굽지 않는다 (바로 위 진짜 화면이 바뀌고, 카드는 고르는 표지다).
class _StillCards extends ChangeNotifier {
  new(this.still, this.luts) {
    ui.decodeImageFromPixels(still.rgba, still.side, still.side, ui.PixelFormat.rgba8888, (image) {
      if (_gone) return image.dispose();
      _base = image;
      notifyListeners();
    });
  }

  /// 기억하는 카드 수 (한 장 약 0.4MB). 넘으면 오래된 것부터 놓고, 다시 보이면 다시 굽는다.
  static const _keep = 60;

  final LiveThumbFrame still;
  final LutCache luts;
  final _done = <String, ui.Image>{};
  final _asked = <String>{};
  ui.Image? _base;
  Future<void> _queue = Future.syncValue(null);
  bool _gone = false;

  /// 이 칸의 모양을 입힌 내 얼굴 (얼굴이 안 보이면 null → 견본 얼굴).
  FacePhoto? faceFor(FilterSlot slot, FilterLayer layer) {
    final image = slot.filter == null ? _base : imageFor(slot, layer) ?? _base;
    final face = still.face;
    return image == null || face == null ? null : (image: image, face: face);
  }

  ui.Image? imageFor(FilterSlot slot, FilterLayer layer) {
    final base = _base;
    final id = slot.id;
    if (base == null || id == null) return base;
    final hit = _done[id];
    if (hit != null || !_asked.add(id)) return hit;
    _queue = _queue.then((_) async {
      if (_gone) return;
      try {
        final out = await bakeLook(base, layer, luts, lens: still.lens);
        if (_gone) return out.dispose();
        while (_done.length >= _keep) {
          final old = _done.keys.first;
          _asked.remove(old);
          // 화면이 아직 쥐고 있을 수 있어 바로 놓지 않고 버리기만 한다 (쓰는 곳이 없어지면 정리된다).
          _done.remove(old);
        }
        _done[id] = out;
        notifyListeners();
      } on Object {
        return; // 색 표를 못 읽으면 이름만 보인다.
      }
    });
    return null;
  }

  @override
  void dispose() {
    _gone = true;
    super.dispose();
  }
}

/// 아래 손잡이. 카메라 = 한 줄 설명 + 진하기·입자, 필터 = 세기 + ☆, 원본 = 없음.
class _Knobs extends ConsumerWidget {
  const new({required this.state});

  final CameraViewState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final c = ref.read(cameraControllerProvider.notifier);
    final camera = state.camera;
    final f = state.filter;
    if (f == null) return SizedBox(height: MediaQuery.paddingOf(context).bottom);
    final starred = state.slot.favorite;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: p.border)),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          BcSpace.lg,
          BcSpace.sm,
          BcSpace.sm,
          BcSpace.sm + MediaQuery.paddingOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (camera != null) ...[
              if (state.slot.saved == null)
                Text(
                  cameraNote(l, camera.id),
                  key: const ValueKey('camera.picker.note'),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: p.textSecondary),
                ),
              _Knob(
                key: const ValueKey('camera.picker.strength'),
                label: l.cameraKnobStrength,
                value: state.intensity,
                onChanged: c.setIntensity,
                onReset: c.resetIntensity,
                onEnd: c.commitIntensity,
              ),
              _Knob(
                key: const ValueKey('camera.picker.grain'),
                label: l.cameraKnobGrain,
                value: state.grain,
                onChanged: c.setCameraGrain,
                onReset: () => c.setCameraGrain(50),
                onEnd: c.commitIntensity,
              ),
            ] else
              Row(
                children: [
                  Expanded(
                    child: _Knob(
                      key: const ValueKey('camera.picker.intensity'),
                      label: l.paramStrength,
                      value: state.intensity,
                      onChanged: c.setIntensity,
                      onReset: c.resetIntensity,
                      onEnd: c.commitIntensity,
                    ),
                  ),
                  if (state.slot.saved == null)
                    IconButton(
                      tooltip: starred ? l.filterFavoriteRemove : l.filterFavoriteAdd,
                      onPressed: c.toggleFavorite,
                      icon: Icon(starred ? Icons.star_rounded : Icons.star_border_rounded),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// 이름 + 막대 + 숫자. 두 번 누르면 정해 둔 값으로 (모든 화면 공통 약속).
class _Knob extends StatelessWidget {
  const new({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    required this.onReset,
    required this.onEnd,
  });

  final String label;
  final int value;
  final Future<void> Function(int) onChanged;
  final Future<void> Function() onReset;
  final VoidCallback onEnd;

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    final style = Theme.of(context).textTheme.labelMedium;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: BcSize.touchTarget),
      child: Row(
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: BcSize.touchTarget),
            child: Text(label, style: style),
          ),
          Expanded(
            child: GestureDetector(
              onDoubleTap: () => unawaited(onReset()),
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  activeTrackColor: p.onCamera,
                  inactiveTrackColor: p.onCamera.withValues(alpha: 0.24),
                  thumbColor: p.onCamera,
                  overlayColor: p.onCamera.withValues(alpha: 0.12),
                ),
                child: Slider(
                  value: value.toDouble(),
                  max: 100,
                  semanticFormatterCallback: (v) => '$label ${v.round()}',
                  onChanged: (v) => unawaited(onChanged(v.round())),
                  onChangeEnd: (_) => onEnd(),
                ),
              ),
            ),
          ),
          SizedBox(
            width: BcSize.touchTarget,
            child: Text('$value', textAlign: TextAlign.center, style: style),
          ),
        ],
      ),
    );
  }
}
