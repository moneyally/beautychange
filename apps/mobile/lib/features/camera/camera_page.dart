import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/billing/entitlements_notifier.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/device/device_tier.dart';
import 'package:beautychange/core/l10n/labels.g.dart';
import 'package:beautychange/core/permissions/permission_flow.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/widgets/bc_sheet.dart';
import 'package:beautychange/core/widgets/photo_pick.dart';
import 'package:beautychange/features/camera/camera_controller.dart';
import 'package:beautychange/features/camera/face_effect_sheet.dart';
import 'package:beautychange/features/camera/focus_point.dart';
import 'package:beautychange/features/camera/live/live_camera_engine.dart';
import 'package:beautychange/features/camera/live/live_camera_preview.dart';
import 'package:beautychange/features/camera/live_thumbs.dart';
import 'package:beautychange/features/camera/look_bake.dart';
import 'package:beautychange/features/editor/editor_controller.dart'
    show SaveAlreadySaved, SaveDone, SaveFailed, SaveNeedsPro;
import 'package:beautychange/features/editor/param_deck.dart';
import 'package:beautychange/features/templates/filter_thumbs.dart';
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
  const new({super.key, this.initialFilterId, this.openFaceEffects = false});

  final String? initialFilterId;

  /// 처음 켜졌을 때 얼굴 효과 판을 펼친다 (한 번만).
  final bool openFaceEffects;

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

  /// 보정 판(아이콘 줄 + 막대)이 열려 있는가.
  bool _beautyOpen = false;

  /// 돌리기 버튼을 누른 횟수 (계속 늘어난다 — 270°→360° 도 앞으로 도는 움직임이 되게). 실제 방향 = % 4.
  int _spins = 0;

  int get _turns => _spins % 4;
  int? _countdown;
  Timer? _countdownTimer;

  static const List<double> _ratios = [3 / 4, 9 / 16, 1.0];

  /// 필터 띠 동그라미용 (실시간 카메라일 때만). 엔진이 바뀌면 새로 만든다.
  LiveThumbs? _liveThumbs;

  LiveThumbs? _liveThumbsFor(LiveLook? look) {
    if (look == null) return null;
    final now = _liveThumbs;
    if (now != null && identical(now.source, look.thumb)) return now;
    now?.dispose();
    return _liveThumbs = LiveThumbs(look.thumb, ref.read(lutCacheProvider));
  }

  /// 두 손가락 확대 중이면 그 손가락 짝이 닿았을 때의 배율. 손가락을 다 뗄 때까지 확대 제스처로 보고
  /// 한 손가락 필터 넘기기를 하지 않는다 (한 손가락만 먼저 떼도 배율이 튀지 않게).
  double? _zoomFrom;
  bool _pinching = false;

  /// 탭한 곳 (초점 링). 잠깐 보였다 사라진다.
  Offset? _focusRing;
  Timer? _focusTimer;

  /// 사진 읽기 권한 상태와 최근 사진 썸네일 (왼쪽 아래 버튼).
  PermissionState? _photoAccess;
  String? _recentThumb;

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
    _focusTimer?.cancel();
    _liveThumbs?.dispose();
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
        unawaited(_resume());
        unawaited(_refreshRecent());
      case AppLifecycleState.detached:
        break;
    }
  }

  /// 켜는 중이면 그 작업. 시스템 권한 창이 뜨면 앱이 잠깐 '뒤로' 갔다 돌아오는데, 그때 또 켜지 않게
  /// (권한 안내가 두 번 뜨거나 카메라를 두 번 여는 일, 알려진 버그 6).
  Future<void>? _starting;

  /// 편집 화면을 위에 띄워 둔 동안 true — 그 사이 앱을 껐다 켜도 뒤에 숨은 카메라를 켜지 않는다.
  bool _away = false;

  Future<void> _start() => _starting ??= _startOnce().whenComplete(() => _starting = null);

  /// 앱으로 돌아왔을 때. 켜던 중이면 끝나길 기다렸다가, 그 사이 닫혔으면 다시 켠다.
  /// 권한이 없던 화면이면 묻지 않고 상태만 다시 본다 (설정에서 켜고 돌아온 경우).
  Future<void> _resume() async {
    await _starting;
    if (!mounted || _away) return;
    final status = ref.read(cameraControllerProvider).status;
    if (status == CameraStatus.needsPermission) {
      final now = await ref.read(permissionGatewayProvider).status(PermissionKind.camera);
      if (!mounted || _away || !now.usable) return;
    } else if (status != CameraStatus.idle) {
      return;
    }
    await _start();
  }

  Future<void> _startOnce() async {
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
    if (!_openEffectsOnce || !mounted) return;
    _openEffectsOnce = false;
    final draws = switch (ref.read(cameraEngineProvider)) {
      final LiveCameraView v => v.liveLook?.canDrawFaces ?? true,
      _ => true,
    };
    if (draws && ref.read(cameraControllerProvider).status == CameraStatus.ready) {
      unawaited(_openFaceEffects());
    }
  }

  late bool _openEffectsOnce = widget.openFaceEffects;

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
  Future<void> _openEditor(
    String path,
    EvFirstEditStartSource source, {
    int turns = 0,
    String? filterId,
    int? filterAmount,
    Map<String, Map<String, Object>> ops = const {},
  }) async {
    ref.read(analyticsProvider).firstEditStart(source: source);
    _cancelCountdown();
    _away = true;
    try {
      await _starting;
      await _camera.pause();
      if (!mounted) return;
      // 찍은 사진은 돌려 둔 방향 그대로 편집기에 넘긴다 (편집 기록의 회전 한 줄, 되돌리기 가능).
      // 필터 입히기 전 사진이 있으면 그걸 열고 필터는 한 줄로 → 편집기에서 바꾸거나 뺄 수 있다.
      await context.push(
        Routes.editorWith(
          source: path,
          rotateTurns: turns,
          filterId: filterId,
          filterAmount: filterAmount,
          ops: ops,
        ),
      );
    } finally {
      _away = false;
    }
    if (!mounted) return;
    if (ref.read(cameraControllerProvider).status == CameraStatus.idle) await _start();
  }

  /// 확인 화면 [저장] — 편집기 저장과 같은 순서 (권한 → 판정 → 저장기 → 보관함). PRO 필터로 찍은 무료 사용자는
  /// 결제창으로 바로 보내지 않고 고르게 한다: 필터 빼고 저장 / PRO 알아보기 (ADR 0019 보탬).
  Future<void> _saveCapture({bool withoutPro = false}) async {
    if (_saving) return;
    _saving = true;
    try {
      await _saveOnce(withoutPro: withoutPro);
    } finally {
      _saving = false;
    }
  }

  var _saving = false;

  Future<void> _saveOnce({required bool withoutPro}) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final permission = await ensurePermission(context, ref, PermissionKind.photosAdd);
    if (!mounted) return;
    final outcome = await _camera.saveCapture(
      toLibrary: permission.usable,
      album: l.appName,
      withoutPro: withoutPro,
      turns: _turns,
    );
    if (!mounted) return;
    switch (outcome) {
      case SaveNeedsPro(:final canSaveWithout, :final lockedTools):
        final face = lockedTools.contains(proFaceEffectLock);
        final choice = await showBcSheet(
          context,
          title: face ? l.captureProFaceTitle : l.captureProTitle,
          body: face
              ? l.captureProFaceBody
              : canSaveWithout
              ? l.captureProBody
              : l.captureProBodyBaked,
          primary: canSaveWithout ? l.captureWithoutProButton : l.exportSeeProButton,
          secondary: canSaveWithout ? l.exportSeeProButton : null,
        );
        if (!mounted || choice == null) return;
        if (canSaveWithout && choice) {
          await _saveOnce(withoutPro: true);
          return;
        }
        await context.push(Routes.paywallFor(EvTrigger.proToolSave));
        // 결제했으면 바로 다시 저장한다.
        if (mounted && ref.read(entitlementsProvider).isPro) await _saveOnce(withoutPro: false);
      case SaveDone(inLibrary: true):
        unawaited(HapticFeedback.mediumImpact());
        _camera.clearCapture();
        messenger.showSnackBar(SnackBar(content: Text(l.captureSavedToast)));
      case SaveDone():
        // 보관함에 못 넣었으면 '저장했어요'를 띄우지 않는다. 영구 거부면 같은 안내가 이미 떴다.
        if (permission != PermissionState.permanentlyDenied) {
          messenger.showSnackBar(SnackBar(content: Text(l.permPhotosAddDeniedBody)));
        }
      case SaveFailed(:final code):
        messenger.showSnackBar(
          SnackBar(
            content: Text(switch (code) {
              EngineErrorCode.unsupported => l.errorEngineUnavailable,
              EngineErrorCode.gpuLost => l.errorGpu,
              EngineErrorCode.decode => l.errorDecode,
              _ => l.commonErrorGeneric,
            }),
          ),
        );
      case SaveAlreadySaved():
        break;
    }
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

  // 한 손가락 = 필터 넘기기, 두 손가락 = 확대 (인스타·기본 카메라와 같다).
  void _onScaleStart(ScaleStartDetails d, double width) {
    if (d.pointerCount >= 2) {
      _beginZoom();
      return;
    }
    if (_pinching) return;
    if (_settle.isAnimating) _settle.stop();
    _trackerFor(width).start(d.localFocalPoint.dx, d.localFocalPoint.dy);
  }

  void _onScaleUpdate(ScaleUpdateDetails d) {
    if (_pinching) {
      final from = _zoomFrom;
      if (from != null && d.pointerCount >= 2) unawaited(_camera.setZoom(from * d.scale));
      return;
    }
    final t = _tracker;
    if (t == null) return;
    t.update(d.localFocalPoint.dx, d.localFocalPoint.dy);
    if (t.phase == SwipePhase.dragging) _camera.previewSplit(t.frame);
  }

  void _onScaleEnd(ScaleEndDetails d) {
    if (_pinching) {
      if (d.pointerCount == 0) {
        _pinching = false;
        _zoomFrom = null;
      }
      return;
    }
    _onSwipeEnd(d.velocity.pixelsPerSecond.dx);
  }

  /// 필터를 넘기던 중에 손가락이 하나 더 닿으면 넘기기를 접고 확대로 바꾼다.
  void _beginZoom() {
    final s = ref.read(cameraControllerProvider);
    _pinching = true;
    _zoomFrom = s.zoom;
    final t = _tracker;
    if (t != null && t.phase != SwipePhase.idle) {
      t.cancel();
      _camera.previewSplit(SplitFrame(leftIndex: s.index, rightIndex: s.index, split: 1));
    }
  }

  void _onTapUp(TapUpDetails d, Size box) {
    final s = ref.read(cameraControllerProvider);
    if (s.status != CameraStatus.ready) return;
    final at = previewFocusPoint(d.localPosition, box, s.aspectRatio, _turns);
    if (at == null) return; // 미리보기 밖 (위아래 까만 띠)
    unawaited(_camera.focusAt(at.dx, at.dy));
    _focusTimer?.cancel();
    setState(() => _focusRing = d.localPosition);
    _focusTimer = Timer(BcMotion.focusRing, () {
      if (mounted) setState(() => _focusRing = null);
    });
  }

  void _onSwipeEnd(double velocity) {
    final t = _tracker;
    if (t == null) return;
    final from = t.frame;
    final before = t.index;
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
  Future<void> _openGallery() async {
    final paths = await pickPhotos(
      context,
      ref,
      onAccessChanged: () => unawaited(_refreshRecent()),
    );
    if (paths.isEmpty || !mounted) return;
    await _openEditor(paths.first, EvFirstEditStartSource.gallery);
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
    // 네이티브 엔진이 없는 빌드면 실시간 카메라 엔진(ADR 0023) — 미리보기를 Flutter 가 그린다.
    final live = switch (ref.watch(cameraEngineProvider)) {
      final LiveCameraView v => v.liveLook,
      _ => null,
    };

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
              Expanded(
                child: ClipRRect(
                  // 인스타처럼 미리보기 아래 모서리를 둥글게, 그 밑은 까만 단추 줄.
                  borderRadius: const BorderRadius.vertical(bottom: Radius.circular(BcRadius.xl)),
                  child: LayoutBuilder(
                    builder: (context, box) => Stack(
                      fit: StackFit.expand,
                      children: [
                        GestureDetector(
                          key: const ValueKey('camera.preview'),
                          behavior: HitTestBehavior.opaque,
                          onScaleStart: (d) => _onScaleStart(d, box.maxWidth),
                          onScaleUpdate: _onScaleUpdate,
                          onScaleEnd: _onScaleEnd,
                          onTapUp: (d) => _onTapUp(d, box.biggest),
                          onDoubleTap: s.status == CameraStatus.ready
                              ? () => unawaited(_camera.flip())
                              : null,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              Center(
                                child: _Preview(
                                  state: s,
                                  live: live,
                                  grid: settings.cameraGrid,
                                  spins: _spins,
                                  onRetry: _start,
                                ),
                              ),
                              if (_focusRing case final at?) _FocusRing(at: at),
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
                        // 인스타처럼 왼쪽 위: 닫기, 그 밑 세로 도구 줄.
                        Positioned(
                          left: BcSpace.xs,
                          top: BcSpace.xs,
                          child: _SideTools(
                            state: s,
                            timerSeconds: _timerSeconds,
                            beautyOn: settings.beautyOn,
                            grid: settings.cameraGrid,
                            onClose: () => context.popOrHome(),
                            beautyOpen: _beautyOpen,
                            drawsFaceEffects: live == null || live.canDrawFaces,
                            onBeauty: () => setState(() => _beautyOpen = !_beautyOpen),
                            onFaceEffects: _openFaceEffects,
                            onTimer: () => setState(() {
                              _timerSeconds = switch (_timerSeconds) {
                                0 => 3,
                                3 => 10,
                                _ => 0,
                              };
                            }),
                            spins: _spins,
                            onRotate: () => setState(() => _spins++),
                            onRatio: () {
                              final i = _ratios.indexOf(s.aspectRatio);
                              unawaited(_camera.setAspectRatio(_ratios[(i + 1) % _ratios.length]));
                            },
                            onGrid: () => ref
                                .read(appSettingsProvider.notifier)
                                .update((x) => x.copyWith(cameraGrid: !x.cameraGrid)),
                          ),
                        ),
                        if (s.status == CameraStatus.ready && s.zoom > 1)
                          Positioned(
                            bottom: BcSpace.md + FilterCarousel.height + BcSpace.sm,
                            left: 0,
                            right: 0,
                            child: Center(
                              child: _ZoomBadge(zoom: s.zoom, onReset: () => _camera.setZoom(1)),
                            ),
                          ),
                        // 필터 띠: 미리보기 아래쪽 전체 너비. 가운데 = 셔터 고리 안 = 지금 필터.
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: BcSpace.md,
                          child: FilterCarousel(
                            liveThumbs: _liveThumbsFor(live),
                            state: s,
                            countingDown: _countdown != null,
                            onShutter: s.status == CameraStatus.ready ? _onShutter : null,
                            onPreview: (i) => _camera.previewSplit(
                              SplitFrame(leftIndex: i, rightIndex: i, split: 1),
                            ),
                            onSelect: (i) {
                              unawaited(HapticFeedback.selectionClick());
                              unawaited(_jumpTo(i));
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (s.status == CameraStatus.ready && _beautyOpen)
                const _BeautyPanel()
              else if (s.status == CameraStatus.ready) ...[
                _IntensityRow(state: s),
                _CategoryChips(state: s, onJump: _jumpTo),
              ],
              _BottomBar(
                state: s,
                onFlip: s.status == CameraStatus.ready ? () => unawaited(_camera.flip()) : null,
                onGallery: () => unawaited(_openGallery()),
                recentThumb: _photoAccess?.usable ?? false ? _recentThumb : null,
                onOriginal: () {
                  final i = s.order.slots.indexWhere((x) => x.filter == null);
                  if (i < 0 || i == s.index) return;
                  unawaited(HapticFeedback.selectionClick());
                  unawaited(_jumpTo(i));
                },
              ),
            ],
          ),
        ),
        bottomSheet: s.lastCapture == null
            ? null
            : _CaptureReview(
                capture: s.lastCapture!,
                turns: _turns,
                onRetake: _camera.clearCapture,
                onSave: () => unawaited(_saveCapture()),
                onEdit: () {
                  final shot = s.lastCapture!;
                  final raw = shot.rawPath;
                  _camera.clearCapture();
                  unawaited(
                    _openEditor(
                      raw ?? shot.path,
                      EvFirstEditStartSource.camera,
                      turns: _turns,
                      filterId: raw == null ? null : shot.filterId,
                      filterAmount: raw == null ? null : shot.filterAmount,
                      ops: raw == null ? const {} : shot.ops,
                    ),
                  );
                },
              ),
      ),
    );
  }
}

class _Preview extends StatelessWidget {
  const new({
    required this.state,
    required this.grid,
    required this.spins,
    required this.onRetry,
    this.live,
  });

  final CameraViewState state;

  /// 실시간 카메라 엔진의 미리보기 모양 (null 이면 네이티브 텍스처).
  final LiveLook? live;
  final bool grid;

  /// 돌리기 누른 횟수. 미리보기가 90°씩 돌아간다.
  final int spins;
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
            child: Stack(
              fit: StackFit.expand,
              children: [
                // 돌리기: 한 번에 90°, 넘어갈 때 부드럽게 돈다 (동작 줄이기면 바로).
                AnimatedRotation(
                  key: const ValueKey('camera.rotation'),
                  turns: spins / 4,
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : BcMotion.baseValue,
                  curve: Curves.easeOutCubic,
                  child: switch (live) {
                    final look? => LiveCameraPreview(
                      key: const ValueKey('camera.live'),
                      look: look,
                    ),
                    null => Texture(textureId: session.textureId),
                  },
                ),
                if (grid)
                  const IgnorePointer(
                    child: CustomPaint(key: ValueKey('camera.grid'), painter: CameraGridPainter()),
                  ),
              ],
            ),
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

/// 왼쪽 세로 도구 줄 (인스타 카메라 배치): 닫기 · 보정 · 얼굴 효과 · 타이머 · 비율 · 돌리기 · 구도 선.
/// 밝은 장면에서도 보이게 반투명 검은 동그라미 위에 흰 아이콘.
class _SideTools extends StatelessWidget {
  const new({
    required this.state,
    required this.timerSeconds,
    required this.beautyOn,
    required this.beautyOpen,
    required this.grid,
    required this.onClose,
    required this.onBeauty,
    required this.onFaceEffects,
    required this.onTimer,
    required this.spins,
    required this.onRotate,
    required this.onRatio,
    required this.onGrid,
    this.drawsFaceEffects = true,
  });

  final CameraViewState state;

  /// 엔진이 얼굴 보정·얼굴 효과를 그리는가. 실시간 카메라 엔진(ADR 0023)은 못 그려서 그 버튼을 숨긴다.

  /// 얼굴 효과 버튼 (실시간 엔진도 얼굴을 찾을 수 있으면 그린다, ADR 0034).
  final bool drawsFaceEffects;
  final int spins;
  final VoidCallback onRotate;
  final int timerSeconds;
  final bool beautyOn;

  /// 보정 판이 열려 있는가.
  final bool beautyOpen;
  final bool grid;
  final VoidCallback onClose;
  final VoidCallback onBeauty;
  final VoidCallback onFaceEffects;
  final VoidCallback onTimer;
  final VoidCallback onRatio;
  final VoidCallback onGrid;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final ready = state.status == CameraStatus.ready;
    final ratio = switch (state.aspectRatio) {
      1.0 => '1:1',
      < 0.6 => '9:16',
      _ => '3:4',
    };
    final style = IconButton.styleFrom(
      foregroundColor: p.onCamera,
      backgroundColor: p.camera.withValues(alpha: 0.35),
      disabledForegroundColor: p.onCameraMuted,
    );
    Widget gap() => const SizedBox(height: BcSpace.xs);
    return IconTheme(
      data: IconThemeData(color: p.onCamera),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: l.commonClose,
            style: style,
            onPressed: onClose,
            icon: const Icon(Icons.close),
          ),
          if (ready) ...[
            const SizedBox(height: BcSpace.md),
            ...[
              IconButton(
                tooltip: l.cameraBeautyAdjust,
                style: style,
                onPressed: onBeauty,
                isSelected: beautyOpen || beautyOn,
                icon: const Icon(Icons.face_retouching_off),
                selectedIcon: const Icon(Icons.face_retouching_natural),
              ),
              gap(),
            ],
            if (drawsFaceEffects) ...[
              IconButton(
                tooltip: l.faceEffectTray,
                style: style,
                onPressed: onFaceEffects,
                isSelected: state.faceEffect != null,
                icon: const Icon(Icons.auto_awesome_outlined),
                selectedIcon: const Icon(Icons.auto_awesome),
              ),
              gap(),
            ],
            IconButton(
              tooltip: l.cameraTimer,
              style: style,
              onPressed: onTimer,
              icon: timerSeconds == 0
                  ? const Icon(Icons.timer_outlined)
                  : _Glyph('${timerSeconds}s', color: p.onCamera),
            ),
            gap(),
            IconButton(
              tooltip: l.cameraRatio,
              style: style,
              onPressed: onRatio,
              icon: _Glyph(ratio, color: p.onCamera),
            ),
            gap(),
            // 돌리기: 누를 때마다 90° → 180° → 270° → 처음. 돌린 상태면 각도를 보여준다.
            IconButton(
              key: const ValueKey('camera.rotate'),
              tooltip: l.cameraRotate,
              style: style,
              onPressed: onRotate,
              icon: spins % 4 == 0
                  ? const Icon(Icons.rotate_90_degrees_cw_outlined)
                  : _Glyph('${spins % 4 * 90}°', color: p.onCamera),
            ),
            gap(),
            IconButton(
              tooltip: grid ? l.cameraGridOn : l.cameraGridOff,
              style: style,
              onPressed: onGrid,
              isSelected: grid,
              icon: const Icon(Icons.grid_off),
              selectedIcon: const Icon(Icons.grid_on),
            ),
          ],
        ],
      ),
    );
  }
}

/// 아이콘 자리에 넣는 짧은 기호(3s, 3:4). 큰 글씨에서도 동그라미 안에 맞게 줄인다.
class _Glyph extends StatelessWidget {
  const new(this.text, {required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: BcSize.toolIcon,
    child: FittedBox(
      child: Text(text, style: Theme.of(context).textTheme.labelMedium?.copyWith(color: color)),
    ),
  );
}

/// 3×3 구도 선.
class CameraGridPainter extends CustomPainter {
  const new();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0x66FFFFFF)
      ..strokeWidth = 1;
    for (var i = 1; i < 3; i++) {
      final x = size.width * i / 3;
      final y = size.height * i / 3;
      canvas
        ..drawLine(Offset(x, 0), Offset(x, size.height), paint)
        ..drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(CameraGridPainter oldDelegate) => false;
}

/// 탭한 곳에 잠깐 뜨는 초점 링.
class _FocusRing extends StatelessWidget {
  const new({required this.at});

  final Offset at;

  static const double size = 64;

  @override
  Widget build(BuildContext context) => Positioned(
    left: at.dx - size / 2,
    top: at.dy - size / 2,
    child: IgnorePointer(
      child: TweenAnimationBuilder<double>(
        key: ValueKey(at),
        tween: Tween(begin: 1.3, end: 1),
        duration: BcMotion.baseValue,
        builder: (_, k, _) => Transform.scale(
          scale: k,
          child: Container(
            key: const ValueKey('camera.focusRing'),
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: BcTheme.of(context).onCamera, width: 1.5),
            ),
          ),
        ),
      ),
    ),
  );
}

/// 확대 중 배율. 누르면 1배로.
class _ZoomBadge extends StatelessWidget {
  const new({required this.zoom, required this.onReset});

  final double zoom;
  final Future<void> Function() onReset;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    return Semantics(
      button: true,
      label: l.cameraZoomReset,
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(BcRadius.pill),
        onTap: () => unawaited(onReset()),
        child: Container(
          constraints: const BoxConstraints(
            minWidth: BcSize.touchTarget,
            minHeight: BcSize.touchTarget,
          ),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: BcSpace.md),
          decoration: BoxDecoration(
            color: p.camera.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(BcRadius.pill),
          ),
          child: Text(
            '${zoom.toStringAsFixed(1)}×',
            style: Theme.of(context).textTheme.labelLarge?.copyWith(color: p.onCamera),
          ),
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
                slotLabel(l, state.slot),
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

/// 카메라 보정 판: 보정 켬·끔 · 처음 값으로, 그 밑에 편집기와 같은 아이콘 줄 + 막대(−/+ 1 단위·세밀하게).
/// 보이는 도구는 이 기기 등급(cameraTierProvider)에서 실시간으로 그릴 수 있는 것만 — 낮은 기기에선 얼굴형이 빠진다.
class _BeautyPanel extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final settings = ref.watch(appSettingsProvider);
    final tier = ref.watch(cameraTierProvider).value ?? QualityTier.q1;
    final camera = ref.read(cameraControllerProvider.notifier);
    final tools = camera.cameraBeautyTools(tier);
    return Padding(
      key: const ValueKey('camera.beautyPanel'),
      padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              // 작은 폰·큰 글씨에서도 넘치지 않게 둘 다 줄어들 수 있게 둔다(줄임표).
              Flexible(
                child: FilterChip(
                  key: const ValueKey('camera.beautyOnOff'),
                  label: Text(
                    settings.beautyOn ? l.cameraBeautyOn : l.cameraBeautyOff,
                    overflow: TextOverflow.ellipsis,
                  ),
                  selected: settings.beautyOn,
                  showCheckmark: false,
                  onSelected: (on) => unawaited(camera.setBeautyOn(on: on)),
                ),
              ),
              const Spacer(),
              Flexible(
                child: TextButton(
                  key: const ValueKey('camera.beautyReset'),
                  onPressed: settings.cameraBeauty.isEmpty
                      ? null
                      : () => unawaited(camera.resetCameraBeauty()),
                  style: TextButton.styleFrom(foregroundColor: p.onCamera),
                  child: Text(l.commonReset, overflow: TextOverflow.ellipsis),
                ),
              ),
            ],
          ),
          if (tools.isNotEmpty)
            SliderDeck(
              onCamera: true,
              items: [
                for (final t in tools)
                  DeckItem(
                    id: t.id,
                    label: toolLabel(l, t.id),
                    toolId: t.id,
                    min: CameraController.mainParam(t)!.min ?? 0,
                    max: CameraController.mainParam(t)!.max ?? 100,
                    defaultValue: (CameraController.mainParam(t)!.defaultValue as int?) ?? 0,
                    value: camera.cameraBeautyValue(t),
                  ),
              ],
              onChanged: (id, v) => unawaited(camera.setCameraBeauty(id, v)),
            ),
        ],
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
                const SizedBox(width: BcSpace.sm),
                Expanded(
                  child: GestureDetector(
                    onDoubleTap: () => unawaited(camera.resetIntensity()),
                    // 카메라는 까만 바탕 흰 글자 — 막대도 흰색 (사진 색을 해치지 않게, CLAUDE.md 5장).
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        activeTrackColor: BcTheme.of(context).onCamera,
                        inactiveTrackColor: BcTheme.of(context).onCamera.withValues(alpha: 0.3),
                        thumbColor: BcTheme.of(context).onCamera,
                        overlayColor: BcTheme.of(context).onCamera.withValues(alpha: 0.12),
                      ),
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

  /// 카메라 칩: 까만 바탕 위 흰 글자, 고른 것만 흰 바탕 (사진 색을 해치지 않게 — CLAUDE.md 5장 카메라 예외).
  Widget _chip(
    BuildContext context,
    String label, {
    required bool selected,
    required VoidCallback onTap,
  }) {
    final p = BcTheme.of(context);
    return Semantics(
      button: true,
      selected: selected,
      child: InkResponse(
        onTap: onTap,
        containedInkWell: true,
        highlightShape: BoxShape.rectangle,
        borderRadius: BorderRadius.circular(BcRadius.pill),
        child: Center(
          child: AnimatedContainer(
            duration: BcMotion.fast,
            margin: const EdgeInsets.only(right: BcSpace.xs),
            padding: const EdgeInsets.symmetric(horizontal: BcSpace.md, vertical: BcSpace.xs + 2),
            decoration: BoxDecoration(
              color: selected ? p.onCamera : Colors.transparent,
              borderRadius: BorderRadius.circular(BcRadius.pill),
            ),
            child: Text(
              label,
              style: Theme.of(context).textTheme.labelLarge
                  ?.copyWith(color: selected ? p.camera : p.onCamera.withValues(alpha: 0.78)),
            ),
          ),
        ),
      ),
    );
  }
}

/// 아래 막대 (인스타 배치): 왼쪽 최근 사진 · 가운데 필터 띠와 셔터 · 오른쪽 렌즈 전환.
class _BottomBar extends ConsumerWidget {
  const new({
    required this.state,
    required this.onFlip,
    required this.onGallery,
    required this.onOriginal,
    this.recentThumb,
  });

  /// 최근 사진 썸네일 경로. null 이면 앨범 아이콘.
  final String? recentThumb;

  final CameraViewState state;
  final VoidCallback? onFlip;
  final VoidCallback onGallery;

  /// 이름 칸 ⓧ: 원본(필터 없음)으로.
  final VoidCallback onOriginal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final ready = state.status == CameraStatus.ready;
    final f = state.filter;
    final camera = ref.read(cameraControllerProvider.notifier);
    return IconTheme(
      data: IconThemeData(color: p.onCamera, size: 24),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(BcSpace.sm, BcSpace.sm, BcSpace.sm, BcSpace.md),
        child: Row(
          children: [
            _RecentThumbButton(
              path: recentThumb,
              label: recentThumb == null ? l.cameraEditFromGallery : l.cameraRecentPhoto,
              onTap: onGallery,
            ),
            const SizedBox(width: BcSpace.sm),
            // 지금 필터 이름 알약: 왼쪽 ☆ 즐겨찾기, 오른쪽 ⓧ 원본으로 (원본일 땐 없음).
            Expanded(
              child: Container(
                key: const ValueKey('camera.filterPill'),
                height: BcSize.touchTarget,
                decoration: BoxDecoration(
                  color: p.onCamera.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(BcRadius.pill),
                ),
                child: Row(
                  children: [
                    if (ready && f != null && state.camera == null)
                      IconButton(
                        tooltip: state.slot.favorite ? l.filterFavoriteRemove : l.filterFavoriteAdd,
                        onPressed: camera.toggleFavorite,
                        icon: Icon(state.slot.favorite ? Icons.star : Icons.star_border),
                      )
                    else
                      const SizedBox(width: BcSize.touchTarget),
                    Expanded(
                      child: Text(
                        ready ? slotLabel(l, state.slot) : '',
                        key: const ValueKey('camera.filterName'),
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(color: p.onCamera),
                      ),
                    ),
                    if (ready && f != null)
                      IconButton(
                        tooltip: l.cameraFilterOriginal,
                        onPressed: onOriginal,
                        icon: const Icon(Icons.cancel_outlined),
                      )
                    else
                      const SizedBox(width: BcSize.touchTarget),
                  ],
                ),
              ),
            ),
            const SizedBox(width: BcSpace.sm),
            DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: p.onCamera.withValues(alpha: 0.14),
              ),
              child: IconButton(
                tooltip: l.cameraFlip,
                onPressed: onFlip,
                icon: const Icon(Icons.flip_camera_ios_outlined),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 셔터 둘레 필터 띠. 가운데(셔터 고리 안)가 지금 필터다.
///
/// 밀면 지나가는 필터를 프리뷰로 보여 주고([onPreview]), 멈춘 자리를 고른다([onSelect]).
/// 화면을 밀어 필터를 바꾸면 띠도 따라온다. 가운데를 누르면 촬영, 옆 동그라미를 누르면 그 필터로.
class FilterCarousel extends StatefulWidget {
  const new({
    super.key,
    required this.state,
    required this.countingDown,
    required this.onShutter,
    required this.onPreview,
    required this.onSelect,
    this.liveThumbs,
  });

  final CameraViewState state;
  final bool countingDown;
  final VoidCallback? onShutter;
  final ValueChanged<int> onPreview;
  final ValueChanged<int> onSelect;

  /// 동그라미에 지금 비친 모습을 입힐 때 (실시간 카메라). null 이면 견본 사진.
  final LiveThumbs? liveThumbs;

  /// 동그라미 한 칸 너비.
  static const double item = 64;

  /// 띠 높이 (셔터 고리 + 여유).
  static const double height = BcSize.shutter + BcSpace.sm;

  @override
  State<FilterCarousel> createState() => _FilterCarouselState();
}

class _FilterCarouselState extends State<FilterCarousel> {
  PageController? _pages;
  double _width = 0;

  /// 사용자가 손으로 미는 중 (프로그램이 옮기는 것과 구분).
  bool _dragging = false;

  PageController _controllerFor(double width) {
    final stale = _pages;
    // 띠는 카메라가 준비된 뒤에야 붙는다. 그 사이 지금 필터가 바뀌었으면(템플릿에서 필터를 골라 연 카메라)
    // 처음 자리도 거기로 — 안 그러면 띠는 원본에, 고른 건 다른 필터라 셔터를 누르면 원본이 골라진다.
    final moved = stale != null && !stale.hasClients && stale.initialPage != widget.state.index;
    if (_pages == null || width != _width || moved) {
      final old = _pages;
      _width = width;
      _pages = PageController(
        viewportFraction: (FilterCarousel.item / width).clamp(0.05, 1.0),
        initialPage: widget.state.index,
      );
      if (old != null) WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
    return _pages!;
  }

  @override
  void didUpdateWidget(FilterCarousel old) {
    super.didUpdateWidget(old);
    final pages = _pages;
    final index = widget.state.index;
    if (_dragging || pages == null || !pages.hasClients) return;
    if ((pages.page ?? index.toDouble()).round() != index) {
      pages.animateToPage(index, duration: BcMotion.baseValue, curve: Curves.easeOutCubic);
    }
  }

  @override
  void dispose() {
    _pages?.dispose();
    super.dispose();
  }

  bool _onScroll(ScrollNotification n) {
    if (n is ScrollStartNotification && n.dragDetails != null) _dragging = true;
    if (n is ScrollEndNotification && _dragging) {
      _dragging = false;
      final i = (_pages?.page ?? widget.state.index.toDouble()).round();
      if (i != widget.state.index) widget.onSelect(i);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final s = widget.state;
    final ready = s.status == CameraStatus.ready;
    return SizedBox(
      height: FilterCarousel.height,
      child: LayoutBuilder(
        builder: (context, box) {
          final pages = _controllerFor(box.maxWidth);
          return Stack(
            alignment: Alignment.center,
            children: [
              if (ready)
                Semantics(
                  label: l.cameraFilterStrip,
                  child: NotificationListener<ScrollNotification>(
                    onNotification: _onScroll,
                    child: PageView.builder(
                      key: const ValueKey('camera.filterStrip'),
                      controller: pages,
                      itemCount: s.order.length,
                      onPageChanged: (i) {
                        if (_dragging) widget.onPreview(i);
                      },
                      itemBuilder: (_, i) => Center(
                        child: _FilterDot(
                          slot: s.order.slots[i],
                          layer: s.layerAt(i),
                          live: widget.liveThumbs,
                          label: slotLabel(l, s.order.slots[i]),
                          selected: i == s.index,
                          // 가운데 동그라미 = 셔터 자리. 누르면 찍는다.
                          onTap: i == s.index
                              ? widget.onShutter
                              : () {
                                  pages.animateToPage(
                                    i,
                                    duration: BcMotion.baseValue,
                                    curve: Curves.easeOutCubic,
                                  );
                                  widget.onSelect(i);
                                },
                        ),
                      ),
                    ),
                  ),
                ),
              // 셔터: 가운데 고리. 안쪽은 비워서 지금 필터 동그라미가 보인다.
              // 손가락은 통과시켜 고리 위에서 밀어도 띠가 움직이게 하고, 누르기는 가운데 동그라미가 받는다.
              // 띠가 없을 때(카메라 준비 전)는 고리가 직접 받는다.
              Semantics(
                button: true,
                label: l.cameraShutter,
                onTap: widget.onShutter,
                child: IgnorePointer(
                  ignoring: ready,
                  child: GestureDetector(
                    key: const ValueKey('camera.shutter'),
                    onTap: widget.onShutter,
                    child: AnimatedContainer(
                      duration: BcMotion.fast,
                      width: BcSize.shutter,
                      height: BcSize.shutter,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: widget.onShutter == null ? p.onCameraMuted : p.onCamera,
                          width: 4,
                        ),
                        color: widget.countingDown
                            ? p.onCamera.withValues(alpha: 0.24)
                            : s.capturing
                            ? p.onCamera.withValues(alpha: 0.5)
                            : ready
                            ? Colors.transparent
                            : p.onCamera.withValues(alpha: 0.9),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 필터 띠 동그라미 하나: 지금 카메라에 비친 모습에 그 필터를 입힌 그림 (LiveThumbs, 기기 기본 카메라 필터 고르기처럼).
/// 실시간 프레임이 없으면 견본 사진(템플릿 필터 카드와 같은 그림). 원본은 그림 없이 하얀 동그라미, 그림이 아직이면 이름 글자.
class _FilterDot extends ConsumerStatefulWidget {
  const new({
    required this.slot,
    required this.layer,
    required this.live,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final FilterSlot slot;

  /// 입힐 모양 (이 렌즈의 기억한 세기 — 찍었을 때와 같은 색).
  final FilterLayer layer;

  /// 실시간 카메라면 지금 비친 모습에 입힌 그림. null 이면 견본 사진(템플릿 필터 카드와 같은 그림).
  final LiveThumbs? live;
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  static const double size = 52;

  @override
  ConsumerState<_FilterDot> createState() => _FilterDotState();
}

class _FilterDotState extends ConsumerState<_FilterDot> {
  ui.Image? _image;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(_FilterDot old) {
    super.didUpdateWidget(old);
    if (old.slot != widget.slot) {
      _image = null;
      _load();
    }
  }

  void _load() {
    final slot = widget.slot;
    final f = slot.filter;
    // 원본은 그림 없이 하얀 동그라미 (기본 셔터 모양).
    if (f == null) return;
    final thumbs = ref.read(filterThumbsProvider);
    final hit = thumbs.cached(slot.id!);
    if (hit != null) {
      _image = hit;
      return;
    }
    final baking = switch (slot.camera) {
      final c? => thumbs.ofCamera(c),
      null => thumbs.of(f),
    };
    unawaited(
      baking.then((img) {
        if (mounted && widget.slot == slot && img != null) setState(() => _image = img);
      }, onError: (Object _) {}),
    );
  }

  @override
  Widget build(BuildContext context) {
    final live = widget.live;
    if (live == null || widget.slot.isOriginal) return _dot(context, _image);
    // 지금 비친 모습에 입힌 그림 (굽기 전엔 견본 그림 → 이름 글자).
    return ListenableBuilder(
      listenable: live,
      builder: (context, _) => _dot(context, live.imageFor(widget.slot, widget.layer) ?? _image),
    );
  }

  Widget _dot(BuildContext context, ui.Image? image) {
    final p = BcTheme.of(context);
    final selected = widget.selected;
    // 원본 = 하얀 동그라미. 가운데(셔터 고리 안)에 오면 흔한 카메라 앱의 기본 셔터 모양이 된다.
    final original = widget.slot.isOriginal;
    return Semantics(
      button: widget.onTap != null,
      selected: selected,
      label: widget.label,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: BcMotion.fast,
          width: selected ? _FilterDot.size + 4 : _FilterDot.size,
          height: selected ? _FilterDot.size + 4 : _FilterDot.size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: original ? p.onCamera : p.camera.withValues(alpha: 0.45),
            border: Border.all(color: p.onCamera.withValues(alpha: selected ? 0 : 0.6)),
          ),
          clipBehavior: Clip.antiAlias,
          alignment: Alignment.center,
          child: original
              ? null
              : image != null
              ? RawImage(
                  image: image,
                  fit: BoxFit.cover,
                  width: double.infinity,
                  height: double.infinity,
                )
              : Padding(
                  padding: const EdgeInsets.all(BcSpace.xs),
                  child: FittedBox(
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(color: p.onCamera),
                    ),
                  ),
                ),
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
  const new({
    required this.capture,
    required this.turns,
    required this.onRetake,
    required this.onSave,
    required this.onEdit,
  });

  final CaptureResult capture;

  /// 돌리기로 돌려 둔 방향 (90° 단위). 편집기로도 이 방향 그대로 간다.
  final int turns;
  final VoidCallback onRetake;
  final VoidCallback onSave;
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
                child: RotatedBox(
                  key: const ValueKey('camera.review.rotation'),
                  quarterTurns: turns,
                  child: Image.file(
                    File(capture.path),
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => const SizedBox(height: 160),
                  ),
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
                  child: OutlinedButton(
                    key: const ValueKey('camera.review.edit'),
                    onPressed: onEdit,
                    child: Text(l.captureReviewEdit),
                  ),
                ),
              ],
            ),
            const SizedBox(height: BcSpace.md),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const ValueKey('camera.review.save'),
                onPressed: onSave,
                child: Text(l.captureReviewSave),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
