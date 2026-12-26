import 'dart:async';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/billing/entitlements_notifier.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/permissions/permission_flow.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/storage/app_dirs.dart';
import 'package:beautychange/core/widgets/back_guard.dart';
import 'package:beautychange/core/widgets/bc_sheet.dart';
import 'package:beautychange/core/widgets/bc_top_bar.dart';
import 'package:beautychange/core/widgets/keep_words.dart';
import 'package:beautychange/core/widgets/photo_pick.dart';
import 'package:beautychange/core/widgets/picture_queue.dart';
import 'package:beautychange/features/batch/batch_look.dart';
import 'package:beautychange/features/batch/batch_maker.dart';
import 'package:beautychange/features/batch/batch_strip.dart';
import 'package:beautychange/features/editor/editor_tabs.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:beautychange/features/editor/param_deck.dart';
import 'package:beautychange/features/editor/photo_choices.dart';
import 'package:beautychange/features/editor/pro_steps.dart';
import 'package:beautychange/features/presets/preset_store.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:beautychange/features/projects/project_repository.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// 여러 장 보정 (ADR 0052): 고른 보정 한 벌이 모든 사진에 똑같이 들어간다. 한 장만 따로 고치는 건 편집기에 맡긴다.
class BatchPage extends ConsumerStatefulWidget {
  const new({super.key, this.photos = const []});

  final List<String> photos;

  @override
  ConsumerState<BatchPage> createState() => _BatchPageState();
}

/// 사진 한 장의 형편.
class _Shot {
  new(this.path);

  final String path;
  List<FaceGeometry> faces = const [];
  Map<String, int>? tone;

  /// 다 쟀나 (얼굴·밝기). 재기 전엔 얼굴 보정이 빠진 채로 보인다.
  bool measured = false;

  /// 편집기에서 따로 고친 기록. 있으면 공통 보정 대신 이것.
  EditStack? own;
  String? projectId;

  /// 마지막으로 보관함에 넣은 모습 ([Project.exportKey]).
  String? savedKey;
  bool failed = false;

  /// 지금 모습의 계획과, 무엇으로 만들었는지 (막대를 끄는 동안 스무 장 계획을 되풀이해 만들지 않게).
  RenderPlan? plan;
  (BatchLook, EditStack?, bool)? planFor;

  bool get hasFace => faces.any((f) => f.usable);
}

enum _Tab { filter, beauty, preset }

class _BatchPageState extends ConsumerState<BatchPage> {
  late final BatchMaker _maker = ref.read(batchMakerProvider);
  late final _pictures = PictureQueue<({String path, RenderPlan plan})>(
    make: (x) => _maker.thumb(x.path, x.plan),
    keyOf: (x) => (x.path, x.plan.hash),
    pathOf: (x) => x.path,
    onChanged: _repaint,
    onFailed: _lost,
  );

  final List<_Shot> _shots = [];
  BatchLook _look = const BatchLook();
  int _at = 0;
  _Tab _tab = _Tab.filter;
  bool _comparing = false;
  bool _measuring = false;

  /// 막대를 끄는 동안 작은 그림 스무 장을 계속 다시 만들지 않게, 멈춘 뒤에 한 번.
  Timer? _settle;

  /// 저장 중이면 (끝낸 장수, 전체).
  (int, int)? _saving;
  bool _stop = false;

  @override
  void initState() {
    super.initState();
    _add(widget.photos);
  }

  @override
  void dispose() {
    _settle?.cancel();
    _pictures.dispose();
    super.dispose();
  }

  void _repaint() {
    if (mounted) setState(() {});
  }

  void _add(List<String> paths) {
    final have = {for (final s in _shots) s.path};
    for (final p in paths) {
      if (_shots.length < batchMaxPhotos && have.add(p)) _shots.add(_Shot(p));
    }
    _draw();
    unawaited(_measure());
  }

  /// 한 장씩 얼굴·밝기를 잰다.
  Future<void> _measure() async {
    if (_measuring) return;
    _measuring = true;
    try {
      while (mounted) {
        final s = _shots.where((s) => !s.measured).firstOrNull;
        if (s == null) return;
        final got = await _maker.measure(s.path);
        s
          ..faces = got.faces
          ..tone = got.tone
          ..measured = true;
        if (!mounted) return;
        setState(() {});
        if (!_look.isEmpty) _draw();
      }
    } finally {
      _measuring = false;
    }
  }

  RenderPlan _planOf(EditStack stack, {String? sourceId}) => RenderPlan.build(
    stack,
    registry: ref.read(toolRegistryProvider),
    policy: ref.read(policyContextProvider),
    sourceId: sourceId,
  );

  EditStack _stack(_Shot s) => s.own ?? _look.stackFor(hasFace: s.hasFace, auto: s.tone);

  RenderPlan _plan(_Shot s) {
    final now = (_look, s.own, s.measured);
    if (s.planFor != now) {
      s
        ..planFor = now
        ..plan = _planOf(_stack(s));
    }
    return s.plan!;
  }

  void _draw() => _pictures.want([for (final s in _shots) (path: s.path, plan: _plan(s))]);

  void _set(BatchLook look) {
    setState(() => _look = look);
    _settle?.cancel();
    _settle = Timer(LivePhoto.toneSettle, _draw);
  }

  void _lost(String path) {
    if (!mounted) return;
    setState(() {
      _shots.removeWhere((s) => s.path == path);
      _at = _at.clamp(0, _shots.isEmpty ? 0 : _shots.length - 1);
    });
    _toast(AppLocalizations.of(context).errorDecode);
  }

  void _toast(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  void _remove() {
    setState(() {
      _shots.removeAt(_at);
      _at = _at.clamp(0, _shots.isEmpty ? 0 : _shots.length - 1);
    });
    _draw();
  }

  Future<void> _more() async {
    final paths = await pickPhotos(context, ref, max: batchMaxPhotos - _shots.length);
    if (paths.isEmpty || !mounted) return;
    setState(() => _add(paths));
  }

  /// 이 사진만 편집기로. 지금 보정을 그대로 들고 가고, 바꾸고 돌아오면 그 모습으로 남는다.
  Future<void> _editOne() async {
    final s = _shots[_at];
    final repo = ref.read(projectRepositoryProvider);
    final projects = ref.read(projectsProvider.notifier);
    var id = s.projectId;
    final before = _stack(s);
    final had = id == null ? null : await repo.find(id);
    if (id == null || had == null) {
      final dirs = await ref.read(appDirsProvider.future);
      final now = DateTime.now();
      id = 'batch${now.microsecondsSinceEpoch.toRadixString(36)}';
      try {
        await projects.save(
          Project(
            id: id,
            sourcePath: await dirs.adoptSource(s.path, id: id),
            stack: before,
            createdAt: now,
            updatedAt: now,
          ),
        );
      } on Object {
        if (mounted) _toast(AppLocalizations.of(context).errorDecode);
        return;
      }
    } else if (s.own == null) {
      // 앞서 안 바꾸고 나온 사진이다. 그 뒤에 바뀐 보정을 들고 가야 옛 모습으로 돌아가지 않는다.
      await projects.save(had.copyWith(stack: before, updatedAt: DateTime.now()));
    }
    if (!mounted) return;
    await context.push(Routes.editorWith(project: id));
    final after = await repo.find(id);
    if (!mounted || after == null) return;
    setState(() {
      s.projectId = id;
      if (_planOf(after.stack).hash != _planOf(before).hash) s.own = after.stack;
      // 편집기에서 이미 저장했으면 여기서 또 넣지 않는다.
      if (_savedThere(after)) s.savedKey = _keyOf(_planOf(after.stack));
    });
    _draw();
  }

  /// 저장할 조건으로 본 그 사진의 이름표 (편집기 저장과 같은 식).
  String _keyOf(RenderPlan plan) {
    final d = ref.read(paywallGateProvider).export(plan, ref.read(entitlementsProvider));
    return Project.exportKey(plan.hash, watermark: d.watermark, maxLongEdge: d.maxLongEdge);
  }

  /// 편집기에서 지금 모습 그대로(또는 PRO 만 빼고) 저장했나. 편집기 이름표에는 작업 번호가 들어가서 여기 것과 바로 견줄 수 없다.
  bool _savedThere(Project p) {
    final plan = _planOf(p.stack, sourceId: p.id);
    return p.isSavedAs(_keyOf(plan)) ||
        p.isSavedAs(_keyOf(_planOf(dropPro(p.stack, plan), sourceId: p.id)));
  }

  bool _changed(RenderPlan plan) => plan.steps.isNotEmpty;

  List<_Shot> get _todo => [
    for (final s in _shots)
      if (_plan(s) case final p when _changed(p) && s.savedKey != _keyOf(p)) s,
  ];

  bool _locked(RenderPlan plan) =>
      !ref.read(paywallGateProvider).export(plan, ref.read(entitlementsProvider)).allowed;

  /// PRO 가 섞였으면 한 번만 묻는다. true = 빼고, false = 그대로, null = 그만.
  Future<bool?> _askPro(List<_Shot> todo) async {
    if (!todo.any((s) => _locked(_plan(s)))) return false;
    final l = AppLocalizations.of(context);
    final without = await showBcSheet(
      context,
      title: l.exportProTitle,
      body: l.exportProBody,
      primary: l.exportWithoutProButton,
      secondary: l.exportSeeProButton,
    );
    if (without == null || !mounted) return null;
    if (without) return true;
    await context.push(Routes.paywallFor(EvTrigger.proToolSave));
    if (!mounted || todo.any((s) => _locked(_plan(s)))) return null;
    return false;
  }

  Future<void> _save() async {
    final l = AppLocalizations.of(context);
    final todo = _todo;
    final same =
        _shots.length -
        [
          for (final s in _shots)
            if (_changed(_plan(s))) s,
        ].length;
    final skipPro = await _askPro(todo);
    if (skipPro == null || !mounted) return;
    final permission = await ensurePermission(context, ref, PermissionKind.photosAdd);
    if (!mounted) return;
    if (!permission.usable) {
      if (permission != PermissionState.permanentlyDenied) _toast(l.permPhotosAddDeniedBody);
      return;
    }
    final settings = ref.read(appSettingsProvider);
    setState(() {
      _saving = (0, todo.length);
      _stop = false;
    });
    var (saved, failed, emptied) = (0, 0, 0);
    for (final (i, s) in todo.indexed) {
      if (_stop) break;
      if (i > 0) await _maker.rest();
      if (!mounted) return;
      var plan = _plan(s);
      final key = _keyOf(plan);
      if (skipPro) plan = _planOf(dropPro(_stack(s), plan));
      if (!_changed(plan)) {
        emptied++;
      } else {
        final d = ref.read(paywallGateProvider).export(plan, ref.read(entitlementsProvider));
        final ok = await _maker.save(
          s.path,
          plan,
          maxLongEdge: d.maxLongEdge,
          watermark: d.watermark,
          keepLocation: settings.keepLocation,
          withOriginal: settings.saveOriginal && s.savedKey == null,
          retouchedLabel: settings.retouchedLabel,
          album: l.appName,
        );
        if (!mounted) return;
        s.failed = !ok;
        if (ok) {
          saved++;
          s.savedKey = key;
        } else {
          failed++;
        }
      }
      setState(() => _saving = (i + 1, todo.length));
    }
    setState(() => _saving = null);
    ref.read(analyticsProvider).batchSave(photos: todo.length, saved: saved, failed: failed);
    if (saved == 0) {
      _toast(failed > 0 ? l.batchFailed(failed) : l.batchUnchanged(emptied + same));
      return;
    }
    unawaited(HapticFeedback.mediumImpact());
    final notes = [
      if (failed > 0) l.batchFailed(failed),
      if (emptied + same > 0) l.batchUnchanged(emptied + same),
      if (_maker.saver.takeSkippedOriginal()) l.saveOriginalSkipped,
    ];
    final stay = await showBcSheet(
      context,
      title: l.batchDoneTitle(saved),
      body: notes.isEmpty ? null : notes.join('\n'),
      primary: l.batchLeaveStay,
      secondary: l.commonDone,
    );
    if (stay == false && mounted) context.popOrHome();
  }

  bool get _dirty => _saving == null && _todo.isNotEmpty;

  Future<void> _leave() async {
    if (_saving != null) return;
    if (_dirty) {
      final l = AppLocalizations.of(context);
      final stay = await showBcSheet(
        context,
        title: l.batchLeaveTitle,
        body: l.batchLeaveBody,
        primary: l.batchLeaveStay,
        secondary: l.collageLeaveGo,
      );
      if (stay != false) return;
    }
    if (mounted) context.popOrHome();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    // 결제 화면에서 PRO 가 되어 돌아오면 저장 조건이 달라진다.
    ref.watch(entitlementsProvider);
    final saving = _saving;
    final can = saving == null && _todo.isNotEmpty;
    return BackGuard(
      canPop: !_dirty && saving == null && context.canPop(),
      onBack: () => unawaited(_leave()),
      child: Scaffold(
        appBar: BcTopBar(
          close: true,
          closeTooltip: l.commonClose,
          onClose: saving == null ? () => unawaited(_leave()) : null,
          title: l.batchTitle,
          fade: false,
          actions: [
            BcSaveButton(
              key: const ValueKey('batch.save'),
              label: l.commonSave,
              onPressed: can ? () => unawaited(_save()) : null,
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: _shots.isEmpty
              ? _empty(l)
              : LayoutBuilder(
                  builder: (context, box) => Column(
                    children: [
                      Expanded(
                        child: ColoredBox(
                          color: p.surface,
                          child: Center(child: _preview(l)),
                        ),
                      ),
                      ConstrainedBox(
                        constraints: BoxConstraints(maxHeight: box.maxHeight * 0.55),
                        child: SingleChildScrollView(
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: BcSize.contentMax),
                              child: saving == null ? _tools(l) : _progress(l, saving),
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

  Widget _empty(AppLocalizations l) => Center(
    child: Padding(
      padding: const EdgeInsets.all(BcSpace.xxl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          KeepWordsText(l.batchEmpty, textAlign: TextAlign.center),
          const SizedBox(height: BcSpace.lg),
          FilledButton(
            key: const ValueKey('batch.pick'),
            onPressed: () => unawaited(_more()),
            child: Text(l.collageAddPhoto),
          ),
        ],
      ),
    ),
  );

  Widget _preview(AppLocalizations l) {
    final s = _shots[_at];
    return Semantics(
      label: l.collageCellItem(_at + 1),
      child: GestureDetector(
        key: const ValueKey('batch.photo'),
        // 다른 화면과 같게: 누르고 있는 동안 원본.
        onLongPressStart: (_) => setState(() => _comparing = true),
        onLongPressEnd: (_) => setState(() => _comparing = false),
        onLongPressCancel: () => setState(() => _comparing = false),
        child: LivePhoto(
          key: ValueKey(s.path),
          sourcePath: s.path,
          plan: _comparing ? _planOf(EditStack.empty) : _plan(s),
          luts: ref.read(lutCacheProvider),
          faces: s.faces,
        ),
      ),
    );
  }

  Widget _progress(AppLocalizations l, (int, int) at) => Padding(
    padding: const EdgeInsets.all(BcSpace.xxl),
    child: Column(
      key: const ValueKey('batch.progress'),
      children: [
        Semantics(liveRegion: true, child: Text(l.batchProgress(at.$1, at.$2))),
        const SizedBox(height: BcSpace.md),
        LinearProgressIndicator(value: at.$2 == 0 ? null : at.$1 / at.$2),
        const SizedBox(height: BcSpace.md),
        TextButton(
          key: const ValueKey('batch.stop'),
          onPressed: _stop ? null : () => setState(() => _stop = true),
          child: Text(l.batchStop),
        ),
      ],
    ),
  );

  Widget _tools(AppLocalizations l) {
    final s = _shots[_at];
    final p = BcTheme.of(context);
    final presets = ref.watch(presetsProvider).value ?? const <BeautyPreset>[];
    final tab = _tab == _Tab.preset && presets.isEmpty ? _Tab.filter : _tab;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: BcSpace.sm),
        BatchStrip(
          items: [
            for (final (i, s) in _shots.indexed)
              (
                image: _pictures.of((path: s.path, plan: _plan(s))),
                label: l.collageCellItem(i + 1),
                mark: s.failed
                    ? BatchMark.failed
                    : s.own != null
                    ? BatchMark.own
                    : null,
              ),
          ],
          selected: _at,
          onSelect: (i) => setState(() => _at = i),
          onAdd: _shots.length < batchMaxPhotos ? () => unawaited(_more()) : null,
          addLabel: l.collageAddPhoto,
        ),
        Padding(
          padding: const EdgeInsets.only(left: BcSpace.lg, right: BcSpace.xs),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              KeepWordsText(
                key: const ValueKey('batch.hint'),
                s.own == null ? l.batchHint(_shots.length) : l.batchOwnHint,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: p.textSecondary),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (s.own != null)
                    IconButton(
                      key: const ValueKey('batch.together'),
                      tooltip: l.batchTogether,
                      onPressed: () {
                        // 따로 고친 것은 '내 필름'에 남긴다 — 다시 따로 고치면 새 작업으로.
                        setState(() {
                          s
                            ..own = null
                            ..projectId = null;
                        });
                        _draw();
                      },
                      icon: const Icon(Icons.link),
                    ),
                  Flexible(
                    child: TextButton(
                      key: const ValueKey('batch.one'),
                      onPressed: s.measured ? () => unawaited(_editOne()) : null,
                      child: Text(l.batchEditOne),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('batch.remove'),
                    tooltip: l.collageRemove,
                    onPressed: _remove,
                    icon: const Icon(Icons.delete_outline),
                  ),
                ],
              ),
            ],
          ),
        ),
        EditorTabs(
          keyPrefix: 'batch.tab',
          labels: [
            (_Tab.filter.name, l.collageTabFilter),
            (_Tab.beauty.name, l.batchTabBeauty),
            if (presets.isNotEmpty) (_Tab.preset.name, l.presetManageTitle),
          ],
          selected: tab.name,
          onSelect: (id) => setState(() => _tab = _Tab.values.byName(id)),
        ),
        switch (tab) {
          _Tab.filter => _filters(l),
          _Tab.beauty => _beauty(l),
          _Tab.preset => Padding(
            padding: const EdgeInsets.fromLTRB(BcSpace.lg, BcSpace.sm, BcSpace.lg, 0),
            child: Wrap(
              spacing: BcSpace.sm,
              children: [
                for (final x in presets)
                  ChoiceChip(
                    key: ValueKey('batch.preset.${x.id}'),
                    label: Text(x.name),
                    selected: _look.preset?.id == x.id,
                    onSelected: (on) => _set(_look.withPreset(on ? x : null)),
                  ),
              ],
            ),
          ),
        },
        const SizedBox(height: BcSpace.sm),
      ],
    );
  }

  Widget _beauty(AppLocalizations l) {
    final items = [
      // 얼굴이 한 장도 없으면 막대를 움직여도 바뀌는 게 없다.
      if (_shots.any((s) => s.hasFace))
        DeckItem(
          id: beautyAutoTool,
          toolId: beautyAutoTool,
          label: l.toolBeautyAuto,
          min: 0,
          max: 100,
          defaultValue: 0,
          value: _look.beauty,
        ),
      DeckItem(
        id: 'adjust.auto',
        // 도구 그림은 원탭 보정과 똑같은 요술봉이라, 나란히 놓일 땐 밝기 그림으로.
        icon: Icons.brightness_auto_outlined,
        label: l.toolAutoTone,
        min: 0,
        max: 100,
        defaultValue: 0,
        value: _look.tone,
      ),
    ];
    return Column(
      children: [
        // 막대가 하나뿐이면 아이콘 줄이 없어서 무슨 막대인지 이름을 적는다.
        if (items.length == 1)
          Padding(
            padding: const EdgeInsets.only(top: BcSpace.sm),
            child: Text(items.single.label, style: Theme.of(context).textTheme.labelMedium),
          ),
        SliderDeck(
          key: const ValueKey('batch.beauty'),
          items: items,
          onChanged: (id, v) =>
              _set(id == beautyAutoTool ? _look.copyWith(beauty: v) : _look.copyWith(tone: v)),
        ),
      ],
    );
  }

  Widget _filters(AppLocalizations l) {
    final id = _look.filter;
    final own = filterAmountOf(id);
    // 고르기 그림은 첫 사진으로 (사진을 넘길 때마다 백 장 넘게 다시 만들지 않게).
    final first = _shots.first;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (own != null)
          SliderDeck(
            key: ValueKey('batch.amount.$id'),
            items: [
              DeckItem(
                id: 'amount',
                label: l.paramAmount,
                icon: Icons.tune,
                min: 0,
                max: 100,
                defaultValue: own,
                value: _look.amount,
              ),
            ],
            onChanged: (_, v) => _set(_look.withFilter(id, v)),
          ),
        FilterChoices(
          key: ValueKey('batch.filters.${first.path}'),
          sourcePath: first.path,
          face: first.faces.firstOrNull,
          luts: ref.read(lutCacheProvider),
          selected: id,
          onSelect: (x) => _set(_look.withFilter(x, filterAmountOf(x) ?? 100)),
        ),
      ],
    );
  }
}
