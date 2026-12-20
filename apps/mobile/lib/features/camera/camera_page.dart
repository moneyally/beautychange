import 'dart:async';
import 'dart:io';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/l10n/labels.g.dart';
import 'package:beautychange/core/permissions/permission_flow.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/widgets/photo_source.dart';
import 'package:beautychange/features/camera/camera_controller.dart';
import 'package:beautychange/features/camera/face_effect_sheet.dart';
import 'package:beautychange/features/camera/photo_grid_sheet.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// 카메라 화면 (설계서 4장, 19.5 스와이프, 19.9 얼굴 효과).
///
/// 미리보기를 좌우로 밀면 필터가 바뀐다. 손을 따라 두 필터가 경계선으로 나뉘어 보이고,
/// 손을 떼면 넘어가거나 제자리로 돌아온다. 셔터는 기본이 무음(프리뷰 프레임 저장)이다.
class CameraPage extends ConsumerStatefulWidget {
  const new({super.key, this.initialFilterId});

  final String? initialFilterId;

  @override
  ConsumerState<CameraPage> createState() => _CameraPageState();
}

class _CameraPageState extends ConsumerState<CameraPage>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  FilterSwipeTracker? _tracker;
  late final AnimationController _settle;
  SplitFrame? _settleFrom;
  double _settleTarget = 1;
  int? _settleCommitIndex;
  double _settleVelocity = 0;

  late final AnimationController _toast;
  Timer? _toastTimer;

  int _timerSeconds = 0;
  int? _countdown;
  Timer? _countdownTimer;

  static const List<double> _ratios = [3 / 4, 9 / 16, 1.0];

  /// 사진 읽기 권한 상태와 최근 사진 썸네일 (왼쪽 아래 버튼).
  PermissionState? _photoAccess;
  String? _recentThumb;

  /// 사진 읽기 사전 안내를 한 번 보여 줬는지. 다음부터는 묻지 않고 시스템 선택기로 간다.
  static const _galleryPromptedKey = 'camera.gallery_prompted.v1';

  CameraController get _camera => ref.read(cameraControllerProvider.notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final springMs = ref.read(remoteConfigProvider).filterSwipeSpringMs;
    _settle =
        AnimationController(
            vsync: this,
            duration: Duration(milliseconds: springMs),
          )
          ..addListener(_onSettleTick)
          ..addStatusListener(_onSettleStatus);
    _toast = AnimationController(vsync: this, duration: BcMotion.crossfade);
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_start()));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _settle.dispose();
    _toast.dispose();
    _toastTimer?.cancel();
    _countdownTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 백그라운드로 가면 카메라를 바로 놓아 다른 앱이 쓸 수 있게 한다.
    switch (state) {
      case AppLifecycleState.inactive:
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        _cancelCountdown();
        unawaited(_camera.pause());
      case AppLifecycleState.resumed:
        if (ref.read(cameraControllerProvider).status == CameraStatus.idle) unawaited(_start());
        unawaited(_refreshRecent());
      case AppLifecycleState.detached:
        break;
    }
  }

  Future<void> _start() async {
    if (!mounted) return;
    final state = await ensurePermission(context, ref, PermissionKind.camera);
    if (!mounted) return;
    if (!state.usable) {
      _camera.markNeedsPermission();
      return;
    }
    await _camera.open(initialFilterId: widget.initialFilterId);
    _showFilterName();
    unawaited(_refreshRecent());
  }

  /// 왼쪽 아래 버튼에 최근 사진을 띄운다. 권한을 묻지는 않는다 (이미 허용했을 때만 보인다).
  Future<void> _refreshRecent() async {
    final access = await ref.read(permissionGatewayProvider).status(PermissionKind.photosFull);
    String? thumb;
    if (access.usable) {
      try {
        final gallery = ref.read(photoGalleryProvider);
        final latest = await gallery.recent(limit: 1);
        if (latest.isNotEmpty) thumb = await gallery.thumbnail(latest.first.id, size: 128);
      } on EngineException {
        thumb = null;
      }
    }
    if (!mounted) return;
    setState(() {
      _photoAccess = access;
      _recentThumb = thumb;
    });
  }

  /// 편집으로 넘어가는 동안 카메라를 놓고, 돌아오면 다시 켠다 (편집 화면 뒤에서 켜진 채로 두지 않는다).
  Future<void> _openEditor(String path, EvFirstEditStartSource source) async {
    ref.read(analyticsProvider).firstEditStart(source: source);
    _cancelCountdown();
    await _camera.pause();
    if (!mounted) return;
    await context.push(Routes.editorWith(source: path));
    if (!mounted) return;
    if (ref.read(cameraControllerProvider).status == CameraStatus.idle) await _start();
  }

  // ---- 스와이프 ----

  FilterSwipeTracker _trackerFor(double width) {
    final s = ref.read(cameraControllerProvider);
    final t = _tracker ??= FilterSwipeTracker(
      width: width,
      index: s.index,
      count: s.order.length,
      config: ref.read(filterSwipeConfigProvider),
    );
    return t
      ..width = width
      ..count = s.order.length
      ..index = s.index;
  }

  void _onPanStart(DragStartDetails d, double width) {
    if (_settle.isAnimating) _settle.stop();
    _trackerFor(width).start(d.localPosition.dx, d.localPosition.dy);
  }

  void _onPanUpdate(DragUpdateDetails d) {
    final t = _tracker;
    if (t == null) return;
    t.update(d.localPosition.dx, d.localPosition.dy);
    if (t.phase == SwipePhase.dragging) _camera.previewSplit(t.frame);
  }

  void _onPanEnd(DragEndDetails d) {
    final t = _tracker;
    if (t == null) return;
    final from = t.frame;
    final before = t.index;
    final velocity = d.velocity.pixelsPerSecond.dx;
    final outcome = t.end(velocity);
    switch (outcome) {
      case SwipeOutcome.none:
        return;
      case SwipeOutcome.next:
        _animateSettle(from, target: 0, commitIndex: t.index, velocity: velocity);
      case SwipeOutcome.previous:
        _animateSettle(from, target: 1, commitIndex: t.index, velocity: velocity);
      case SwipeOutcome.springBack:
        // 다음 쪽으로 밀다 놓았으면 경계가 오른쪽 끝(1)으로, 이전 쪽이면 왼쪽 끝(0)으로 돌아간다.
        final towardNext = from.leftIndex == before;
        _animateSettle(from, target: towardNext ? 1 : 0, commitIndex: null, velocity: velocity);
    }
  }

  void _animateSettle(
    SplitFrame from, {
    required double target,
    required int? commitIndex,
    required double velocity,
  }) {
    _settleFrom = from;
    _settleTarget = target;
    _settleCommitIndex = commitIndex;
    _settleVelocity = velocity;
    if (from.isSingle) {
      _finishSettle();
      return;
    }
    _settle.forward(from: 0);
  }

  void _onSettleTick() {
    final from = _settleFrom;
    if (from == null || from.isSingle) return;
    final t = Curves.easeOutCubic.transform(_settle.value);
    _camera.previewSplit(
      SplitFrame(
        leftIndex: from.leftIndex,
        rightIndex: from.rightIndex,
        split: from.split + (_settleTarget - from.split) * t,
      ),
    );
  }

  void _onSettleStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) _finishSettle();
  }

  void _finishSettle() {
    final commit = _settleCommitIndex;
    final s = ref.read(cameraControllerProvider);
    _settleFrom = null;
    if (commit != null) {
      unawaited(HapticFeedback.selectionClick());
      unawaited(_camera.selectIndex(commit, velocity: _settleVelocity));
      _showFilterName();
    } else {
      final from = s.filter?.id ?? 'original';
      ref
          .read(analyticsProvider)
          .filterSwipe(
            from: from,
            to: from,
            committed: false,
            velocityBucket: EvVelocityBucket.slow,
          );
      _camera.previewSplit(SplitFrame(leftIndex: s.index, rightIndex: s.index, split: 1));
    }
  }

  Future<void> _jumpTo(int index) async {
    _tracker?.jumpTo(index);
    await _camera.selectIndex(index);
    _showFilterName();
  }

  void _showFilterName() {
    if (!mounted) return;
    _toastTimer?.cancel();
    _toast.forward();
    final ms = ref.read(remoteConfigProvider).filterNameToastMs;
    _toastTimer = Timer(Duration(milliseconds: ms), () {
      if (mounted) _toast.reverse();
    });
  }

  // ---- 촬영 ----

  Future<void> _onShutter() async {
    if (_countdown != null) {
      _cancelCountdown();
      return;
    }
    if (_timerSeconds == 0) {
      await _capture();
      return;
    }
    setState(() => _countdown = _timerSeconds);
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      final left = (_countdown ?? 1) - 1;
      if (left <= 0) {
        timer.cancel();
        setState(() => _countdown = null);
        unawaited(_capture());
      } else {
        unawaited(HapticFeedback.selectionClick());
        setState(() => _countdown = left);
      }
    });
  }

  void _cancelCountdown() {
    _countdownTimer?.cancel();
    _countdownTimer = null;
    if (_countdown != null && mounted) setState(() => _countdown = null);
  }

  Future<void> _capture() async {
    // 무음 촬영은 소리 대신 짧은 햅틱과 화면 깜빡임으로 찍힌 걸 알린다.
    unawaited(HapticFeedback.lightImpact());
    await _camera.capture();
  }

  /// 왼쪽 아래 버튼. 사진 읽기 권한이 있으면 아래에서 격자가 올라오고, 없으면 시스템 사진 선택기.
  /// 권한 사전 안내는 처음 한 번만 띄운다 (매번 묻지 않는다).
  Future<void> _openGallery() async {
    var access = await ref.read(permissionGatewayProvider).status(PermissionKind.photosFull);
    if (!mounted) return;
    final prefs = ref.read(sharedPreferencesProvider);
    if (access == PermissionState.denied && !(prefs.getBool(_galleryPromptedKey) ?? false)) {
      await prefs.setBool(_galleryPromptedKey, true);
      if (!mounted) return;
      access = await ensurePermission(context, ref, PermissionKind.photosFull);
      if (!mounted) return;
      unawaited(_refreshRecent());
    }
    if (!access.usable) return await _pickFromAlbum();

    final pick = await showPhotoGridSheet(context, limited: access == PermissionState.limited);
    if (!mounted) return;
    switch (pick) {
      case null:
        return;
      case PickFromAlbum():
        return await _pickFromAlbum();
      case PickedAsset(:final asset):
        final String path;
        try {
          path = await ref.read(photoGalleryProvider).exportOriginal(asset.id);
        } on EngineException {
          if (mounted) {
            final l = AppLocalizations.of(context);
            ScaffoldMessenger.of(context)
                .showSnackBar(SnackBar(content: Text(l.galleryOpenFailedToast)));
          }
          return;
        }
        if (!mounted) return;
        await _openEditor(path, EvFirstEditStartSource.gallery);
    }
  }

  Future<void> _pickFromAlbum() async {
    final path = await ref.read(systemPhotoPickerProvider)();
    if (path == null || !mounted) return;
    await _openEditor(path, EvFirstEditStartSource.gallery);
  }

  Future<void> _openFaceEffects() async {
    final s = ref.read(cameraControllerProvider);
    final picked = await showFaceEffectSheet(
      context,
      catalog: ref.read(faceEffectCatalogProvider),
      selected: s.faceEffect,
      wearsGlasses: s.anyFaceWearsGlasses,
    );
    if (picked == null) return;
    await _camera.setFaceEffect(picked.effect);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(cameraControllerProvider);
    final settings = ref.watch(appSettingsProvider);
    final p = BcTheme.of(context);

    ref.listen(cameraControllerProvider.select((v) => v.index), (prev, next) {
      _tracker?.index = next;
    });

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Column(
            children: [
              _TopBar(
                state: s,
                timerSeconds: _timerSeconds,
                onClose: () => context.pop(),
                onTimer: () => setState(() {
                  _timerSeconds = switch (_timerSeconds) {
                    0 => 3,
                    3 => 10,
                    _ => 0,
                  };
                }),
                onRatio: () {
                  final i = _ratios.indexOf(s.aspectRatio);
                  unawaited(_camera.setAspectRatio(_ratios[(i + 1) % _ratios.length]));
                },
                onBeauty: () => unawaited(_camera.setBeautyOn(on: !settings.beautyOn)),
                beautyOn: settings.beautyOn,
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) => GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onPanStart: (d) => _onPanStart(d, box.maxWidth),
                    onPanUpdate: _onPanUpdate,
                    onPanEnd: _onPanEnd,
                    onPanCancel: () => _tracker?.cancel(),
                    onDoubleTap: s.status == CameraStatus.ready
                        ? () => unawaited(_camera.flip())
                        : null,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Center(
                          child: _Preview(state: s, onRetry: _start),
                        ),
                        if (s.status == CameraStatus.ready) ...[
                          _FilterNameToast(animation: _toast, state: s),
                          _StatusBanners(state: s, highQuality: settings.highQualityCapture),
                          if (_countdown != null)
                            Center(
                              child: Text(
                                '$_countdown',
                                style: Theme.of(context).textTheme.headlineMedium
                                    ?.copyWith(color: Colors.white, fontSize: 72),
                              ),
                            ),
                          if (s.capturing) ColoredBox(color: p.scrim.withValues(alpha: 0.25)),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              if (s.status == CameraStatus.ready) ...[
                _IntensityRow(state: s),
                _CategoryChips(state: s, onJump: _jumpTo),
              ],
              _BottomBar(
                state: s,
                countingDown: _countdown != null,
                onShutter: s.status == CameraStatus.ready ? _onShutter : null,
                onFlip: s.status == CameraStatus.ready ? () => unawaited(_camera.flip()) : null,
                onGallery: () => unawaited(_openGallery()),
                recentThumb: _photoAccess?.usable ?? false ? _recentThumb : null,
                onFaceEffects: s.status == CameraStatus.ready ? _openFaceEffects : null,
              ),
            ],
          ),
        ),
        bottomSheet: s.lastCapture == null
            ? null
            : _CaptureReview(
                capture: s.lastCapture!,
                onRetake: _camera.clearCapture,
                onEdit: () {
                  final path = s.lastCapture!.path;
                  _camera.clearCapture();
                  unawaited(_openEditor(path, EvFirstEditStartSource.camera));
                },
              ),
      ),
    );
  }
}

class _Preview extends StatelessWidget {
  const new({required this.state, required this.onRetry});

  final CameraViewState state;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final session = state.session;
    switch (state.status) {
      case CameraStatus.ready when session != null:
        return AspectRatio(
          aspectRatio: state.aspectRatio,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(BcRadius.lg),
            child: Texture(textureId: session.textureId),
          ),
        );
      case CameraStatus.needsPermission:
        return _Message(
          text: l.cameraPermissionNeeded,
          action: l.cameraPermissionButton,
          onAction: onRetry,
        );
      case CameraStatus.failed:
        final unsupported = state.error == EngineErrorCode.unsupported;
        return _Message(
          text: switch (state.error) {
            EngineErrorCode.unsupported => l.errorEngineUnavailable,
            EngineErrorCode.gpuLost => l.errorGpu,
            _ => l.cameraErrorStart,
          },
          action: unsupported ? null : l.commonRetry,
          onAction: unsupported ? null : onRetry,
        );
      case CameraStatus.idle:
      case CameraStatus.opening:
      case CameraStatus.ready:
        return const SizedBox.shrink();
    }
  }
}

class _Message extends StatelessWidget {
  const new({required this.text, this.action, this.onAction});

  final String text;
  final String? action;
  final Future<void> Function()? onAction;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(BcSpace.xxxl),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          text,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: Colors.white),
        ),
        if (action != null && onAction != null) ...[
          const SizedBox(height: BcSpace.lg),
          FilledButton(onPressed: () => unawaited(onAction!()), child: Text(action!)),
        ],
      ],
    ),
  );
}

class _TopBar extends StatelessWidget {
  const new({
    required this.state,
    required this.timerSeconds,
    required this.onClose,
    required this.onTimer,
    required this.onRatio,
    required this.onBeauty,
    required this.beautyOn,
  });

  final CameraViewState state;
  final int timerSeconds;
  final VoidCallback onClose;
  final VoidCallback onTimer;
  final VoidCallback onRatio;
  final VoidCallback onBeauty;
  final bool beautyOn;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final ready = state.status == CameraStatus.ready;
    final ratio = switch (state.aspectRatio) {
      1.0 => '1:1',
      < 0.6 => '9:16',
      _ => '3:4',
    };
    return IconTheme(
      data: const IconThemeData(color: Colors.white),
      child: SizedBox(
        height: BcSize.touchTarget,
        child: Row(
          children: [
            IconButton(tooltip: l.commonClose, onPressed: onClose, icon: const Icon(Icons.close)),
            const Spacer(),
            IconButton(
              tooltip: l.cameraTimer,
              onPressed: ready ? onTimer : null,
              icon: timerSeconds == 0
                  ? const Icon(Icons.timer_outlined)
                  : Text('${timerSeconds}s', style: const TextStyle(color: Colors.white)),
            ),
            TextButton(
              onPressed: ready ? onRatio : null,
              style: TextButton.styleFrom(foregroundColor: Colors.white),
              child: Semantics(label: l.cameraRatio, child: Text(ratio)),
            ),
            IconButton(
              tooltip: beautyOn ? l.cameraBeautyOn : l.cameraBeautyOff,
              onPressed: ready ? onBeauty : null,
              isSelected: beautyOn,
              icon: const Icon(Icons.face_retouching_off),
              selectedIcon: const Icon(Icons.face_retouching_natural),
            ),
          ],
        ),
      ),
    );
  }
}

/// 필터를 바꾸면 이름과 묶음을 잠깐 보여준다.
class _FilterNameToast extends StatelessWidget {
  const new({required this.animation, required this.state});

  final Animation<double> animation;
  final CameraViewState state;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final f = state.filter;
    final theme = Theme.of(context);
    return IgnorePointer(
      child: Center(
        child: FadeTransition(
          opacity: animation,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                filterLabel(l, f?.id),
                style: theme.textTheme.titleLarge?.copyWith(
                  color: Colors.white,
                  shadows: const [Shadow(blurRadius: 8)],
                ),
              ),
              if (f != null)
                Text(
                  [filterCategoryLabel(l, f.category), if (f.isPro) 'PRO'].join(' · '),
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: Colors.white70,
                    shadows: const [Shadow(blurRadius: 6)],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusBanners extends StatelessWidget {
  const new({required this.state, required this.highQuality});

  final CameraViewState state;
  final bool highQuality;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final lines = [
      if (state.thermalLevel >= 2) l.errorThermal,
      if (highQuality) l.cameraHighQualityHint,
      if (state.faceEffect != null && state.faces.isEmpty) l.faceEffectNoFace,
    ];
    if (lines.isEmpty) return const SizedBox.shrink();
    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: const EdgeInsets.all(BcSpace.md),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final t in lines)
              Padding(
                padding: const EdgeInsets.only(bottom: BcSpace.xs),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(BcRadius.pill),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: BcSpace.md,
                      vertical: BcSpace.xs,
                    ),
                    child: Text(
                      t,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(color: Colors.white),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _IntensityRow extends ConsumerWidget {
  const new({required this.state});

  final CameraViewState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final f = state.filter;
    final camera = ref.read(cameraControllerProvider.notifier);
    return SizedBox(
      height: BcSize.touchTarget,
      child: f == null
          ? const SizedBox.shrink()
          : Row(
              children: [
                IconButton(
                  tooltip: f.id.isNotEmpty && state.slot.favorite
                      ? l.filterFavoriteRemove
                      : l.filterFavoriteAdd,
                  onPressed: camera.toggleFavorite,
                  icon: Icon(
                    state.slot.favorite ? Icons.star : Icons.star_border,
                    color: Colors.white,
                  ),
                ),
                Expanded(
                  child: GestureDetector(
                    onDoubleTap: () => unawaited(camera.resetIntensity()),
                    child: Slider(
                      value: state.intensity.toDouble(),
                      max: 100,
                      label: '${state.intensity}',
                      semanticFormatterCallback: (v) => '${l.cameraFilterIntensity} ${v.round()}',
                      onChanged: (v) => unawaited(camera.setIntensity(v.round())),
                      onChangeEnd: (_) => camera.commitIntensity(),
                    ),
                  ),
                ),
                SizedBox(
                  width: BcSize.touchTarget,
                  child: Text(
                    '${state.intensity}',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(color: Colors.white),
                  ),
                ),
              ],
            ),
    );
  }
}

/// 필터 묶음 칩. 누르면 그 묶음 첫 필터로 건너뛴다.
class _CategoryChips extends StatelessWidget {
  const new({required this.state, required this.onJump});

  final CameraViewState state;
  final Future<void> Function(int index) onJump;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final current = state.filter?.category;
    return SizedBox(
      height: BcSize.touchTarget,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg),
        children: [
          _chip(context, l.filterOriginal, selected: state.filter == null, onTap: () => onJump(0)),
          for (final c in builtInFilterCategories)
            _chip(
              context,
              filterCategoryLabel(l, c.id),
              selected: !state.slot.favorite && current == c.id,
              onTap: () => onJump(state.order.firstIndexOfCategory(c.id)),
            ),
        ],
      ),
    );
  }

  Widget _chip(
    BuildContext context,
    String label, {
    required bool selected,
    required VoidCallback onTap,
  }) => Padding(
    padding: const EdgeInsets.only(right: BcSpace.sm),
    child: ChoiceChip(
      label: Text(label),
      selected: selected,
      showCheckmark: false,
      onSelected: (_) => onTap(),
    ),
  );
}

class _BottomBar extends StatelessWidget {
  const new({
    required this.state,
    required this.countingDown,
    required this.onShutter,
    required this.onFlip,
    required this.onGallery,
    required this.onFaceEffects,
    this.recentThumb,
  });

  /// 최근 사진 썸네일 경로. null 이면 앨범 아이콘.
  final String? recentThumb;

  final CameraViewState state;
  final bool countingDown;
  final VoidCallback? onShutter;
  final VoidCallback? onFlip;
  final VoidCallback onGallery;
  final VoidCallback? onFaceEffects;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return IconTheme(
      data: const IconThemeData(color: Colors.white, size: 28),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(BcSpace.xxl, BcSpace.sm, BcSpace.xxl, BcSpace.lg),
        child: Row(
          children: [
            Expanded(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _RecentThumbButton(
                    path: recentThumb,
                    label: recentThumb == null ? l.cameraEditFromGallery : l.cameraRecentPhoto,
                    onTap: onGallery,
                  ),
                  IconButton(
                    tooltip: l.faceEffectTray,
                    onPressed: onFaceEffects,
                    isSelected: state.faceEffect != null,
                    icon: const Icon(Icons.auto_awesome_outlined),
                    selectedIcon: const Icon(Icons.auto_awesome),
                  ),
                ],
              ),
            ),
            Semantics(
              button: true,
              label: l.cameraShutter,
              child: GestureDetector(
                onTap: onShutter,
                child: AnimatedContainer(
                  duration: BcMotion.fast,
                  width: BcSize.shutter,
                  height: BcSize.shutter,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 4),
                    color: countingDown
                        ? Colors.white24
                        : onShutter == null
                        ? Colors.white12
                        : Colors.white.withValues(alpha: state.capturing ? 0.5 : 0.9),
                  ),
                ),
              ),
            ),
            Expanded(
              child: Center(
                child: IconButton(
                  tooltip: l.cameraFlip,
                  onPressed: onFlip,
                  icon: const Icon(Icons.flip_camera_ios_outlined),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 왼쪽 아래 최근 사진 버튼. 썸네일이 있으면 흰 테두리 둥근 사각형, 없으면 앨범 아이콘.
class _RecentThumbButton extends StatelessWidget {
  const new({required this.path, required this.label, required this.onTap});

  final String? path;
  final String label;
  final VoidCallback onTap;

  static const double _side = 40;

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    final thumb = path;
    if (thumb == null) {
      return IconButton(
        tooltip: label,
        onPressed: onTap,
        icon: const Icon(Icons.photo_library_outlined),
      );
    }
    return Semantics(
      button: true,
      label: label,
      child: Tooltip(
        message: label,
        child: InkResponse(
          onTap: onTap,
          radius: BcSize.touchTarget / 2,
          child: SizedBox.square(
            dimension: BcSize.touchTarget,
            child: Center(
              child: AnimatedSwitcher(
                duration: BcMotion.crossfade,
                child: Container(
                  key: ValueKey(thumb),
                  width: _side,
                  height: _side,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(BcRadius.sm),
                    border: Border.all(color: p.onCamera, width: 1.5),
                    color: p.onCamera.withValues(alpha: 0.08),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Image.file(
                    File(thumb),
                    fit: BoxFit.cover,
                    cacheWidth: 128,
                    errorBuilder: (_, _, _) =>
                        Icon(Icons.photo_library_outlined, color: p.onCamera),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CaptureReview extends StatelessWidget {
  const new({required this.capture, required this.onRetake, required this.onEdit});

  final CaptureResult capture;
  final VoidCallback onRetake;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(BcSpace.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(BcRadius.md),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 320),
                child: Image.file(
                  File(capture.path),
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => const SizedBox(height: 160),
                ),
              ),
            ),
            const SizedBox(height: BcSpace.lg),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(onPressed: onRetake, child: Text(l.captureReviewRetake)),
                ),
                const SizedBox(width: BcSpace.md),
                Expanded(
                  child: FilledButton(onPressed: onEdit, child: Text(l.captureReviewEdit)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
