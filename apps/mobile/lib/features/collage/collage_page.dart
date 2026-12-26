import 'dart:async';
import 'dart:math' as math;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/billing/entitlements_notifier.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/permissions/permission_flow.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/widgets/back_guard.dart';
import 'package:beautychange/core/widgets/bc_sheet.dart';
import 'package:beautychange/core/widgets/bc_top_bar.dart';
import 'package:beautychange/core/widgets/keep_words.dart';
import 'package:beautychange/core/widgets/photo_pick.dart';
import 'package:beautychange/features/collage/collage_maker.dart';
import 'package:beautychange/features/collage/collage_panels.dart';
import 'package:beautychange/features/collage/collage_pictures.dart';
import 'package:beautychange/features/collage/collage_stage.dart';
import 'package:beautychange/features/editor/editor_tabs.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// 콜라주 만들기 한 화면 (ADR 0049). 사진을 고르고 들어오면 바로 한 장으로 놓여 있고,
/// 아래 탭으로 틀·비율·여백·필터를, 사진을 누르면 그 사진만 고친다.
class CollagePage extends ConsumerStatefulWidget {
  const new({super.key, this.photos = const [], this.layout});

  /// 고른 사진 경로 (순서대로).
  final List<String> photos;

  /// 처음 틀 (네컷 찍기에서 오면 네컷 카드). 없으면 사진 수에 맞는 첫 틀.
  final String? layout;

  @override
  ConsumerState<CollagePage> createState() => _CollagePageState();
}

enum _Tab { layout, ratio, paper, filter }

class _CollagePageState extends ConsumerState<CollagePage> {
  late final CollageMaker _maker = ref.read(collageMakerProvider);
  late final CollagePictures _pictures = CollagePictures(
    _maker,
    onChanged: _repaint,
    onFailed: _lost,
  );

  late Collage _c;

  /// 작은 틀로 바꿔 자리가 없어진 사진. 큰 틀로 돌아가면 다시 넣는다.
  List<CollagePhoto> _spare = const [];
  int? _selected;
  _Tab _tab = _Tab.layout;
  bool _busy = false;

  /// 나갈 때 물어볼 만큼 손댔나 (저장하면 다시 false).
  bool _touched = false;

  @override
  void initState() {
    super.initState();
    final photos = [for (final p in widget.photos.take(collageMaxPhotos)) CollagePhoto(path: p)];
    final n = math.max(2, photos.length);
    final (w, h) = collageRatios.first;
    _c = Collage.start(
      builtInCollages.firstWhere((l) => l.strip == null && l.photos == n),
      photos: photos,
      aspect: w / h,
      paper: collagePapers.first,
      footer: DateFormat('yyyy.MM.dd').format(DateTime.now()),
    );
    if (builtInCollages.where((l) => l.id == widget.layout).firstOrNull case final l?) {
      _c = _c.withLayout(l).collage;
    }
    _pictures.want(_photos);
    for (final p in photos) {
      unawaited(_center(p.path));
    }
  }

  @override
  void dispose() {
    _pictures.dispose();
    super.dispose();
  }

  Iterable<CollagePhoto> get _photos => _c.photos.nonNulls;

  void _repaint() {
    if (mounted) setState(() {});
  }

  void _set(Collage c, {bool touched = true}) {
    setState(() {
      _c = c;
      _touched = _touched || touched;
    });
    _pictures.want(_photos);
  }

  /// 얼굴이 칸 가운데 오게 (손대기 전인 사진만).
  Future<void> _center(String path) async {
    final at = await _maker.focus(path);
    if (at == null || !mounted) return;
    CollagePhoto fix(CollagePhoto p) =>
        p == CollagePhoto(path: path, filter: p.filter, amount: p.amount)
        ? p.copyWith(cx: at.x, cy: at.y)
        : p;
    setState(() {
      _c = _c.copyWith(
        photos: [
          for (final p in _c.photos)
            if (p == null) null else fix(p),
        ],
      );
      _spare = [for (final p in _spare) fix(p)];
    });
  }

  /// 열 수 없는 사진은 칸에서 빼고 알린다.
  void _lost(String path) {
    if (!mounted) return;
    setState(() {
      _c = _c.copyWith(
        photos: [
          for (final p in _c.photos)
            if (p?.path == path) null else p,
        ],
      );
      _spare = [
        for (final p in _spare)
          if (p.path != path) p,
      ];
    });
    _toast(AppLocalizations.of(context).errorDecode);
  }

  void _toast(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  void _pickLayout(CollageLayout l) {
    final r = _c.withLayout(l, spare: _spare);
    _spare = r.spare;
    _selected = null;
    if (l.strip != null && _tab == _Tab.ratio) _tab = _Tab.layout;
    _set(r.collage);
  }

  /// 빈 칸을 누르면: 빈 칸 수만큼 골라 누른 칸부터 채운다.
  Future<void> _fill(int at) async {
    final paths = await pickPhotos(context, ref, max: _c.empty);
    if (paths.isEmpty || !mounted) return;
    final more = [for (final p in paths) CollagePhoto(path: p)];
    // 고르는 사이 칸이 바뀌었을 수 있다 → 지금 비어 있는 칸에만.
    final first = at < _c.photos.length && _c.photos[at] == null
        ? _c.withPhoto(at, more.removeAt(0))
        : _c;
    _set(first.filled(more));
    for (final p in paths.toSet()) {
      unawaited(_center(p));
    }
  }

  Future<void> _replace(int at) async {
    final path = (await pickPhotos(context, ref)).firstOrNull;
    if (path == null || !mounted || at >= _c.photos.length) return;
    final old = _c.photos[at];
    _set(
      _c.withPhoto(at, CollagePhoto(path: path, filter: old?.filter, amount: old?.amount ?? 100)),
    );
    unawaited(_center(path));
  }

  void _edit(int at, CollagePhoto Function(CollagePhoto) f) {
    final p = _c.photos[at];
    if (p != null) _set(_c.withPhoto(at, f(p)));
  }

  void _filter(String? id, int amount) {
    final at = _selected;
    if (at != null) {
      _edit(at, (p) => p.withFilter(id, amount));
    } else {
      _spare = [for (final p in _spare) p.withFilter(id, amount)];
      _set(_c.copyWith(photos: [for (final p in _c.photos) p?.withFilter(id, amount)]));
    }
  }

  Future<void> _footer() async {
    final l = AppLocalizations.of(context);
    final text = await askCollageFooter(context, l, _c.footer);
    if (text != null && mounted) _set(_c.copyWith(footer: text));
  }

  Future<bool> _confirmLeave() async {
    if (!_touched || _busy) return !_busy;
    final l = AppLocalizations.of(context);
    final stay = await showBcSheet(
      context,
      title: l.collageLeaveTitle,
      body: l.collageLeaveBody,
      primary: l.collageLeaveStay,
      secondary: l.collageLeaveGo,
    );
    return stay == false;
  }

  Future<void> _leave() async {
    if (await _confirmLeave() && mounted) context.popOrHome();
  }

  /// PRO 필터가 들어 있으면 고르게 한다 (편집기 저장과 같은 창). 그대로 갈 콜라주, 그만두면 null.
  Future<Collage?> _allowed() async {
    final gate = ref.read(paywallGateProvider);
    bool locked(CollagePhoto? p) {
      final plan = p == null ? null : CollageMaker.planOf(p);
      return plan != null && !gate.export(plan, ref.read(entitlementsProvider)).allowed;
    }

    if (!_c.photos.any(locked)) return _c;
    final l = AppLocalizations.of(context);
    final without = await showBcSheet(
      context,
      title: l.exportProTitle,
      body: l.exportProBody,
      primary: l.exportWithoutProButton,
      secondary: l.exportSeeProButton,
    );
    if (without == null || !mounted) return null;
    if (without) {
      return _c.copyWith(
        photos: [
          for (final p in _c.photos)
            if (locked(p)) p!.withFilter(null, 100) else p,
        ],
      );
    }
    await context.push(Routes.paywallFor(EvTrigger.proToolSave));
    return mounted && !_c.photos.any(locked) ? _c : null;
  }

  Future<String?> _render(Collage c, {required int longEdge, required bool watermark}) async {
    setState(() => _busy = true);
    try {
      return await _maker.render(
        c,
        longEdge: longEdge,
        watermark: watermark,
        retouchedLabel: ref.read(appSettingsProvider).retouchedLabel,
      );
    } on Object {
      if (mounted) _toast(AppLocalizations.of(context).collageSaveFailed);
      return null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final c = await _allowed();
    if (c == null || !mounted) return;
    final permission = await ensurePermission(context, ref, PermissionKind.photosAdd);
    if (!mounted) return;
    final decision = ref
        .read(paywallGateProvider)
        .export(RenderPlan.build(EditStack.empty), ref.read(entitlementsProvider));
    final path = await _render(
      c,
      longEdge: CollageMaker.saveEdge(c, decision.maxLongEdge),
      watermark: decision.watermark,
    );
    if (path == null || !mounted) return;
    var saved = false;
    if (permission.usable) {
      try {
        await ref.read(mediaLibraryProvider).save(path, album: l.appName);
        saved = true;
      } on EngineException {
        saved = false;
      }
    }
    if (!mounted) return;
    ref
        .read(analyticsProvider)
        .collageSave(layout: c.layout.id, photos: c.photos.length, saved: saved);
    if (!saved) {
      if (permission != PermissionState.permanentlyDenied) _toast(l.permPhotosAddDeniedBody);
      return;
    }
    _touched = false;
    unawaited(HapticFeedback.mediumImpact());
    final sharer = ref.read(sharerProvider);
    final stay = await showBcSheet(
      context,
      title: l.exportDoneTitle,
      primary: l.collageLeaveStay,
      secondary: l.commonDone,
      extra: (
        label: l.aiShareButton,
        icon: Icons.ios_share,
        onTap: () => unawaited(
          sharer
              .share(path, mime: 'image/jpeg')
              .then(
                (_) {},
                onError: (Object _) {
                  messenger.showSnackBar(SnackBar(content: Text(l.aiShareFailedToast)));
                },
              ),
        ),
      ),
    );
    if (stay == false && mounted) context.popOrHome();
  }

  /// 편집기로 넘겨 글자·스티커 붙이기. 표시·크기 제한은 편집기가 저장할 때 정한다.
  Future<void> _decorate() async {
    final c = await _allowed();
    if (c == null || !mounted) return;
    final path = await _render(c, longEdge: DartExporter.maxLongEdge, watermark: false);
    if (path == null || !mounted) return;
    await context.push(Routes.editorWith(source: path, category: ToolCategory.decor));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final ready = _c.full && !_busy;
    return BackGuard(
      canPop: !_touched && !_busy && context.canPop(),
      onBack: () => unawaited(_leave()),
      child: Scaffold(
        appBar: BcTopBar(
          close: true,
          closeTooltip: l.commonClose,
          onClose: () => unawaited(_leave()),
          title: l.collageTitle,
          fade: false,
          actions: [
            IconButton(
              key: const ValueKey('collage.decor'),
              tooltip: l.collageDecorButton,
              onPressed: ready ? () => unawaited(_decorate()) : null,
              icon: const Icon(Icons.draw_outlined),
            ),
            BcSaveButton(
              key: const ValueKey('collage.save'),
              label: l.commonSave,
              busy: _busy,
              busyLabel: l.exportSaving,
              onPressed: ready ? () => unawaited(_save()) : null,
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: LayoutBuilder(
            builder: (context, box) => Column(
              children: [
                Expanded(
                  child: IgnorePointer(
                    ignoring: _busy,
                    child: ColoredBox(
                      color: p.surface,
                      child: CollageStage(
                        collage: _c,
                        pictures: _pictures,
                        selected: _selected,
                        showDividers: _tab == _Tab.layout && _selected == null,
                        onSelect: (i) => setState(() => _selected = i),
                        onFill: (i) => unawaited(_fill(i)),
                        onChanged: _set,
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(BcSpace.lg, BcSpace.sm, BcSpace.lg, 0),
                  child: KeepWordsText(
                    key: const ValueKey('collage.hint'),
                    !_c.full
                        ? l.collageEmptyHint
                        : _selected == null && _tab == _Tab.layout
                        ? l.collageDividerHint
                        : _selected == null && _tab == _Tab.filter
                        ? l.collageFilterAll
                        : l.collageCellHint,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: p.textSecondary),
                  ),
                ),
                // 큰 글씨·낮은 화면에서도 사진이 절반은 보이게, 판은 그 안에서 넘겨 본다.
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: box.maxHeight * 0.5),
                  child: SingleChildScrollView(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: BcSize.contentMax),
                        child: IgnorePointer(ignoring: _busy, child: _panel(l)),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _panel(AppLocalizations l) {
    final at = _selected;
    final picked = at == null || at >= _c.photos.length ? null : _c.photos[at];
    if (at != null && picked != null) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CollageCellTools(
            onReplace: () => unawaited(_replace(at)),
            onTurn: () => _edit(at, (p) => p.turned()),
            onFlip: () => _edit(at, (p) => p.flipped()),
            onRemove: () {
              _selected = null;
              _set(_c.withPhoto(at, null));
            },
            onClose: () => setState(() => _selected = null),
          ),
          CollageFilterPanel(photo: picked, onChanged: _filter),
        ],
      );
    }
    final strip = _c.layout.strip != null;
    final first = _photos.firstOrNull;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        EditorTabs(
          keyPrefix: 'collage.tab',
          labels: [
            (_Tab.layout.name, l.collageTabLayout),
            // 네컷은 종이 비율이 정해져 있다.
            if (!strip) (_Tab.ratio.name, l.collageTabRatio),
            (_Tab.paper.name, l.collageTabPaper),
            if (first != null) (_Tab.filter.name, l.collageTabFilter),
          ],
          selected: _tab.name,
          onSelect: (id) => setState(() => _tab = _Tab.values.byName(id)),
        ),
        switch (_tab) {
          _Tab.layout => CollageLayoutPanel(collage: _c, onPick: _pickLayout),
          _Tab.ratio => CollageRatioPanel(
            aspect: _c.aspect,
            onPick: (a) => _set(_c.copyWith(aspect: a)),
          ),
          _Tab.paper => CollagePaperPanel(
            collage: _c,
            onChanged: _set,
            onFooter: () => unawaited(_footer()),
          ),
          _Tab.filter when first != null => CollageFilterPanel(photo: first, onChanged: _filter),
          _Tab.filter => const SizedBox.shrink(),
        },
        const SizedBox(height: BcSpace.sm),
      ],
    );
  }
}
