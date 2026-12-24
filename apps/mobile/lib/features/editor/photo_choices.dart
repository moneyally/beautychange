import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/l10n/labels.g.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/features/editor/editor_tabs.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_makeup.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:beautychange/features/editor/live/per_face.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// 내 사진으로 고르기: 필터·메이크업 룩을 글자가 아니라 '내 사진에 입힌 그림'으로 고른다
/// (조사 docs/research/meitu_screens_2026-12-25.md 1·6번).

/// 작은 그림에 쓸 칸 (원본 0~1): 얼굴이 있으면 얼굴 둘레, 없으면 가운데 정사각형.
/// [room] = 얼굴 크기의 몇 배를 담나.
Rect choiceCrop(Size photo, FaceGeometry? face, {double aspect = 1, double room = 1.5}) {
  final w = photo.width;
  final h = photo.height;
  var side = math.min(w, h * aspect);
  var center = Offset(w / 2, h / 2);
  if (face != null) {
    final box = faceBox(face);
    side = math.min(side, math.max(box.width * w, box.height * h * aspect) * room);
    center = Offset(box.center.dx * w, box.center.dy * h);
  }
  final tall = side / aspect;
  final left = (center.dx - side / 2).clamp(0.0, w - side);
  final top = (center.dy - tall / 2).clamp(0.0, h - tall);
  return Rect.fromLTWH(left / w, top / h, side / w, tall / h);
}

/// 사진에서 [crop] 칸만 잘라 가로 [width] 픽셀로.
Future<ui.Image> _cut(ui.Image photo, Rect crop, int width) async {
  final src = Rect.fromLTWH(
    crop.left * photo.width,
    crop.top * photo.height,
    crop.width * photo.width,
    crop.height * photo.height,
  );
  final height = math.max(1, (width * src.height / src.width).round());
  final rec = ui.PictureRecorder();
  Canvas(rec).drawImageRect(
    photo,
    src,
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..filterQuality = FilterQuality.medium,
  );
  final pic = rec.endRecording();
  final out = await pic.toImage(width, height);
  pic.dispose();
  return out;
}

/// 필터 그림 하나의 픽셀 (화면 64dp × 2~3배 사이 — 131개를 다 넘겨도 가볍게).
const _filterPixels = 160;
const _lookPixels = 240;

/// 고를 때 쓰는 카드 하나: 그림 + 이름. 고른 것은 테두리와 ✓.
class _ChoiceCard extends StatelessWidget {
  const new({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    required this.child,
    required this.width,
    required this.height,
    this.pro = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget child;
  final double width;
  final double height;
  final bool pro;

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    final theme = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      selected: selected,
      label: [label, if (pro) 'PRO'].join(', '),
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(BcRadius.md),
        child: SizedBox(
          width: width,
          child: Column(
            children: [
              SizedBox(
                width: width,
                height: height,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(BcRadius.md),
                      child: ColoredBox(color: p.surface, child: child),
                    ),
                    if (selected)
                      DecoratedBox(
                        decoration: BoxDecoration(
                          border: Border.all(color: p.accent, width: 2.5),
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
                              style: theme.labelSmall?.copyWith(color: p.onAccent),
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
                style: theme.labelSmall?.copyWith(color: selected ? p.accentText : p.textSecondary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

double _nameLine(BuildContext context) {
  final style = Theme.of(context).textTheme.labelSmall;
  final size = style?.fontSize ?? BcType.caption.size;
  return BcSpace.xs + MediaQuery.textScalerOf(context).scale(size) * (style?.height ?? 1.4) + 2;
}

class _Fit extends StatelessWidget {
  const new(this.image);

  final ui.Image image;

  @override
  Widget build(BuildContext context) => RawImage(image: image, fit: BoxFit.cover);
}

/// 필터 고르기: 분류 탭 + 내 사진에 입힌 그림 줄 + ☆ (즐겨찾기는 카메라·템플릿 탭과 같은 별).
class FilterChoices extends ConsumerStatefulWidget {
  const new({
    super.key,
    required this.sourcePath,
    required this.face,
    required this.luts,
    required this.selected,
    required this.onSelect,
  });

  final String sourcePath;

  /// 그림에 넣을 얼굴 (없으면 사진 가운데).
  final FaceGeometry? face;
  final LutCache luts;
  final String? selected;
  final ValueChanged<String?> onSelect;

  @override
  ConsumerState<FilterChoices> createState() => _FilterChoicesState();
}

class _FilterChoicesState extends ConsumerState<FilterChoices> {
  static const double _cell = 68;
  static const double _gap = BcSpace.sm;

  final _scroll = ScrollController();
  final _done = <String, ui.Image>{};
  final _asked = <String>{};
  ui.Image? _base;
  Future<void>? _queue;
  int _gen = 0;
  String? _tab;

  List<FilterSlot> _slots = const [];

  @override
  void initState() {
    super.initState();
    _slots = _order();
    _scroll.addListener(_onScroll);
    unawaited(_load());
    // 이미 고른 필터가 있으면 그 자리부터 보인다.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final i = _slots.indexWhere((s) => s.id == widget.selected);
      if (i > 1) _scroll.jumpTo(_offsetOf(i));
      _onScroll();
    });
  }

  @override
  void didUpdateWidget(FilterChoices old) {
    super.didUpdateWidget(old);
    if (old.sourcePath != widget.sourcePath || old.face != widget.face) unawaited(_load());
  }

  @override
  void dispose() {
    _gen++;
    _scroll.dispose();
    _drop();
    super.dispose();
  }

  void _drop() {
    _base?.dispose();
    _base = null;
    for (final i in _done.values) {
      i.dispose();
    }
    _done.clear();
    _asked.clear();
  }

  List<FilterSlot> _order() => FilterOrder.build(
    filters: builtInFilters,
    categories: builtInFilterCategories,
    favorites: ref.read(appSettingsProvider).favoriteFilters,
  ).slots;

  Future<void> _load() async {
    final gen = ++_gen;
    try {
      final photo = await decodePhoto(widget.sourcePath, maxLongEdge: LivePhoto.quickLongEdge);
      final crop = choiceCrop(Size(photo.width.toDouble(), photo.height.toDouble()), widget.face);
      final base = await _cut(photo, crop, _filterPixels);
      photo.dispose();
      if (!mounted || gen != _gen) {
        base.dispose();
        return;
      }
      setState(() {
        _drop();
        _base = base;
      });
    } on Object {
      return; // 못 풀면 이름만 보인다.
    }
  }

  /// 보이는 칸만, 한 번에 하나씩 굽는다 (편집기·저장과 같은 색 계산).
  ui.Image? _imageOf(FilterDef f) {
    final hit = _done[f.id];
    final base = _base;
    if (hit != null || base == null || !_asked.add(f.id)) return hit;
    final gen = _gen;
    _queue = (_queue ?? Future<void>.value()).then((_) async {
      if (!mounted || gen != _gen) return;
      try {
        final out = await bakeLut(
          base,
          await widget.luts.table(f.id),
          amount: f.rearIntensity / 100,
        );
        if (!mounted || gen != _gen) {
          out.dispose();
          return;
        }
        setState(() => _done[f.id] = out);
      } on Object {
        return; // 색 표를 못 읽으면 원본 그림 그대로.
      }
    });
    return null;
  }

  double _offsetOf(int i) => math.min(i * (_cell + _gap), _scroll.position.maxScrollExtent);

  /// 넘기는 대로 위 탭이 따라간다.
  void _onScroll() {
    final i = ((_scroll.offset + _cell / 2) / (_cell + _gap)).floor().clamp(0, _slots.length - 1);
    final tab = _tabOf(_slots[i == 0 && _slots.length > 1 ? 1 : i]);
    if (tab != _tab) setState(() => _tab = tab);
  }

  static const _favoriteTab = 'favorite';

  String? _tabOf(FilterSlot s) => s.favorite ? _favoriteTab : s.filter?.category;

  void _jump(String tab) {
    final i = _slots.indexWhere((s) => _tabOf(s) == tab);
    if (i < 0) return;
    _scroll.animateTo(
      i == 1 ? 0 : _offsetOf(i),
      duration: MediaQuery.disableAnimationsOf(context) ? BcMotion.fast : BcMotion.sheet,
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final favorites = ref.watch(appSettingsProvider.select((s) => s.favoriteFilters));
    final id = widget.selected;
    final starred = favorites.contains(id);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: EditorTabs(
                keyPrefix: 'editor.filter.tab',
                small: true,
                labels: [
                  if (_slots.any((s) => s.favorite)) (_favoriteTab, l.templatesScopeFavorites),
                  for (final c in builtInFilterCategories) (c.id, filterCategoryLabel(l, c.id)),
                ],
                selected: _tab,
                onSelect: _jump,
              ),
            ),
            IconButton(
              key: const ValueKey('editor.filter.star'),
              tooltip: starred ? l.filterFavoriteRemove : l.filterFavoriteAdd,
              onPressed: id == null
                  ? null
                  : () => ref.read(appSettingsProvider.notifier).toggleFavorite(id),
              icon: Icon(
                starred ? Icons.star_rounded : Icons.star_border_rounded,
                color: starred ? p.accent : null,
              ),
            ),
          ],
        ),
        SizedBox(
          height: _cell + _nameLine(context),
          child: ListView.separated(
            key: const ValueKey('editor.filters'),
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg),
            itemCount: _slots.length,
            separatorBuilder: (_, _) => const SizedBox(width: _gap),
            itemBuilder: (context, i) {
              final f = _slots[i].filter;
              final base = _base;
              final image = f == null ? base : _imageOf(f) ?? base;
              return _ChoiceCard(
                key: ValueKey('editor.filter.${f?.id ?? 'none'}'),
                label: filterLabel(l, f?.id),
                selected: f?.id == widget.selected,
                pro: f?.isPro ?? false,
                width: _cell,
                height: _cell,
                onTap: () => widget.onSelect(f?.id),
                child: image == null ? const SizedBox.expand() : _Fit(image),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// 메이크업 룩 고르기: 내 얼굴에 그 룩을 칠한 그림 (미리보기·저장과 같은 화장 코드).
class LookChoices extends StatefulWidget {
  const new({
    super.key,
    required this.sourcePath,
    required this.face,
    required this.looks,
    required this.selected,
    required this.onSelect,
  });

  final String sourcePath;
  final FaceGeometry? face;
  final List<String> looks;

  /// 고른 룩. null = 아직 안 골랐다 (없음).
  final String? selected;

  /// null = 없음.
  final ValueChanged<String?> onSelect;

  @override
  State<LookChoices> createState() => _LookChoicesState();
}

class _LookChoicesState extends State<LookChoices> {
  static const double _w = 68;
  static const double _h = 86;

  /// 룩마다 한 번 칠해 둔 그림. 카드에서 바로 칠하면 화면이 바뀔 때마다(막대 끌기) 모든 카드의 번짐을 다시 칠한다.
  final Map<String, ui.Image> _cards = {};
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(LookChoices old) {
    super.didUpdateWidget(old);
    if (old.sourcePath != widget.sourcePath || old.face != widget.face) unawaited(_load());
  }

  @override
  void dispose() {
    _gen++;
    _drop();
    super.dispose();
  }

  void _drop() {
    for (final i in _cards.values) {
      i.dispose();
    }
    _cards.clear();
  }

  Future<void> _load() async {
    final gen = ++_gen;
    final face = widget.face;
    ui.Image? base;
    try {
      final photo = await decodePhoto(widget.sourcePath, maxLongEdge: 2 * LivePhoto.quickLongEdge);
      final size = Size(photo.width.toDouble(), photo.height.toDouble());
      final crop = choiceCrop(size, widget.face, aspect: _w / _h, room: 1.2);
      base = await _cut(photo, crop, _lookPixels);
      photo.dispose();
      if (!mounted || gen != _gen) return;
      setState(_drop); // 사진·얼굴이 바뀌었으면 옛 그림은 안 보여준다.
      for (final look in widget.looks) {
        final card = await _paintLook(base, makeupLooks[look], face, crop, size);
        if (!mounted || gen != _gen) {
          card.dispose();
          return;
        }
        setState(() => _cards[look] = card);
      }
    } on Object {
      return; // 못 풀면 이름만 보인다.
    } finally {
      base?.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    return SizedBox(
      height: _h + _nameLine(context),
      child: ListView.separated(
        key: const ValueKey('editor.looks'),
        scrollDirection: Axis.horizontal,
        itemCount: widget.looks.length + 1,
        separatorBuilder: (_, _) => const SizedBox(width: BcSpace.sm),
        itemBuilder: (context, i) {
          final look = i == 0 ? null : widget.looks[i - 1];
          return _ChoiceCard(
            key: ValueKey('editor.look.${look ?? 'none'}'),
            label: look == null ? l.editorLookNone : paramValueLabel(l, look),
            selected: look == widget.selected,
            width: _w,
            height: _h,
            onTap: () => widget.onSelect(look),
            child: switch ((look, _cards[look])) {
              (null, _) => Icon(Icons.block, color: p.textSecondary),
              (_, null) => const SizedBox.expand(),
              (_, final card?) => KeyedSubtree(
                key: ValueKey('editor.look.$look.drawn'),
                child: _Fit(card),
              ),
            },
          );
        },
      ),
    );
  }
}

/// 자른 사진 [base] 에 룩 [look] 을 칠한 카드 그림 (미리보기·저장과 같은 화장 코드).
Future<ui.Image> _paintLook(
  ui.Image base,
  MakeupRecipe? look,
  FaceGeometry? face,
  Rect crop,
  Size photo,
) async {
  final size = Size(base.width.toDouble(), base.height.toDouble());
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec)..drawImage(base, Offset.zero, Paint());
  if ((look, face) case (final m?, final f?)) {
    paintMakeup(
      canvas,
      size,
      m,
      [f],
      baseW: photo.width.round(),
      baseH: photo.height.round(),
      toOut: (x, y) => Offset(
        (x - crop.left) / crop.width * size.width,
        (y - crop.top) / crop.height * size.height,
      ),
    );
  }
  final pic = rec.endRecording();
  try {
    return await pic.toImage(base.width, base.height);
  } finally {
    pic.dispose();
  }
}
