import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/billing/entitlements_notifier.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/l10n/labels.g.dart';
import 'package:beautychange/core/permissions/permission_flow.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/storage/app_dirs.dart';
import 'package:beautychange/core/widgets/back_guard.dart';
import 'package:beautychange/core/widgets/bc_sheet.dart';
import 'package:beautychange/core/widgets/keep_words.dart';
import 'package:beautychange/core/widgets/photo_source.dart';
import 'package:beautychange/features/camera/live/live_camera_engine.dart';
import 'package:beautychange/features/camera/live/live_camera_preview.dart';
import 'package:beautychange/features/camera/video/video_look_bake.dart';
import 'package:beautychange/features/camera/video/video_shot.dart';
import 'package:beautychange/features/camera/video/video_stage.dart';
import 'package:beautychange/features/editor/editor_tabs.dart';
import 'package:beautychange/features/editor/param_deck.dart';
import 'package:beautychange/features/editor/photo_choices.dart';
import 'package:beautychange/features/templates/filter_thumbs.dart';
import 'package:beautychange/features/video/trim_bar.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// 앨범 영상 보정 (ADR 0057): 고르면 바로 재생되고, 필터를 누르면 바로 입혀 보이고, [저장] 때 한 번만 굽는다.
///
/// 보이는 것은 원본 재생 + 카메라 미리보기와 같은 그리기라서 고르는 동안 폰이 안 뜨거워진다.
class VideoPage extends ConsumerStatefulWidget {
  const new({super.key});

  /// 저장하는 가장 긴 길이. 더 길면 앞에서부터 이만큼이 골라져 있고 밀어서 옮긴다.
  static const longest = Duration(seconds: 60);

  /// 저장할 때 긴 변과 1초 장수 (4K·60장은 폰이 뜨거워지고 SNS 도 이만큼으로 줄인다).
  static const double longEdge = 1920;
  static const fps = 30;

  @override
  ConsumerState<VideoPage> createState() => _VideoPageState();
}

enum _Tab { filter, skin, trim }

/// 영상에 입힐 수 있는 필터. 반짝이는 얼굴·빛 자리를 장면마다 찾아야 해서 뺀다.
final List<FilterDef> videoFilters = [
  for (final f in builtInFilters)
    if ((f.effects['sparkle'] ?? 0) == 0) f,
];

class _VideoPageState extends ConsumerState<VideoPage> {
  String? _path;
  VideoStage? _stage;
  LiveLook? _look;
  bool _failed = false;
  bool _playing = false;
  bool _sound = true;
  bool _raw = false;
  _Tab _tab = _Tab.filter;

  FilterDef? _filter;
  int _amount = 0;
  int _smooth = 0;
  Duration _start = Duration.zero;
  Duration _end = Duration.zero;

  /// 굽는 중이면 0~1.
  double? _progress;

  /// 마지막으로 구운 것 — 저장한 뒤 공유하면 다시 굽지 않는다.
  ({String path, Object key})? _baked;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_pick()));
  }

  @override
  void dispose() {
    if (_progress != null) {
      unawaited(ref.read(videoRendererProvider).cancel().catchError((Object _) {}));
    }
    _close();
    super.dispose();
  }

  void _close() {
    final stage = _stage;
    _stage = null;
    stage?.position.removeListener(_loop);
    if (stage != null) unawaited(stage.dispose());
    _look?.dispose();
    _look = null;
    for (final path in [?_path, ?_baked?.path]) {
      // 고른 영상의 복사본과 구운 파일. 앨범에 있는 것은 그대로다.
      unawaited(File(path).delete().then((_) {}, onError: (Object _) {}));
    }
    _path = null;
    _baked = null;
  }

  /// 고쳤는데 아직 저장도 공유도 안 했나.
  bool get _dirty {
    final stage = _stage;
    if (stage == null) return false;
    final whole = stage.length < VideoPage.longest ? stage.length : VideoPage.longest;
    final touched =
        _filter != null || _smooth > 0 || !_sound || _start > Duration.zero || _end != whole;
    return touched && _kept != _choice;
  }

  /// 지금 고른 값과, 마지막으로 저장·공유한 값.
  Object get _choice => (_filter?.id, _amount, _smooth, _sound, _start, _end);
  Object? _kept;

  void _leave() => context.popOrHome();

  Future<void> _askLeave() async {
    if (_progress != null) return;
    if (_dirty && !await confirmLeave(context)) return;
    if (mounted) _leave();
  }

  Future<void> _pick() async {
    String? path;
    try {
      path = await ref.read(systemVideoPickerProvider)();
    } on PlatformException {
      path = null;
    }
    if (!mounted) return;
    if (path == null) {
      // 안 고르고 돌아왔다. 처음이면 홈으로.
      if (_stage == null) _leave();
      return;
    }
    _close();
    _path = path;
    final stage = ref.read(albumStageProvider)(path);
    setState(() => _failed = false);
    try {
      await stage.load();
      if (stage.length <= Duration.zero || stage.size.isEmpty) throw const FormatException();
    } on Object {
      unawaited(stage.dispose());
      if (mounted) setState(() => _failed = true);
      return;
    }
    if (!mounted) {
      unawaited(stage.dispose());
      return;
    }
    _stage = stage;
    _start = Duration.zero;
    _end = stage.length < VideoPage.longest ? stage.length : VideoPage.longest;
    _look = LiveLook.replay(_shot(), stage.view);
    stage.position.addListener(_loop);
    setState(() => _playing = true);
    await stage.play();
  }

  /// 고른 구간만 되풀이한다.
  void _loop() {
    final stage = _stage;
    if (stage == null || !_playing || _dragging || _seeking) return;
    final at = stage.position.value;
    if (at < _end && at >= _start - const Duration(milliseconds: 400)) return;
    // 옮겨 가는 동안에도 재생 시각이 온다 — 한 번만 부른다.
    _seeking = true;
    unawaited(stage.seek(_start).whenComplete(() => _seeking = false));
  }

  bool _dragging = false;
  bool _seeking = false;

  /// 지금 고른 모양. [withFilter] 끔 = PRO 필터 없이 저장, [original] = 비교하는 동안 아무것도 안 입힘.
  VideoShot _shot({bool withFilter = true, bool original = false}) {
    final size = _stage!.size;
    final f = withFilter && !original ? _filter : null;
    return VideoShot(
      path: _path!,
      lens: CameraLens.rear,
      flip: false,
      frame: size,
      aspectRatio: size.aspectRatio,
      layer: FilterLayer.of(f, CameraLens.rear, _amount),
      beauty: [
        if (_smooth > 0 && !original)
          RenderStep(
            tool: ToolRegistry.builtIn['skin.smooth']!,
            op: EditOp(
              id: 'video.smooth',
              type: 'skin.smooth',
              params: {'amount': _smooth},
              createdAt: DateTime.utc(2026),
            ),
            params: {'amount': _smooth},
          ),
      ],
      track: OverlayTrack(),
      takenAt: DateTime.now(),
      hasSound: true,
      filterId: f?.id,
      maxLongEdge: VideoPage.longEdge,
    );
  }

  void _changed(VoidCallback change) {
    setState(change);
    _look?.show(_shot());
  }

  void _toggle() {
    final stage = _stage;
    if (stage == null || _progress != null) return;
    setState(() => _playing = !_playing);
    unawaited(_playing ? stage.play() : stage.pause());
  }

  Future<void> _save({required bool share, bool withoutPro = false}) async {
    final stage = _stage;
    if (stage == null || _progress != null) return;
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    void toast(String text) => messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));

    final shot = _shot(withFilter: !withoutPro);
    final plan = capturePlan(shot.layer, beauty: shot.beauty);
    final decision = ref.read(paywallGateProvider).export(plan, ref.read(entitlementsProvider));
    if (!decision.allowed) {
      final without = await showBcSheet(
        context,
        title: l.captureProTitle,
        body: l.captureProBody,
        primary: l.captureWithoutProButton,
        secondary: l.exportSeeProButton,
      );
      if (!mounted || without == null) return;
      if (without) return await _save(share: share, withoutPro: true);
      await context.push(Routes.paywallFor(EvTrigger.proToolSave));
      if (mounted && ref.read(entitlementsProvider).isPro) await _save(share: share);
      return;
    }
    final permission = share
        ? PermissionState.denied
        : await ensurePermission(context, ref, PermissionKind.photosAdd);
    if (!mounted) return;
    if (!share && !permission.usable) {
      if (permission != PermissionState.permanentlyDenied) toast(l.permPhotosAddDeniedBody);
      return;
    }

    final trimmed = _start > Duration.zero || _end < stage.length;
    final watch = Stopwatch()..start();
    void log(EvEnding ending) => ref
        .read(analyticsProvider)
        .albumVideoSave(
          seconds: (_end - _start).inSeconds,
          waitMs: watch.elapsedMilliseconds,
          trimmed: trimmed,
          filterId: shot.filterId ?? 'original',
          ending: ending,
        );
    _raw = false;
    _look?.show(_shot());
    // 재생과 굽기가 같이 돌면 둘 다 느려지고 뜨겁다.
    unawaited(stage.pause());
    setState(() => _progress = 0);
    try {
      final key = (plan.hash, _start, _end, _sound, decision.watermark);
      var path = _baked?.key == key ? _baked!.path : null;
      if (path == null) {
        final dirs = await ref.read(appDirsProvider.future);
        final out =
            '${(await dirs.exports).path}/video_${DateTime.now().microsecondsSinceEpoch}.mp4';
        final job = await videoJobOf(
          shot,
          file: stage.size,
          length: stage.length,
          outPath: out,
          withFilter: true,
          sound: _sound,
          watermark: decision.watermark,
          start: _start,
          end: trimmed ? _end : null,
          maxFps: VideoPage.fps,
        );
        final made = await ref
            .read(videoRendererProvider)
            .render(
              job,
              onProgress: (v) {
                if (mounted && _progress != null) setState(() => _progress = v);
              },
            );
        path = made.path;
        if (!mounted) return;
        _baked = (path: path, key: key);
      }
      _kept = _choice;
      if (share) {
        log(EvEnding.shared);
        try {
          await ref.read(sharerProvider).share(path, mime: 'video/mp4');
        } on Object {
          toast(l.aiShareFailedToast);
        }
      } else {
        await ref.read(mediaLibraryProvider).save(path, album: l.appName);
        log(EvEnding.saved);
        unawaited(HapticFeedback.mediumImpact());
        toast(l.captureSavedToast);
      }
    } on EngineException catch (e) {
      final stopped = e.code == EngineErrorCode.cancelled;
      log(stopped ? EvEnding.cancelled : EvEnding.failed);
      if (!stopped) toast(l.videoSaveFailed);
    } finally {
      if (mounted) {
        setState(() => _progress = null);
        if (_playing) unawaited(_stage?.play());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final stage = _stage;
    final busy = _progress != null;
    return BackGuard(
      canPop: !busy && !_dirty && context.canPop(),
      onBack: () => unawaited(_askLeave()),
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            key: const ValueKey('video.close'),
            tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
            onPressed: busy ? null : () => unawaited(_askLeave()),
            icon: const Icon(Icons.close),
          ),
          title: Text(l.videoEditTitle),
          actions: [
            if (stage != null) ...[
              IconButton(
                key: const ValueKey('video.share'),
                tooltip: l.captureReviewShare,
                onPressed: busy ? null : () => unawaited(_save(share: true)),
                icon: const Icon(Icons.ios_share),
              ),
              Padding(
                padding: const EdgeInsets.only(right: BcSpace.lg),
                child: FilledButton(
                  key: const ValueKey('video.save'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(BcSize.touchTarget, BcSpace.huge),
                    padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg),
                  ),
                  onPressed: busy ? null : () => unawaited(_save(share: false)),
                  child: Text(l.captureReviewSave),
                ),
              ),
            ],
          ],
        ),
        body: SafeArea(
          top: false,
          child: stage == null
              ? _Waiting(failed: _failed, onPick: () => unawaited(_pick()))
              : Column(
                  children: [
                    Expanded(child: _screen(context, stage)),
                    if (busy) _saving(context) else _panel(context, stage),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _screen(BuildContext context, VideoStage stage) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final style = IconButton.styleFrom(
      foregroundColor: p.onCamera,
      backgroundColor: p.camera.withValues(alpha: 0.35),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg, vertical: BcSpace.sm),
      child: Center(
        child: AspectRatio(
          aspectRatio: stage.size.aspectRatio,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(BcRadius.lg),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Semantics(
                  button: true,
                  label: _playing ? l.videoEditPause : l.videoEditPlay,
                  child: GestureDetector(
                    key: const ValueKey('video.screen'),
                    onTap: _toggle,
                    child: LiveCameraPreview(look: _look!),
                  ),
                ),
                if (!_playing)
                  IgnorePointer(
                    child: Center(
                      child: Icon(
                        Icons.play_arrow_rounded,
                        size: BcSize.shutter,
                        color: p.onCamera.withValues(alpha: 0.9),
                      ),
                    ),
                  ),
                Positioned(
                  right: BcSpace.xs,
                  bottom: BcSpace.xs,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: BcSpace.xs,
                    children: [
                      IconButton(
                        key: const ValueKey('video.sound'),
                        tooltip: _sound ? l.videoSoundOn : l.videoSoundOff,
                        style: style,
                        onPressed: () {
                          setState(() => _sound = !_sound);
                          unawaited(stage.setSound(on: _sound));
                        },
                        icon: Icon(_sound ? Icons.volume_up_outlined : Icons.volume_off_outlined),
                      ),
                      if (_filter != null || _smooth > 0)
                        IconButton(
                          key: const ValueKey('video.compare'),
                          tooltip: l.editorCompare,
                          isSelected: _raw,
                          style: style,
                          onPressed: () {
                            setState(() => _raw = !_raw);
                            _look?.show(_shot(original: _raw));
                          },
                          icon: const Icon(Icons.compare_outlined),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _saving(BuildContext context) {
    final l = AppLocalizations.of(context);
    final value = _progress!;
    return Padding(
      padding: const EdgeInsets.all(BcSpace.lg),
      child: Column(
        spacing: BcSpace.md,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              l.videoSaving((value * 100).round()),
              key: const ValueKey('video.progress'),
              style: Theme.of(context).textTheme.labelLarge
                  ?.copyWith(fontFeatures: const [ui.FontFeature.tabularFigures()]),
            ),
          ),
          LinearProgressIndicator(
            value: value,
            minHeight: BcSpace.sm,
            borderRadius: BorderRadius.circular(BcRadius.pill),
          ),
          TextButton(
            key: const ValueKey('video.cancel'),
            onPressed: () =>
                unawaited(ref.read(videoRendererProvider).cancel().catchError((Object _) {})),
            child: Text(l.videoCancel),
          ),
        ],
      ),
    );
  }

  Widget _panel(BuildContext context, VideoStage stage) {
    final l = AppLocalizations.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // 탭을 옮기거나 필터를 골라도 영상 크기가 출렁이지 않게 필터 칸 높이를 늘 지킨다.
        Stack(
          alignment: Alignment.center,
          children: [
            Visibility.maintain(
              visible: _tab == _Tab.filter,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _FilterRow(
                    selected: _filter,
                    onSelect: (f) => _changed(() {
                      _raw = false;
                      _filter = f;
                      _amount = f?.rearIntensity ?? 0;
                    }),
                  ),
                  Visibility.maintain(
                    visible: _tab == _Tab.filter && _filter != null,
                    child: _slider(
                      'amount',
                      filterLabel(l, _filter?.id),
                      _amount,
                      _filter?.rearIntensity ?? 0,
                      (v) {
                        _raw = false;
                        _amount = v;
                      },
                    ),
                  ),
                ],
              ),
            ),
            if (_tab == _Tab.skin)
              _slider('smooth', l.toolSkinSmooth, _smooth, 0, (v) {
                _raw = false;
                _smooth = v;
              }),
            if (_tab == _Tab.trim)
              TrimBar(
                length: stage.length,
                start: _start,
                end: _end,
                longest: VideoPage.longest,
                position: stage.position,
                onChanged: (start, end, {required moving}) {
                  final at = start != _start ? start : end;
                  setState(() {
                    _dragging = moving;
                    _start = start;
                    _end = end;
                  });
                  // 미는 동안 그 장면을 보여 주고, 놓으면 처음부터 튼다.
                  unawaited(stage.seek(moving ? at : start));
                },
              ),
          ],
        ),
        EditorTabs(
          keyPrefix: 'video.tab',
          labels: [
            (_Tab.filter.name, l.videoEditTabFilter),
            (_Tab.skin.name, l.videoEditTabSkin),
            (_Tab.trim.name, l.videoEditTabTrim),
          ],
          selected: _tab.name,
          onSelect: (id) => setState(() => _tab = _Tab.values.byName(id)),
        ),
        const SizedBox(height: BcSpace.sm),
      ],
    );
  }

  Widget _slider(String id, String label, int value, int usual, void Function(int v) set) =>
      SliderDeck(
        key: ValueKey('video.slider.$id'),
        items: [
          DeckItem(id: id, label: label, min: 0, max: 100, defaultValue: usual, value: value),
        ],
        onChanged: (_, v) => _changed(() => set(v)),
      );
}

/// 고르는 동안·가져오는 동안·못 열었을 때.
class _Waiting extends StatelessWidget {
  const new({required this.failed, required this.onPick});

  final bool failed;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(BcSpace.xxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: BcSpace.lg,
          children: [
            if (!failed) const CircularProgressIndicator(),
            Text(
              keepWords(failed ? l.videoEditOpenFailed : l.videoEditOpening),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            if (failed)
              FilledButton(
                key: const ValueKey('video.pickAgain'),
                onPressed: onPick,
                child: Text(l.videoEditPickAgain),
              ),
          ],
        ),
      ),
    );
  }
}

/// 필터 카드 줄: 원본 + 즐겨찾기 먼저. 그림은 앱 견본에 그 필터를 입힌 것.
class _FilterRow extends ConsumerStatefulWidget {
  const new({required this.selected, required this.onSelect});

  final FilterDef? selected;
  final ValueChanged<FilterDef?> onSelect;

  @override
  ConsumerState<_FilterRow> createState() => _FilterRowState();
}

class _FilterRowState extends ConsumerState<_FilterRow> {
  static const double _cell = 68;
  static const double _gap = BcSpace.sm;

  final _scroll = ScrollController();
  final _images = <String, ui.Image>{};
  final _asked = <String>{};
  late final List<FilterSlot> _slots = FilterOrder.build(
    filters: videoFilters,
    categories: builtInFilterCategories,
    favorites: ref.read(appSettingsProvider).favoriteFilters,
  ).slots;
  String? _tab;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_follow);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final i = _slots.indexWhere((s) => s.filter?.id == widget.selected?.id);
      if (i > 2) _scroll.jumpTo(_offsetOf(i));
      _follow();
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  double _offsetOf(int i) => math.min(i * (_cell + _gap), _scroll.position.maxScrollExtent);

  void _follow() {
    final i = (_scroll.offset / (_cell + _gap)).round().clamp(1, _slots.length - 1);
    final tab = _slots[i].filter?.category;
    if (tab != _tab) setState(() => _tab = tab);
  }

  ui.Image? _imageOf(FilterDef? f) {
    if (f == null) return null;
    final thumbs = ref.read(filterThumbsProvider);
    final hit = _images[f.id] ?? thumbs.cached(f.id);
    if (hit != null || !_asked.add(f.id)) return hit;
    unawaited(
      thumbs.of(f).then((i) {
        if (mounted && i != null) setState(() => _images[f.id] = i);
      }, onError: (Object _) {}),
    );
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        EditorTabs(
          keyPrefix: 'video.filter.tab',
          small: true,
          labels: [
            for (final c in builtInFilterCategories)
              if (_slots.any((s) => s.filter?.category == c.id))
                (c.id, filterCategoryLabel(l, c.id)),
          ],
          selected: _tab,
          onSelect: (id) {
            final i = _slots.indexWhere((s) => !s.favorite && s.filter?.category == id);
            _scroll.animateTo(
              i <= 1 ? 0 : _offsetOf(i),
              duration: MediaQuery.disableAnimationsOf(context) ? BcMotion.fast : BcMotion.sheet,
              curve: Curves.easeOutCubic,
            );
          },
        ),
        SizedBox(
          height: _cell + choiceNameLine(context),
          child: ListView.separated(
            key: const ValueKey('video.filters'),
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg),
            itemCount: _slots.length,
            separatorBuilder: (_, _) => const SizedBox(width: _gap),
            itemBuilder: (context, i) {
              final f = _slots[i].filter;
              final image = _imageOf(f);
              return ChoiceCard(
                key: ValueKey('video.filter.${f?.id ?? 'none'}'),
                label: filterLabel(l, f?.id),
                selected: f?.id == widget.selected?.id,
                pro: f?.isPro ?? false,
                width: _cell,
                height: _cell,
                onTap: () => widget.onSelect(f),
                child: f == null
                    ? Icon(Icons.not_interested, color: BcTheme.of(context).textSecondary)
                    : image == null
                    ? const SizedBox.expand()
                    : RawImage(image: image, fit: BoxFit.cover),
              );
            },
          ),
        ),
      ],
    );
  }
}
