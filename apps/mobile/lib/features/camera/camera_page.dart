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
import 'package:beautychange/core/device/device_tier.dart';
import 'package:beautychange/core/l10n/camera_labels.g.dart';
import 'package:beautychange/core/l10n/labels.g.dart';
import 'package:beautychange/core/permissions/permission_flow.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/widgets/back_guard.dart';
import 'package:beautychange/core/widgets/bc_sheet.dart';
import 'package:beautychange/core/widgets/photo_pick.dart';
import 'package:beautychange/core/widgets/rounded_image.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_template_page.dart';
import 'package:beautychange/features/camera/camera_controller.dart';
import 'package:beautychange/features/camera/camera_picker_sheet.dart';
import 'package:beautychange/features/camera/capture_review.dart';
import 'package:beautychange/features/camera/effect_maker.dart';
import 'package:beautychange/features/camera/effect_words.dart';
import 'package:beautychange/features/camera/face_effect_sheet.dart';
import 'package:beautychange/features/camera/focus_point.dart';
import 'package:beautychange/features/camera/fx/face_fx_thumb.dart';
import 'package:beautychange/features/camera/fx/fx_mix.dart';
import 'package:beautychange/features/camera/guide/guide_overlay.dart';
import 'package:beautychange/features/camera/guide/view_guide.dart';
import 'package:beautychange/features/camera/live/live_camera_engine.dart';
import 'package:beautychange/features/camera/live/live_camera_preview.dart';
import 'package:beautychange/features/camera/live_thumbs.dart';
import 'package:beautychange/features/camera/look_bake.dart';
import 'package:beautychange/features/camera/shoot_way.dart';
import 'package:beautychange/features/camera/video/loop_shot.dart';
import 'package:beautychange/features/camera/video/recording_hud.dart';
import 'package:beautychange/features/camera/video/video_review.dart';
import 'package:beautychange/features/editor/editor_controller.dart'
    show SaveAlreadySaved, SaveDone, SaveFailed, SaveNeedsPro, SaveOutcome;
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/param_deck.dart';
import 'package:beautychange/features/my_effects/my_effect_sheet.dart';
import 'package:beautychange/features/my_effects/my_effect_store.dart';
import 'package:beautychange/features/templates/filter_thumbs.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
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

  /// 동영상을 찍는 동안 0 → 1 (최대 길이). 위 시간 글씨와 셔터 둘레 띠가 같이 본다.
  /// '동작 줄이기'를 켜도 시간은 그대로 흘러야 한다.
  late final AnimationController _clock;

  /// 셔터를 누른 채 옆으로 민 정도 (0 = 제자리, 1 = 고정).
  double _lockNear = 0;

  /// 누르기 시작할 때의 배율 (위로 밀면 확대).
  double _holdZoom = 1;

  /// 동영상을 굽는 중이면 0~1.
  double? _videoProgress;
  Timer? _toastTimer;

  int _timerSeconds = 0;

  /// 셔터를 누르면 무엇을 찍나. 왼쪽 아이콘(∞ · 칸 · ⏹)을 누르면 그것, 다시 누르면 사진.
  ShootWay _way = ShootWay.photo;

  /// 네컷을 찍는 중이면 지금까지 찍은 사진.
  List<String>? _four;
  Completer<bool>? _counted;

  /// 보정 판(아이콘 줄 + 막대)이 열려 있는가.
  bool _beautyOpen = false;

  /// 카메라 고르는 판이 열려 있나. 그동안 도구·띠를 치우고 미리보기를 판 위로 줄인다 (얼굴이 가리지 않게).
  bool get _picking => _sheet != null;

  /// 아래 판이 열려 있으면 그 높이. 미리보기가 그만큼 위로 올라가 얼굴이 다 보이고, 못 누르는 단추는 숨는다.
  double? _sheet;

  Future<void> _pickCamera(LiveLook? live) async {
    setState(() => _sheet = cameraPickerHeight(context));
    await showCameraPicker(context, still: live?.still());
    if (mounted) setState(() => _sheet = null);
  }

  /// 구도 도우미를 켜고 끈다. 켤 때 한 번 무엇을 하는지 말해 준다 (멈추기 전에는 아무것도 안 보인다).
  void _toggleGuide({required bool on}) {
    unawaited(HapticFeedback.selectionClick());
    ref.read(analyticsProvider).cameraGuide(onValue: on);
    ref.read(appSettingsProvider.notifier).update((x) => x.copyWith(cameraGuide: on));
    final messenger = ScaffoldMessenger.of(context);
    if (on) {
      _say(messenger, AppLocalizations.of(context).guideIntro);
    } else {
      messenger.hideCurrentSnackBar();
    }
  }

  /// 소리 끔 (ADR 0073): 켜면 셔터음 없이 작게, 끄면 고화질 (셔터음은 기기 설정에 따른다).
  void _toggleQuiet({required bool quiet}) {
    unawaited(HapticFeedback.selectionClick());
    final l = AppLocalizations.of(context);
    _say(ScaffoldMessenger.of(context), quiet ? l.cameraQuietOnToast : l.cameraQuietOffToast);
    unawaited(_camera.setQuiet(quiet: quiet));
  }

  /// 찍는 화면의 안내. 셔터 띠 위에 띄운다 — 아래에 띄우면 사라질 때까지 셔터를 덮어 못 찍는다.
  void _say(ScaffoldMessengerState messenger, String text, [SnackBarAction? action]) => messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        key: const ValueKey('camera.toast'),
        content: Text(text),
        action: action,
        persist: false,
        margin: const EdgeInsets.fromLTRB(
          BcSpace.lg,
          0,
          BcSpace.lg,
          BcSpace.md * 2 + FilterCarousel.height + BcSize.touchTarget + BcSpace.lg,
        ),
      ),
    );

  /// 지금 화면을 내 효과로 저장한다. 이름은 알아서 붙이고, 바꾸고 싶으면 안내에서 바로 바꾼다 (묻고 저장하지 않는다).
  Future<void> _saveLook() async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final s = ref.read(cameraControllerProvider);
    final base = switch ((s.faceEffect, s.camera)) {
      (final e?, _) => faceEffectName(l, e),
      (_, final c?) => cameraLabel(l, c.id),
      _ => l.myEffectTitle,
    };
    unawaited(HapticFeedback.mediumImpact());
    final made = await _camera.saveLook((n) => n == 1 ? base : '$base $n');
    if (made == null || !mounted) return;
    _say(
      messenger,
      l.myEffectSavedToast,
      SnackBarAction(label: l.projectsRename, onPressed: () => unawaited(_editLook(made))),
    );
  }

  /// 내 효과 이름 바꾸기·지우기.
  Future<void> _editLook(SavedLook look) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final edit = await showMyEffectSheet(context, look);
    if (!mounted) return;
    switch (edit) {
      case null:
        return;
      case MyEffectRenamed(:final name):
        await ref.read(myEffectsProvider.notifier).rename(look.id, name);
      case MyEffectRemake():
        await _makeEffect(edit: look);
      case MyEffectDeleted():
        final bringBack = await _camera.deleteLook(look.id);
        if (!messenger.mounted) return;
        _say(
          messenger,
          l.myEffectDeletedToast,
          SnackBarAction(label: l.editorUndo, onPressed: () => unawaited(bringBack())),
        );
    }
  }

  /// 왼쪽 도구 줄을 끝까지 펼쳤나.
  bool _moreTools = false;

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
    return _liveThumbs = LiveThumbs(look.thumb);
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
    _clock = AnimationController(
      vsync: this,
      duration: _camera.videoLimit,
      animationBehavior: AnimationBehavior.preserve,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_start()));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _settle.dispose();
    _toast.dispose();
    _clock.dispose();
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

  /// 셔터 위 한 줄(배율·찍는 법)이 앉을 높이. 필터 띠 바로 위이되 미리보기 아래 모서리에 걸치지 않게 사진 안으로 올린다.
  static double _aboveStrip(BoxConstraints box, double ratio) => math.max(
    BcSpace.md + FilterCarousel.height + BcSpace.sm,
    (box.maxHeight - box.maxWidth / ratio) / 2 + BcSpace.sm,
  );

  /// 앱이 지금 뒤에 있나 (기다리는 사이 또 나갔을 수 있다).
  bool get _gone => switch (WidgetsBinding.instance.lifecycleState) {
    null || AppLifecycleState.resumed => false,
    _ => true,
  };

  /// 편집 화면을 위에 띄워 둔 동안 true — 그 사이 앱을 껐다 켜도 뒤에 숨은 카메라를 켜지 않는다.
  bool _away = false;

  Future<void> _start() => _starting ??= _startOnce().whenComplete(() => _starting = null);

  /// 앱으로 돌아왔을 때. 켜던 중이면 끝나길 기다렸다가, 그 사이 닫혔으면 다시 켠다.
  /// 권한이 없던 화면이면 묻지 않고 상태만 다시 본다 (설정에서 켜고 돌아온 경우).
  Future<void> _resume() async {
    await _starting;
    // 닫는 중에 돌아왔으면 다 닫힌 다음에 본다 (아직 켜져 있는 줄 알고 안 열면 까만 화면에 남는다).
    if (mounted) await _camera.closing;
    if (!mounted || _away || _gone) return;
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
    // 여는 사이 화면을 나갔다.
    if (!mounted) return;
    _showFilterName();
    unawaited(_refreshRecent());
    if (!_openEffectsOnce) return;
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
    String? openTool,
  }) async {
    ref.read(analyticsProvider).firstEditStart(source: source);
    // 찍은 사진은 돌려 둔 방향 그대로 편집기에 넘긴다 (편집 기록의 회전 한 줄, 되돌리기 가능).
    // 필터 입히기 전 사진이 있으면 그걸 열고 필터는 한 줄로 → 편집기에서 바꾸거나 뺄 수 있다.
    await _visit(
      Routes.editorWith(
        source: path,
        rotateTurns: turns,
        filterId: filterId,
        filterAmount: filterAmount,
        category: openTool == null ? null : ToolCategory.decor,
        ops: ops,
        open: openTool,
      ),
    );
  }

  /// 카메라를 놓고 다른 화면에 다녀온다. 돌아오면 다시 켠다.
  Future<void> _visit(String location) async {
    _cancelCountdown();
    _away = true;
    try {
      await _starting;
      await _camera.pause();
      if (!mounted) return;
      await context.push(location);
    } finally {
      _away = false;
    }
    if (!mounted) return;
    if (ref.read(cameraControllerProvider).status == CameraStatus.idle) await _start();
  }

  /// 확인 화면 [저장] — 편집기 저장과 같은 순서 (권한 → 판정 → 저장기 → 보관함). PRO 얼굴 효과로 찍은
  /// 무료 사용자에게는 결제창으로 바로 보내지 않고 먼저 알려 준다 (ADR 0019 보탬).
  /// [share] 면 보관함에 넣지 않고 같은 결과를 시스템 공유 창으로 보낸다 (보관함 권한을 묻지 않는다).
  Future<void> _saveCapture({bool share = false}) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await _saveOnce(share: share);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  var _saving = false;

  /// PRO 얼굴 효과로 찍었다 (사진에 같이 그려져 뺄 수 없다). PRO 를 보겠다면 true.
  Future<bool> _askProFace(String body) async {
    final l = AppLocalizations.of(context);
    return await showBcSheet(
          context,
          title: l.captureProFaceTitle,
          body: body,
          primary: l.exportSeeProButton,
        ) ??
        false;
  }

  Future<void> _saveOnce({required bool share}) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final permission = share
        ? PermissionState.denied
        : await ensurePermission(context, ref, PermissionKind.photosAdd);
    if (!mounted) return;
    final cooled = DartExporter.cooledSaves;
    final outcome = await _camera.saveCapture(
      toLibrary: permission.usable,
      album: l.appName,
      turns: _turns,
    );
    if (!mounted) return;
    switch (outcome) {
      case SaveNeedsPro():
        if (!await _askProFace(l.captureProFaceBody)) return;
        if (!mounted) return;
        await context.push(Routes.paywallFor(EvTrigger.proToolSave));
        // 결제했으면 바로 다시 저장한다.
        if (mounted && ref.read(entitlementsProvider).isPro) {
          await _saveOnce(share: share);
        }
      case SaveDone(inLibrary: true):
        unawaited(HapticFeedback.mediumImpact());
        _camera.clearCapture();
        final said = DartExporter.cooledSince(cooled) ? l.saveHotSmallToast : l.captureSavedToast;
        messenger.showSnackBar(SnackBar(content: Text(said)));
      case SaveDone(:final result) when share:
        try {
          await ref.read(sharerProvider).share(result.path, mime: 'image/jpeg');
        } on Object {
          messenger.showSnackBar(SnackBar(content: Text(l.aiShareFailedToast)));
        }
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
    // 찍는 중엔 필터를 못 바꾼다 (저장본은 한 필터로 굽는다).
    if (_pinching || ref.read(cameraControllerProvider).recording != null) return;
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
    _zoomFrom = _camera.zoom;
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
    // 고정해 두고 찍는 중이면 셔터 = 그만 찍기.
    if (ref.read(cameraControllerProvider).recording != null) {
      await _camera.finishVideo();
      return;
    }
    if (_four != null) {
      _stopFour();
      return;
    }
    if (_countdown != null) {
      _cancelCountdown();
      return;
    }
    // 네컷은 한 장마다 스스로 센다.
    if (_way != ShootWay.four && _timerSeconds > 0 && !await _count(_timerSeconds)) return;
    if (!mounted) return;
    switch (_way) {
      case ShootWay.photo:
        await _capture();
      case ShootWay.loop:
        // 톡은 안 찍는다: 누르고 있는 동안만 (오너 2026-12-26). 타이머를 켰으면 손을 뗀 채 저절로.
        if (_timerSeconds > 0) {
          await _shootLoop();
        } else {
          _say(ScaffoldMessenger.of(context), AppLocalizations.of(context).shootLoopHint);
        }
      case ShootWay.four:
        await _shootFour();
      case ShootWay.handsFree:
        await _onHoldStart(lock: true);
    }
  }

  /// 화면 가운데서 [seconds] 를 센다. 다 세면 true, 그만두면 false.
  Future<bool> _count(int seconds) {
    final done = _counted = Completer<bool>();
    setState(() => _countdown = seconds);
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      final left = (_countdown ?? 1) - 1;
      if (left == 1) _camera.readyToShoot();
      if (left <= 0) {
        timer.cancel();
        setState(() => _countdown = null);
        done.complete(true);
      } else {
        unawaited(HapticFeedback.selectionClick());
        setState(() => _countdown = left);
      }
    });
    return done.future;
  }

  // ---- 찍는 방식 (ADR 0063) ----

  void _setWay(ShootWay way) {
    unawaited(HapticFeedback.selectionClick());
    _cancelCountdown();
    setState(() => _way = _way == way ? ShootWay.photo : way);
  }

  late final ShutterHold _loopHold = ShutterHold(
    after: loopHoldFor,
    onStart: () {
      if (_countdown == null && !_busyShooting) unawaited(_shootLoop(most: loopMost));
    },
    onMove: (_) {},
    onEnd: () => _camera.endLoop(),
  );

  bool get _busyShooting {
    final s = ref.read(cameraControllerProvider);
    return s.status != CameraStatus.ready || s.capturing || s.recording != null;
  }

  Future<void> _shootLoop({Duration most = loopTake}) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    unawaited(HapticFeedback.mediumImpact());
    setState(() {
      _spins = 0;
      _beautyOpen = false;
    });
    if (!await _camera.shootLoop(most: most) && mounted && !_away) {
      _say(messenger, l.shootLoopFailed);
    }
  }

  /// 네컷: 세고 찍기를 네 번, 다 찍으면 네컷 틀에 담아 보여 준다.
  Future<void> _shootFour() async {
    final l = AppLocalizations.of(context);
    if (_camera.lookNeedsPro) {
      final free = await showBcSheet(
        context,
        title: l.shootFourProTitle,
        body: l.shootFourProBody,
        primary: l.shootFourWithout,
        secondary: l.exportSeeProButton,
      );
      if (!mounted || free == null) return;
      if (!free) {
        await _visit(Routes.paywallFor(EvTrigger.proToolSave));
        return;
      }
      await _camera.setFaceEffect(null);
      await _camera.selectIndex(ref.read(cameraControllerProvider).order.originalIndex);
      if (!mounted) return;
    }
    final cuts = _four = <String>[];
    setState(() {
      _spins = 0;
      _beautyOpen = false;
    });
    // 그만두면 [_four] 가 비거나 새 목록으로 바뀐다.
    bool on() => mounted && identical(_four, cuts);
    while (cuts.length < fourCuts) {
      if (!await _count(_timerSeconds == 0 ? fourCutEvery : _timerSeconds)) {
        // 세다가 앱이 뒤로 갔다 → 네컷을 접는다 (안 접으면 도구가 사라진 채 아무 일도 안 일어난다).
        if (on()) _stopFour();
        return;
      }
      if (!on()) return;
      unawaited(HapticFeedback.lightImpact());
      final r = await _camera.capture(review: false);
      if (!on()) return;
      if (r == null) {
        _stopFour();
        return;
      }
      setState(() => cuts.add(r.path));
    }
    // 마지막 칸까지 찬 걸 보고 넘어간다.
    await Future<void>.delayed(BcMotion.toast);
    if (!on()) return;
    await _visit(Routes.collageWith(cuts, layout: 'strip_card'));
    if (mounted) setState(() => _four = null);
  }

  void _stopFour() {
    _cancelCountdown();
    if (_four != null && mounted) setState(() => _four = null);
  }

  // ---- 동영상 (ADR 0048): 꾹 = 찍기, 떼면 끝, 옆으로 밀면 고정, 위아래로 밀면 확대 ----

  late final ShutterHold _hold = ShutterHold(
    onStart: () => unawaited(_onHoldStart()),
    onMove: _onHoldMove,
    onEnd: _onHoldEnd,
  );

  /// 꾹 누르기로 알아챈 뒤 녹화가 시작되기 전에 손을 뗐다.
  bool _letGo = false;

  Future<void> _onHoldStart({bool lock = false}) async {
    _letGo = false;
    if (_countdown != null) return;
    final s = ref.read(cameraControllerProvider);
    if (s.status != CameraStatus.ready || s.capturing || s.recording != null) return;
    final settings = ref.read(appSettingsProvider);
    final gateway = ref.read(permissionGatewayProvider);
    var mic = await gateway.status(PermissionKind.microphone);
    if (!mounted) return;
    if (!mic.usable && !settings.micAsked) {
      // 처음 한 번만 묻는다. 안내창이 뜨면 손가락은 이미 떨어졌으니, 답을 듣고 다시 누르게 한다.
      final l = AppLocalizations.of(context);
      final messenger = ScaffoldMessenger.of(context);
      mic = await ensurePermission(context, ref, PermissionKind.microphone);
      if (!mounted) return;
      ref.read(appSettingsProvider.notifier).update((x) => x.copyWith(micAsked: true));
      // 소리를 담으려면 카메라를 다시 열어야 한다.
      if (mic.usable) {
        await _starting;
        if (!mounted) return;
        await _camera.pause();
        if (!mounted) return;
        await _start();
      }
      _say(messenger, l.cameraVideoAgain);
      return;
    }
    if (_letGo && !lock) {
      // 1초가 안 되면 사진으로 본다 (camera_controller.dart videoKeepFrom).
      await _capture();
      return;
    }
    _holdZoom = _camera.zoom;
    setState(() {
      _lockNear = 0;
      _spins = 0;
      _beautyOpen = false;
    });
    unawaited(HapticFeedback.mediumImpact());
    final starting = _camera.startVideo(sound: mic.usable);
    if (lock) _camera.lockVideo();
    await starting;
  }

  void _onHoldMove(Offset by) {
    final r = ref.read(cameraControllerProvider).recording;
    if (r == null || r.locked) return;
    final near = (by.dx.abs() / videoLockDrag).clamp(0.0, 1.0);
    if (near >= 1) {
      unawaited(HapticFeedback.selectionClick());
      _camera.lockVideo();
    }
    if (near != _lockNear) setState(() => _lockNear = near);
    // 위로 180dp = 두 배.
    unawaited(_camera.setZoom(_holdZoom * math.pow(2, -by.dy / 180)));
  }

  void _onHoldEnd() {
    _letGo = true;
    final r = ref.read(cameraControllerProvider).recording;
    if (r == null || r.locked) return;
    unawaited(_camera.finishVideo());
  }

  /// 찍기가 시작·끝났을 때 (손 떼기 말고도 시간 다 참·뜨거움으로 끝난다).
  void _onRecording(Recording? before, Recording? now) {
    if (before == null && now != null) {
      _clock.duration = now.most ?? _camera.videoLimit;
      _clock.forward(from: 0);
      return;
    }
    if (before == null || now != null) return;
    _clock.stop();
    unawaited(HapticFeedback.lightImpact());
    final s = ref.read(cameraControllerProvider);
    if (s.lastVideo != null) {
      ref.read(appSettingsProvider.notifier).update((x) => x.copyWith(videoTried: true));
    } else if (s.error != null && s.status == CameraStatus.ready) {
      _say(ScaffoldMessenger.of(context), AppLocalizations.of(context).cameraVideoFailed);
    }
  }

  /// 확인 화면이 뜨면 카메라를 놓고(마이크 표시도 꺼진다), 닫으면 다시 켠다.
  void _onVideo({required bool shown}) {
    _away = shown;
    unawaited(shown ? _camera.pause() : _start());
  }

  Future<void> _saveVideo({
    required Size file,
    required Duration length,
    required bool sound,
    required bool share,
  }) async {
    if (_videoProgress != null) return;
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final permission = share
        ? PermissionState.denied
        : await ensurePermission(context, ref, PermissionKind.photosAdd);
    if (!mounted) return;
    setState(() => _videoProgress = 0);
    final SaveOutcome outcome;
    try {
      outcome = await _camera.saveVideo(
        file: file,
        length: length,
        toLibrary: permission.usable,
        sound: sound,
        album: l.appName,
        onProgress: (v) {
          if (mounted && _videoProgress != null) setState(() => _videoProgress = v);
        },
      );
    } finally {
      if (mounted) setState(() => _videoProgress = null);
    }
    if (!mounted) return;
    switch (outcome) {
      case SaveNeedsPro():
        if (!await _askProFace(l.videoProFaceBody)) return;
        if (!mounted) return;
        await context.push(Routes.paywallFor(EvTrigger.proToolSave));
        if (mounted && ref.read(entitlementsProvider).isPro) {
          await _saveVideo(file: file, length: length, sound: sound, share: share);
        }
      case SaveDone(inLibrary: true):
        unawaited(HapticFeedback.mediumImpact());
        _camera.clearVideo();
        messenger.showSnackBar(SnackBar(content: Text(l.captureSavedToast)));
      case SaveDone(:final result) when share:
        try {
          await ref.read(sharerProvider).share(result.path, mime: 'video/mp4');
        } on Object {
          messenger.showSnackBar(SnackBar(content: Text(l.aiShareFailedToast)));
        }
      case SaveDone():
        if (permission != PermissionState.permanentlyDenied) {
          messenger.showSnackBar(SnackBar(content: Text(l.permPhotosAddDeniedBody)));
        }
      case SaveFailed(code: EngineErrorCode.cancelled):
      case SaveAlreadySaved():
        break;
      case SaveFailed():
        messenger.showSnackBar(SnackBar(content: Text(l.videoSaveFailed)));
    }
  }

  void _cancelCountdown() {
    _countdownTimer?.cancel();
    _countdownTimer = null;
    if (_counted case final c? when !c.isCompleted) c.complete(false);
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
    final engine = ref.read(cameraEngineProvider);
    final picked = await showFaceEffectSheet(
      context,
      still: engine is LiveCameraView ? (engine as LiveCameraView).liveLook?.still() : null,
      catalog: ref.read(faceEffectCatalogProvider),
      selected: s.faceEffect,
      wearsGlasses: s.anyFaceWearsGlasses,
    );
    if (picked == null) return;
    if (picked.make) {
      await _makeEffect();
      return;
    }
    await _camera.setFaceEffect(picked.effect);
  }

  /// 적은 말 → 조각 (ADR 0068).
  Future<EffectWords> _writeEffect(String words, EffectMix now) async {
    final api = ref.read(aiApiProvider)!;
    final analytics = ref.read(analyticsProvider);
    try {
      await api.ensureDevice(birthYear: ref.read(appSettingsProvider).birthYear);
      final r = await api.effectFromWords(
        words,
        now: now,
        pro: ref.read(entitlementsProvider).isPro,
        wearsGlasses: ref.read(cameraControllerProvider).anyFaceWearsGlasses,
      );
      analytics.effectMakeWords(
        outcome: r.mix.isEmpty
            ? EvOutcome.nothing
            : r.leftOut
            ? EvOutcome.leftOut
            : EvOutcome.made,
      );
      return r;
    } on AiApiException catch (e) {
      analytics.effectMakeWords(
        outcome: e.code == 'daily_limit' ? EvOutcome.limit : EvOutcome.failed,
      );
      rethrow;
    }
  }

  /// 내 효과 만들기. 쓰던 효과가 있으면 그것에서 시작하고, [edit] 면 저장해 둔 것을 다시 고친다.
  Future<void> _makeEffect({SavedLook? edit}) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final engine = ref.read(cameraEngineProvider);
    final catalog = ref.read(faceEffectCatalogProvider);
    final analytics = ref.read(analyticsProvider);
    if (edit != null) {
      final s = ref.read(cameraControllerProvider);
      await _camera.selectIndex(s.order.indexOf(FilterSlot.savedSlotId(edit.id)));
      if (!mounted) return;
    }
    final s = ref.read(cameraControllerProvider);
    final before = s.faceEffect;
    final start = FxMix.of(before);
    final clock = Stopwatch()..start();
    analytics.effectMakeOpen(
      from: edit != null
          ? EvFrom.saved
          : before == null
          ? EvFrom.blank
          : EvFrom.effect,
    );
    // 막대를 끄는 동안 카메라에는 마지막 값만 넘긴다 (손을 따라 그려지는 만큼만 일한다).
    EffectMix? next;
    var busy = false;
    Future<void> show(EffectMix mix) async {
      next = mix;
      if (busy) return;
      busy = true;
      while (next != null && mounted) {
        final now = next!;
        next = null;
        await _camera.tryFace(catalog.ofMix(now));
        await SchedulerBinding.instance.endOfFrame;
      }
      busy = false;
    }

    setState(() => _sheet = effectMakerHeight(context));
    final mix = await showEffectMaker(
      context,
      start: start,
      catalog: catalog,
      still: engine is LiveCameraView ? (engine as LiveCameraView).liveLook?.still() : null,
      wearsGlasses: s.anyFaceWearsGlasses,
      isPro: ref.read(entitlementsProvider).isPro,
      byWords: ref.read(aiApiProvider) == null
          ? null
          : (
              agree: () => ensureAiConsent(context, ref, 'effect.words', words: true),
              write: _writeEffect,
            ),
      onChanged: (m) => unawaited(show(m)),
    );
    if (!mounted) return;
    setState(() => _sheet = null);
    next = null;
    final made = mix == null ? null : catalog.ofMix(mix);
    if (made == null) {
      await _camera.tryFace(before);
      return;
    }
    final pieces = mix!.pieces.values;
    analytics.effectMakeSave(
      pieces: pieces.length,
      tuned: pieces.where((p) => !p.asMade).length,
      seconds: clock.elapsed.inSeconds,
    );
    if (edit != null) {
      await _camera.remakeLook(edit, made);
      if (mounted) _say(messenger, l.myEffectSavedToast);
      return;
    }
    final look = await _camera.keepMade(
      made,
      before: before,
      nameOf: (n) => n == 1 ? l.effectMadeName : '${l.effectMadeName} $n',
    );
    if (look == null || !mounted) return;
    _say(
      messenger,
      l.myEffectSavedToast,
      SnackBarAction(label: l.projectsRename, onPressed: () => unawaited(_editLook(look))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(cameraControllerProvider);
    final settings = ref.watch(appSettingsProvider);
    final p = BcTheme.of(context);
    final l = AppLocalizations.of(context);
    // 네이티브 엔진이 없는 빌드면 실시간 카메라 엔진(ADR 0023) — 미리보기를 Flutter 가 그린다.
    final live = switch (ref.watch(cameraEngineProvider)) {
      final LiveCameraView v => v.liveLook,
      _ => null,
    };

    ref
      ..listen(cameraControllerProvider.select((v) => v.index), (prev, next) {
        _tracker?.index = next;
      })
      ..listen<Recording?>(cameraControllerProvider.select((v) => v.recording), _onRecording)
      ..listen(
        cameraControllerProvider.select((v) => v.lastVideo != null),
        (_, shown) => _onVideo(shown: shown),
      );
    final recording = s.recording;
    // 네컷을 찍는 동안은 찍는 중처럼 도구를 치운다.
    final busy = recording != null || _four != null;
    final hold = switch (_way) {
      _ when s.status != CameraStatus.ready || _four != null => null,
      ShootWay.photo when _camera.canRecord => _hold,
      ShootWay.loop when _camera.canLoop => _loopHold,
      _ => null,
    };
    final ways = [
      if (_camera.canLoop) ShootWay.loop,
      ShootWay.four,
      if (_camera.canRecord) ShootWay.handsFree,
    ];

    // 사진 한 장을 찍을 때만 구도를 봐준다 (세는 중·네컷·돌려 놓은 화면에서는 방해만 된다). 안 보이는 동안은 일도 안 시킨다.
    final guiding =
        settings.cameraGuide &&
        s.status == CameraStatus.ready &&
        s.lastCapture == null &&
        _way == ShootWay.photo &&
        !busy &&
        !_picking &&
        _turns == 0 &&
        _countdown == null;
    if (live != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => live.setGuide(on: guiding && mounted));
    }

    final keyboard = MediaQuery.viewInsetsOf(context).bottom;

    return BackGuard(
      // 찍거나 보는 중이면 뒤로 = 그만 찍기·다시 찍기 (카메라에서 튕겨 나가지 않게). 보정 판이 열려 있으면 판만 닫는다.
      canPop:
          recording == null &&
          s.lastVideo == null &&
          s.lastCapture == null &&
          _four == null &&
          !_beautyOpen,
      onBack: () {
        if (_videoProgress != null || _saving) return;
        if (_four != null) {
          _stopFour();
        } else if (recording != null) {
          unawaited(_camera.finishVideo());
        } else if (s.lastVideo != null) {
          _camera.clearVideo();
        } else if (s.lastCapture != null) {
          _camera.clearCapture();
        } else {
          setState(() => _beautyOpen = false);
        }
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor: Colors.black,
          // 키보드는 판이 스스로 피한다. 미리보기까지 줄이면 얼굴이 두 번 작아진다.
          resizeToAvoidBottomInset: false,
          body: Stack(
            fit: StackFit.expand,
            children: [
              // 찍은 사진을 보는 동안엔 뒤 화면을 그리지 않는다 (카메라는 켜 둬 바로 다시 찍게).
              Offstage(
                offstage: s.lastCapture != null || s.lastVideo != null,
                // 안 보이는 동안 반짝임 박자도 멈춘다 (Offstage 는 안 그릴 뿐 시계는 그대로 돈다).
                child: TickerMode(
                  enabled: s.lastCapture == null && s.lastVideo == null,
                  child: SafeArea(
                    child: Column(
                      children: [
                        Expanded(
                          child: ClipRRect(
                            // 인스타처럼 미리보기 아래 모서리를 둥글게, 그 밑은 까만 단추 줄.
                            borderRadius: const BorderRadius.vertical(
                              bottom: Radius.circular(BcRadius.xl),
                            ),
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
                                    onDoubleTap: s.status == CameraStatus.ready && recording == null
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
                                        if (live != null)
                                          _Guiding(
                                            live: live,
                                            builder: (guide) => Center(
                                              child: AspectRatio(
                                                aspectRatio: s.aspectRatio,
                                                child: GuideOverlay(view: guide.view),
                                              ),
                                            ),
                                          ),
                                        if (_focusRing case final at?) _FocusRing(at: at),
                                        if (s.status == CameraStatus.ready) ...[
                                          _FilterNameToast(animation: _toast, state: s),
                                          if (_four case final cuts?)
                                            Align(
                                              alignment: Alignment.topCenter,
                                              child: Padding(
                                                padding: const EdgeInsets.all(BcSpace.md),
                                                child: FourCutStrip(shots: cuts),
                                              ),
                                            )
                                          else if (recording == null)
                                            _StatusBanners(
                                              state: s,
                                              highQuality:
                                                  !settings.quietCapture &&
                                                  !settings.shutterHintSeen,
                                            )
                                          else if (!recording.loop)
                                            Align(
                                              alignment: Alignment.topCenter,
                                              child: Padding(
                                                padding: const EdgeInsets.all(BcSpace.md),
                                                child: RecordingTime(
                                                  clock: _clock,
                                                  sound: recording.sound,
                                                ),
                                              ),
                                            ),
                                          if (_countdown != null)
                                            Align(
                                              // 네컷은 포즈를 보며 기다린다 → 얼굴을 덜 가리게 위로.
                                              alignment: Alignment(0, _four == null ? 0 : -0.6),
                                              child: Text(
                                                '$_countdown',
                                                style: Theme.of(context).textTheme.headlineMedium
                                                    ?.copyWith(color: Colors.white, fontSize: 72),
                                              ),
                                            ),
                                          if (s.capturing)
                                            ColoredBox(
                                              color: p.scrim.withValues(alpha: 0.25),
                                              // 왔다갔다는 묶는 데 1초쯤 걸린다.
                                              child: _way == ShootWay.loop
                                                  ? Center(
                                                      child: CircularProgressIndicator(
                                                        color: p.onCamera,
                                                        semanticsLabel: l.shootLoopMaking,
                                                      ),
                                                    )
                                                  : null,
                                            ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  if (!_picking && !busy)
                                    Positioned.fill(
                                      child: _Tools(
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
                                        ways: ways,
                                        way: _way,
                                        onWay: _setWay,
                                        more: _moreTools,
                                        onMore: () => setState(() => _moreTools = !_moreTools),
                                        spins: _spins,
                                        onRotate: () => setState(() => _spins++),
                                        onRatio: () {
                                          final i = _ratios.indexOf(s.aspectRatio);
                                          unawaited(
                                            _camera.setAspectRatio(
                                              _ratios[(i + 1) % _ratios.length],
                                            ),
                                          );
                                        },
                                        onGrid: () => ref
                                            .read(appSettingsProvider.notifier)
                                            .update((x) => x.copyWith(cameraGrid: !x.cameraGrid)),
                                        guide: live != null && live.canGuide
                                            ? settings.cameraGuide
                                            : null,
                                        onGuide: () => _toggleGuide(on: !settings.cameraGuide),
                                        quiet: settings.quietCapture,
                                        onQuiet: () => _toggleQuiet(quiet: !settings.quietCapture),
                                      ),
                                    ),
                                  if (live != null)
                                    Positioned(
                                      // 확대 배율 알약이 있으면 그 위에.
                                      bottom:
                                          BcSpace.md +
                                          FilterCarousel.height +
                                          BcSpace.sm +
                                          (s.zoom > 1 ? BcSize.touchTarget + BcSpace.xs : 0),
                                      left: 0,
                                      right: 0,
                                      child: _Guiding(
                                        live: live,
                                        builder: (guide) => GuideNote(view: guide.view),
                                      ),
                                    ),
                                  if (s.status == CameraStatus.ready && s.zoom > 1 && !_picking)
                                    Positioned(
                                      bottom: _aboveStrip(box, s.aspectRatio),
                                      left: 0,
                                      right: 0,
                                      child: Center(
                                        child: _ZoomBadge(
                                          zoom: s.zoom,
                                          onReset: () => _camera.setZoom(1),
                                        ),
                                      ),
                                    ),
                                  if (hold != null &&
                                      !guiding &&
                                      recording == null &&
                                      s.zoom <= 1 &&
                                      _countdown == null &&
                                      !_picking &&
                                      !settings.videoTried)
                                    Positioned(
                                      bottom: _aboveStrip(box, s.aspectRatio),
                                      left: 0,
                                      right: 0,
                                      child: _ShutterHint(l.cameraVideoHint),
                                    ),
                                  if (s.status == CameraStatus.ready &&
                                      _way != ShootWay.photo &&
                                      !busy &&
                                      s.zoom <= 1 &&
                                      _countdown == null &&
                                      !_picking)
                                    Positioned(
                                      bottom: _aboveStrip(box, s.aspectRatio),
                                      left: 0,
                                      right: 0,
                                      child: _ShutterHint(
                                        _way.hint(
                                          l,
                                          every: _timerSeconds == 0 ? fourCutEvery : _timerSeconds,
                                        ),
                                      ),
                                    ),
                                  // 필터 띠: 미리보기 아래쪽 전체 너비. 가운데 = 셔터 고리 안 = 지금 필터.
                                  if (!_picking)
                                    Positioned(
                                      // 찍기 시작하면 위 칸들이 빠진다. 열쇠가 없으면 셔터가 새로 만들어져 누르고 있던 손가락을 놓친다.
                                      key: const ValueKey('camera.shutterRow'),
                                      left: 0,
                                      right: 0,
                                      bottom: BcSpace.md,
                                      child: FilterCarousel(
                                        liveThumbs: _liveThumbsFor(live),
                                        onTouch: _camera.readyToShoot,
                                        onMoving: (on) => live?.setMoving(on: on),
                                        state: s,
                                        countingDown: _countdown != null,
                                        alone: _four != null,
                                        way: _way,
                                        onShutter: s.status == CameraStatus.ready
                                            ? _onShutter
                                            : null,
                                        hold: hold,
                                        onRecordHandsFree: hold == null
                                            ? null
                                            : _way == ShootWay.loop
                                            ? () => unawaited(_shootLoop())
                                            : () => unawaited(_onHoldStart(lock: true)),
                                        clock: _clock,
                                        lockNear: _lockNear,
                                        onEditLook: (x) => unawaited(_editLook(x)),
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
                        if (_picking)
                          SizedBox(
                            // 말로 만들 때는 키보드와 그 위 한 줄만큼.
                            height: math.max(
                              _sheet! - MediaQuery.paddingOf(context).bottom,
                              keyboard > 0 ? keyboard + effectWordsHeight : 0,
                            ),
                          )
                        else ...[
                          if (s.status == CameraStatus.ready && _beautyOpen) const _BeautyPanel(),
                          // 찍는 동안엔 자리만 남기고 감춘다 (미리보기 크기가 바뀌지 않게).
                          Visibility(
                            visible: !busy,
                            maintainSize: true,
                            maintainAnimation: true,
                            maintainState: true,
                            child: _BottomBar(
                              state: s,
                              onFlip: s.status == CameraStatus.ready
                                  ? () => unawaited(_camera.flip())
                                  : null,
                              onGallery: () => unawaited(_openGallery()),
                              recentThumb: _photoAccess?.usable ?? false ? _recentThumb : null,
                              onPick: () => unawaited(_pickCamera(live)),
                              onSaveLook: () => unawaited(_saveLook()),
                              onEditLook: (x) => unawaited(_editLook(x)),
                              onOriginal: () {
                                final i = s.order.originalIndex;
                                unawaited(HapticFeedback.selectionClick());
                                // 색을 먼저 벗고, 색이 없으면 얼굴 효과를 벗는다.
                                if (i == s.index) {
                                  unawaited(_camera.setFaceEffect(null));
                                  return;
                                }
                                unawaited(_jumpTo(i));
                              },
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              if (s.lastVideo case final shot?)
                VideoReview(
                  key: ObjectKey(shot),
                  shot: shot,
                  progress: _videoProgress,
                  onRetake: _camera.clearVideo,
                  onSave: ({required file, required length, required sound, required share}) =>
                      unawaited(_saveVideo(file: file, length: length, sound: sound, share: share)),
                  onCancel: () => unawaited(_camera.cancelVideoSave()),
                ),
              if (s.lastCapture case final shot?)
                CaptureReview(
                  capture: shot,
                  spins: _spins,
                  busy: _saving,
                  // 저장하는 중에 눌러도 저장은 끝까지 간다.
                  onRetake: () =>
                      _camera.clearCapture(keep: _saving ? {shot.path, shot.rawPath} : const {}),
                  onRotate: () => setState(() => _spins++),
                  onSave: () => unawaited(_saveCapture()),
                  onShare: () => unawaited(_saveCapture(share: true)),
                  onEdit: (tool) {
                    final raw = shot.rawPath;
                    _camera.clearCapture(keep: {raw ?? shot.path});
                    unawaited(
                      _openEditor(
                        raw ?? shot.path,
                        EvFirstEditStartSource.camera,
                        turns: _turns,
                        filterId: raw == null ? null : shot.filterId,
                        filterAmount: raw == null ? null : shot.filterAmount,
                        ops: raw == null ? const {} : shot.ops,
                        openTool: tool,
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 셔터 위 한 줄 안내: 꾹 누르면 동영상(처음 몇 번만), 고른 찍는 방식이 하는 일.
class _ShutterHint extends StatelessWidget {
  const new(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    return IgnorePointer(
      child: Text(
        text,
        key: const ValueKey('camera.video.hint'),
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: p.onCamera,
          shadows: [Shadow(color: p.camera.withValues(alpha: 0.6), blurRadius: BcSpace.xs)],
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
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: BcTheme.of(context).onCamera,
              foregroundColor: BcTheme.of(context).camera,
            ),
            onPressed: () => unawaited(onAction!()),
            child: Text(action!),
          ),
        ],
      ],
    ),
  );
}

/// 미리보기 위 단추들 (오너가 고른 배치, 2026-12-26): 왼쪽 위 닫기 · 위 가운데 타이머 · 오른쪽 위 더 보기(비율·돌리기·구도 선),
/// 왼쪽 가운데 세로로 얼굴 효과 · 보정 · ∞ · 네컷 · 손 떼고. 바탕 없이 아이콘만 — 화면을 덜 가린다.
class _Tools extends StatelessWidget {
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
    required this.guide,
    required this.onGuide,
    required this.ways,
    required this.way,
    required this.onWay,
    required this.more,
    required this.onMore,
    this.quiet = false,
    this.onQuiet,
    this.drawsFaceEffects = true,
  });

  /// 소리 끔이 켜져 있나. [onQuiet] 가 없으면 버튼을 안 보인다.
  final bool quiet;
  final VoidCallback? onQuiet;

  final CameraViewState state;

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

  /// 구도 도우미가 켜져 있나 (null = 이 카메라에는 없다).
  final bool? guide;
  final VoidCallback onGuide;

  /// 이 기기가 할 수 있는 찍는 방식과 지금 고른 것 (사진이면 아무것도 안 켜짐).
  final List<ShootWay> ways;
  final ShootWay way;
  final ValueChanged<ShootWay> onWay;

  /// 비율·돌리기·구도 선을 펼쳤나.
  final bool more;
  final VoidCallback onMore;

  static const double _iconSize = 30;

  static Widget _scrolls(bool on, Widget child) => on
      ? Align(
          alignment: Alignment.topCenter,
          widthFactor: 1,
          child: SingleChildScrollView(child: child),
        )
      : child;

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
      disabledForegroundColor: p.onCameraMuted,
      iconSize: _iconSize,
    );
    // 고른 방식은 흰 동그라미에 검은 아이콘.
    final picked = IconButton.styleFrom(
      foregroundColor: p.camera,
      backgroundColor: p.onCamera,
      iconSize: _iconSize,
    );
    final left = [
      if (drawsFaceEffects)
        IconButton(
          tooltip: l.faceEffectTray,
          style: style,
          onPressed: onFaceEffects,
          isSelected: state.faceEffect != null,
          icon: const Icon(Icons.emoji_emotions_outlined),
          selectedIcon: const Icon(Icons.emoji_emotions),
        ),
      IconButton(
        tooltip: l.cameraBeautyAdjust,
        style: style,
        onPressed: onBeauty,
        isSelected: beautyOpen || beautyOn,
        icon: const Icon(Icons.face_retouching_off),
        selectedIcon: const Icon(Icons.face_retouching_natural),
      ),
      for (final w in ways)
        IconButton(
          key: ValueKey('camera.way.${w.name}'),
          tooltip: w.label(l),
          style: w == way ? picked : style,
          isSelected: w == way,
          onPressed: () => onWay(w),
          icon: Icon(w.icon, shadows: w == way ? const [] : null),
        ),
    ];
    return IconTheme(
      // 밝은 배경에서도 흰 아이콘이 보이게.
      data: IconThemeData(
        color: p.onCamera,
        shadows: [Shadow(color: p.camera.withValues(alpha: 0.45), blurRadius: BcSpace.sm)],
      ),
      child: Stack(
        children: [
          Positioned(
            left: BcSpace.xs,
            top: BcSpace.xs,
            child: IconButton(
              tooltip: l.commonClose,
              style: style,
              onPressed: onClose,
              icon: const Icon(Icons.close),
            ),
          ),
          if (ready) ...[
            Positioned(
              top: BcSpace.xs,
              left: 0,
              right: 0,
              child: Center(
                child: IconButton(
                  tooltip: l.cameraTimer,
                  style: style,
                  onPressed: onTimer,
                  icon: timerSeconds == 0
                      ? const Icon(Icons.timer_outlined)
                      : _Glyph('${timerSeconds}s', color: p.onCamera),
                ),
              ),
            ),
            Positioned(
              right: BcSpace.xs,
              top: BcSpace.xs,
              // 펼쳐도 셔터 띠를 안 넘는다.
              bottom: more ? BcSpace.md + FilterCarousel.height : null,
              child: _scrolls(
                more,
                Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: BcSpace.xs,
                  children: [
                    IconButton(
                      key: const ValueKey('camera.more'),
                      tooltip: more ? l.cameraLessTools : l.cameraMoreTools,
                      style: style,
                      onPressed: onMore,
                      icon: Icon(more ? Icons.keyboard_arrow_up : Icons.tune),
                    ),
                    if (more) ...[
                      IconButton(
                        tooltip: l.cameraRatio,
                        style: style,
                        onPressed: onRatio,
                        icon: _Glyph(ratio, color: p.onCamera),
                      ),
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
                      IconButton(
                        tooltip: grid ? l.cameraGridOn : l.cameraGridOff,
                        style: style,
                        onPressed: onGrid,
                        isSelected: grid,
                        icon: const Icon(Icons.grid_off),
                        selectedIcon: const Icon(Icons.grid_on),
                      ),
                      if (onQuiet case final toggle?)
                        IconButton(
                          key: const ValueKey('camera.quiet'),
                          tooltip: quiet ? l.cameraSoundOn : l.cameraSoundOff,
                          style: quiet ? picked : style,
                          isSelected: quiet,
                          onPressed: toggle,
                          icon: const Icon(Icons.volume_up_outlined),
                          selectedIcon: const Icon(Icons.volume_off, shadows: []),
                        ),
                      if (guide case final on?)
                        IconButton(
                          key: const ValueKey('camera.guide'),
                          tooltip: on ? l.cameraGuideOn : l.cameraGuideOff,
                          style: on ? picked : style,
                          isSelected: on,
                          onPressed: onGuide,
                          icon: Icon(Icons.filter_center_focus, shadows: on ? const [] : null),
                        ),
                    ],
                  ],
                ),
              ),
            ),
            Positioned(
              left: BcSpace.xs,
              top: BcSize.touchTarget + BcSpace.sm,
              // 셔터 띠와 그 위 안내 한 줄은 비워 둔다.
              bottom: BcSpace.md + FilterCarousel.height + BcSpace.xxl,
              child: LayoutBuilder(
                builder: (context, box) {
                  // 짧은 화면에서는 사이를 좁힌다.
                  final room = (box.maxHeight - left.length * BcSize.touchTarget) / left.length;
                  // 그래도 모자라면(가로로 든 폰) 밀어서 본다.
                  return SingleChildScrollView(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: box.maxHeight),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        spacing: room.clamp(0, BcSpace.md).toDouble(),
                        children: left,
                      ),
                    ),
                  );
                },
              ),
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
                  filterCategoryLabel(l, f.category),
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
        // 위 가운데 타이머 아래.
        padding: const EdgeInsets.fromLTRB(
          BcSpace.md,
          BcSize.touchTarget + BcSpace.sm,
          BcSpace.md,
          BcSpace.md,
        ),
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
    // 얼굴 효과가 같이 켜는 값이 막대에 보인다.
    ref.watch(cameraControllerProvider.select((s) => s.faceEffect));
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
                    defaultValue: camera.cameraBeautyDefault(t),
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

/// 아래 막대 (인스타 배치): 왼쪽 최근 사진 · 가운데 필터 띠와 셔터 · 오른쪽 렌즈 전환.
class _BottomBar extends ConsumerWidget {
  const new({
    required this.state,
    required this.onFlip,
    required this.onGallery,
    required this.onOriginal,
    required this.onPick,
    required this.onSaveLook,
    required this.onEditLook,
    this.recentThumb,
  });

  /// 최근 사진 썸네일 경로. null 이면 앨범 아이콘.
  final String? recentThumb;

  /// 지금 쓰고 있는 것의 이름. 얼굴 효과만 켰으면 그 이름, 색도 있으면 둘 다.
  String _wearing(AppLocalizations l) {
    final look = slotLabel(l, state.slot);
    final face = state.slot.saved == null ? state.faceEffect : null;
    if (face == null) return look;
    final worn = faceEffectName(l, face);
    return state.slot.isOriginal ? worn : '$look · $worn';
  }

  final CameraViewState state;
  final VoidCallback? onFlip;
  final VoidCallback onGallery;

  /// 이름을 누르면 카메라 고르는 판.
  final VoidCallback onPick;

  /// 이름 칸 ⓧ: 원본(필터 없음)으로.
  final VoidCallback onOriginal;

  /// 이름 칸 왼쪽: 지금 화면을 내 효과로 저장 / 내 효과면 이름 바꾸기·지우기.
  final VoidCallback onSaveLook;
  final ValueChanged<SavedLook> onEditLook;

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
            // 지금 필터 이름 알약: 왼쪽 = 할 수 있는 일 하나(내 효과로 저장 · 내 효과 손보기 · ☆ 즐겨찾기),
            // 오른쪽 ⓧ 원본으로 (원본일 땐 없음).
            Expanded(
              child: Container(
                key: const ValueKey('camera.filterPill'),
                height: BcSize.touchTarget,
                decoration: BoxDecoration(
                  color: p.onCamera.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(BcRadius.pill),
                ),
                child: LayoutBuilder(
                  builder: (context, box) => Row(
                    children: [
                      if (ready && state.canSaveLook)
                        // 아이콘만으로는 무슨 버튼인지 모른다 → 글자로.
                        Tooltip(
                          message: l.myEffectSave,
                          excludeFromSemantics: true,
                          child: Semantics(
                            label: l.myEffectSave,
                            button: true,
                            excludeSemantics: true,
                            child: InkWell(
                              key: const ValueKey('camera.saveLook'),
                              onTap: onSaveLook,
                              borderRadius: BorderRadius.circular(BcRadius.pill),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  minWidth: BcSize.touchTarget,
                                  minHeight: BcSize.touchTarget,
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: BcSpace.md),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.bookmark_add_outlined, size: BcSpace.xl),
                                      // 좁은 폰에선 이름 자리를 먼저 준다.
                                      if (box.maxWidth >= 220) const SizedBox(width: BcSpace.xs),
                                      if (box.maxWidth >= 220)
                                        Text(
                                          l.commonSave,
                                          textScaler: MediaQuery.textScalerOf(context)
                                              .clamp(maxScaleFactor: 1.3),
                                          style: Theme.of(context).textTheme.labelLarge
                                              ?.copyWith(color: p.onCamera),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        )
                      else if (ready && state.slot.saved != null)
                        IconButton(
                          key: const ValueKey('camera.editLook'),
                          tooltip: l.myEffectManage,
                          onPressed: () => onEditLook(state.slot.saved!),
                          icon: const Icon(Icons.more_horiz),
                        )
                      else if (ready && f != null && state.camera == null)
                        IconButton(
                          tooltip: state.slot.favorite
                              ? l.filterFavoriteRemove
                              : l.filterFavoriteAdd,
                          onPressed: camera.toggleFavorite,
                          icon: Icon(state.slot.favorite ? Icons.star : Icons.star_border),
                        )
                      else
                        const SizedBox(width: BcSize.touchTarget),
                      Expanded(
                        child: Semantics(
                          button: ready,
                          hint: ready ? l.cameraPickerOpen : null,
                          child: InkWell(
                            key: const ValueKey('camera.pickerOpen'),
                            onTap: ready ? onPick : null,
                            borderRadius: BorderRadius.circular(BcRadius.pill),
                            child: SizedBox(
                              height: BcSize.touchTarget,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Flexible(
                                    child: Text(
                                      ready ? _wearing(l) : '',
                                      key: const ValueKey('camera.filterName'),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context).textTheme.titleSmall
                                          ?.copyWith(color: p.onCamera),
                                    ),
                                  ),
                                  if (ready) const Icon(Icons.expand_less, size: BcSpace.xl),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (ready && (!state.slot.isOriginal || state.faceEffect != null))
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
    required this.clock,
    this.hold,
    this.onRecordHandsFree,
    this.lockNear = 0,
    this.liveThumbs,
    this.onEditLook,
    this.alone = false,
    this.way = ShootWay.photo,
    this.onTouch,
    this.onMoving,
  });

  /// 셔터에 손이 닿았다 (떼기 전에).
  final VoidCallback? onTouch;

  /// 띠를 손으로 미는 중인가 (멈출 때까지).
  final ValueChanged<bool>? onMoving;

  /// 셔터 안에 보일 찍는 방식 (사진이면 지금 필터 그대로).
  final ShootWay way;

  /// 옆 동그라미를 감추고 못 밀게 (네컷을 찍는 중). 동영상을 찍는 중엔 알아서 그렇게 된다.
  final bool alone;

  /// 내 효과 동그라미를 길게 누르면.
  final ValueChanged<SavedLook>? onEditLook;

  /// 셔터를 꾹 누르면 동영상 (못 찍는 엔진이면 null).
  final ShutterHold? hold;

  /// 화면 읽기로 셔터를 길게 누를 때: 손을 떼도 찍히게 바로 고정해서 시작한다.
  final VoidCallback? onRecordHandsFree;

  /// 찍은 시간 0~1 과 자물쇠까지 민 정도.
  final AnimationController clock;
  final double lockNear;

  final CameraViewState state;
  final bool countingDown;
  final VoidCallback? onShutter;
  final ValueChanged<int> onPreview;
  final ValueChanged<int> onSelect;

  /// 동그라미에 지금 비친 모습을 입힐 때 (실시간 카메라). null 이면 견본 사진.
  final LiveThumbs? liveThumbs;

  /// 동그라미 한 칸 너비.
  static const double item = 76;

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
    // 밀던 중에 띠가 사라지면(판이 열림 등) 끝났다는 알림이 안 온다 → 넘기는 중으로 남지 않게.
    if (_dragging) {
      final (thumbs, moving) = (widget.liveThumbs, widget.onMoving);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        thumbs?.hold = false;
        moving?.call(false);
      });
    }
    _pages?.dispose();
    super.dispose();
  }

  bool _onScroll(ScrollNotification n) {
    if (n is ScrollStartNotification && n.dragDetails != null) {
      _dragging = true;
      widget.liveThumbs?.hold = true;
      widget.onMoving?.call(true);
    }
    if (n is ScrollEndNotification && _dragging) {
      _dragging = false;
      widget.liveThumbs?.hold = false;
      widget.onMoving?.call(false);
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
    final recording = s.recording;
    final alone = widget.alone || recording != null;
    final loop = widget.way == ShootWay.loop;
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
                      physics: alone ? const NeverScrollableScrollPhysics() : null,
                      itemCount: s.order.length,
                      onPageChanged: (i) {
                        if (_dragging) widget.onPreview(i);
                      },
                      itemBuilder: (_, i) => Center(
                        // 찍는 동안엔 옆 동그라미를 감춘다. 가운데는 남긴다 — 누르고 있는 손가락이 그 위에 있다.
                        child: Visibility(
                          visible: !alone || i == s.index,
                          maintainSize: true,
                          maintainAnimation: true,
                          maintainState: true,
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
                            hold: i == s.index ? widget.hold : null,
                            onTouch: i == s.index ? widget.onTouch : null,
                            // 가운데는 꾹 = 동영상이라 옆에 있을 때만. (가운데 것은 이름 칸의 … 로)
                            onLongPress: switch ((s.order.slots[i].saved, widget.onEditLook)) {
                              (final x?, final edit?) when i != s.index => () => edit(x),
                              _ => null,
                            },
                          ),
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
                label: recording == null ? l.cameraShutter : l.cameraVideoStop,
                hint: recording != null || widget.hold == null
                    ? null
                    : loop
                    ? l.shootLoopHint
                    : l.cameraVideoHint,
                // 화면 읽기로는 누르고 있기 어렵다 → 두 번 톡이면 저절로 한 번.
                onTap: loop && recording == null
                    ? widget.onRecordHandsFree ?? widget.onShutter
                    : widget.onShutter,
                onLongPressHint: widget.hold == null ? null : l.cameraVideoStart,
                onLongPress: recording == null ? widget.onRecordHandsFree : null,
                child: IgnorePointer(
                  ignoring: ready,
                  child: recording != null
                      ? RecordingRing(clock: widget.clock, locked: recording.locked)
                      : GestureDetector(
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
                            // 무엇을 찍을지 셔터에도 보인다 (누르기 전에 헷갈리지 않게).
                            child: widget.way == ShootWay.photo
                                ? null
                                : Padding(
                                    padding: const EdgeInsets.all(BcSpace.xs),
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: p.onCamera,
                                      ),
                                      child: Icon(widget.way.icon, color: p.camera, size: 30),
                                    ),
                                  ),
                          ),
                        ),
                ),
              ),
              if (recording != null && !recording.locked && !recording.loop)
                Positioned(
                  left: box.maxWidth / 2 + BcSize.shutter / 2 + BcSpace.xs,
                  width: videoLockWidth,
                  child: IgnorePointer(child: RecordingLock(near: widget.lockNear)),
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
    this.hold,
    this.onLongPress,
    this.onTouch,
  });

  final VoidCallback? onLongPress;
  final VoidCallback? onTouch;

  /// 가운데(셔터 자리)면 꾹 누르기 = 동영상.
  final ShutterHold? hold;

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
    // 원본은 그림 없이 하얀 동그라미 (기본 셔터 모양). 지금 비친 모습을 쓰면 견본은 굽지 않는다.
    if (f == null || widget.live != null) return;
    final thumbs = ref.read(filterThumbsProvider);
    final hit = thumbs.cached(slot.lookId!);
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

  /// 저장한 내 효과에 담긴 얼굴 효과.
  FaceEffectDef? get _face => switch (widget.slot.saved?.faceEffect) {
    final id? => ref.read(faceEffectCatalogProvider).byId(id),
    null => null,
  };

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
      child: _DotTouch(
        onTap: widget.onTap,
        hold: widget.hold,
        onLongPress: widget.onLongPress,
        onTouch: widget.onTouch,
        child: AnimatedContainer(
          duration: BcMotion.fast,
          width: selected ? _FilterDot.size + 4 : _FilterDot.size,
          height: selected ? _FilterDot.size + 4 : _FilterDot.size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: original ? p.onCamera : p.camera.withValues(alpha: 0.45),
          ),
          // 테두리는 위에 덧그린다. 바탕 장식에 넣으면 그만큼 사진이 작아져 동그라미 옆이 납작하게 잘린다.
          foregroundDecoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: p.onCamera.withValues(alpha: selected ? 0 : 0.6)),
          ),
          // 사진은 처음부터 둥글게 칠한다. 카메라 위에서는 매 프레임 다시 그려서 자르기가 비싸다.
          clipBehavior: _face == null ? Clip.none : Clip.antiAlias,
          alignment: Alignment.center,
          child: original
              ? null
              : _face != null
              ? FaceFxThumb(effect: _face!, photo: widget.live?.faceFor(widget.slot, widget.layer))
              : image != null
              ? RoundedImage(image: image, radius: _FilterDot.size)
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

/// 동그라미 누르기: 톡 = [onTap], 꾹 = [hold] (가운데) 또는 [onLongPress] (옆 칸 내 효과).
class _DotTouch extends StatelessWidget {
  const new({
    required this.onTap,
    required this.hold,
    required this.child,
    this.onLongPress,
    this.onTouch,
  });

  final VoidCallback? onTouch;

  final VoidCallback? onLongPress;

  final VoidCallback? onTap;
  final ShutterHold? hold;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final hold = this.hold;
    return Listener(
      onPointerDown: onTouch == null ? null : (_) => onTouch!(),
      // 시스템이 손가락을 가져가면(알림창 등) 길게 누르기는 '끝났다'고 알려 주지 않는다 → 여기서 끝낸다.
      onPointerCancel: hold == null ? null : (_) => hold.onEnd(),
      child: RawGestureDetector(
        // 누르는 시간은 손짓 알아채기를 만들 때 정해진다 → 바뀌면 새로 만든다.
        key: ValueKey(hold?.after),
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        gestures: {
          if (onTap != null)
            TapGestureRecognizer: GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
              TapGestureRecognizer.new,
              (r) => r.onTap = onTap,
            ),
          if (hold == null && onLongPress != null)
            LongPressGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
                  LongPressGestureRecognizer.new,
                  (r) => r.onLongPress = onLongPress,
                ),
          if (hold != null)
            LongPressGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
                  () => LongPressGestureRecognizer(duration: hold.after),
                  (r) => r
                    ..onLongPressStart = ((_) => hold.onStart())
                    ..onLongPressMoveUpdate = ((d) => hold.onMove(d.localOffsetFromOrigin))
                    ..onLongPressEnd = ((_) => hold.onEnd()),
                ),
        },
        child: child,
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

/// 구도 도우미가 켜져 있을 때만 [builder] 를 그린다.
class _Guiding extends StatelessWidget {
  const new({required this.live, required this.builder});

  final LiveLook live;
  final Widget Function(ViewGuide guide) builder;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: live,
    builder: (context, _) => switch (live.guide) {
      final g? => builder(g),
      null => const SizedBox.shrink(),
    },
  );
}
