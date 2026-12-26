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
import 'package:beautychange/core/widgets/bc_top_bar.dart';
import 'package:beautychange/core/widgets/keep_words.dart';
import 'package:beautychange/core/widgets/photo_source.dart';
import 'package:beautychange/features/camera/fx/face_fx.dart';
import 'package:beautychange/features/camera/fx/face_smooth.dart';
import 'package:beautychange/features/camera/fx/fx_glasses.dart';
import 'package:beautychange/features/camera/live/live_camera_engine.dart';
import 'package:beautychange/features/camera/live/live_camera_preview.dart';
import 'package:beautychange/features/camera/live/live_eyes.dart';
import 'package:beautychange/features/camera/video/video_look_bake.dart';
import 'package:beautychange/features/camera/video/video_shot.dart';
import 'package:beautychange/features/camera/video/video_stage.dart';
import 'package:beautychange/features/editor/decor_panels.dart';
import 'package:beautychange/features/editor/decor_stage.dart';
import 'package:beautychange/features/editor/editor_tabs.dart';
import 'package:beautychange/features/editor/live/live_decor.dart';
import 'package:beautychange/features/editor/live/open_photo.dart';
import 'package:beautychange/features/editor/param_deck.dart';
import 'package:beautychange/features/editor/photo_choices.dart';
import 'package:beautychange/features/my_effects/my_effect_store.dart';
import 'package:beautychange/features/templates/filter_thumbs.dart';
import 'package:beautychange/features/video/effect_row.dart';
import 'package:beautychange/features/video/face_scan.dart';
import 'package:beautychange/features/video/trim_bar.dart';
import 'package:beautychange/features/video/video_decor.dart';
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

enum _Tab { filter, effect, skin, text, sticker, trim, speed, ratio }

/// 고를 수 있는 빠르기와 비율 (가로 ÷ 세로).
const videoSpeeds = <double>[0.5, 1, 1.5, 2, 3];
const videoRatios = <String, double?>{'original': null, '9:16': 9 / 16, '3:4': 3 / 4, '1:1': 1};

/// 영상에 그릴 수 있는 피부 도구·눈 크기와 그 도구에서 막대로 고치는 값.
const _skinTools = <String, String>{
  'skin.smooth': 'amount',
  'skin.tone': 'brightness',
  'skin.shine': 'amount',
  eyeTool: 'amount',
};

/// 영상에 입힐 수 있는 필터. 반짝이는 얼굴·빛 자리를 장면마다 찾아야 해서 뺀다.
final List<FilterDef> videoFilters = [
  for (final f in FilterShelf.shown)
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
  final Map<String, int> _skin = {};
  FaceEffectDef? _effect;

  /// 이 영상에서 얼굴 찾기 (효과나 눈 크기를 처음 켤 때 시작).
  FaceScan? _scan;
  double _speed = 1;

  final VideoDecor _decor = VideoDecor();
  final ValueNotifier<double> _zoom = ValueNotifier(1);
  final ValueNotifier<bool> _hold = ValueNotifier(false);

  /// 고른 비율 (null = 원본 그대로)과 남길 자리.
  double? _ratio;
  final ValueNotifier<Offset> _at = ValueNotifier(_middle);
  static const _middle = Offset(0.5, 0.5);
  Duration _start = Duration.zero;
  Duration _end = Duration.zero;

  /// 굽는 중이면 0~1.
  double? _progress;

  /// 마지막으로 구운 것 — 저장한 뒤 공유하면 다시 굽지 않는다.
  ({String path, Object key})? _baked;

  /// 저장하는 동안 앱이 뒤로 간 적이 있나. 뒤에서는 그래픽을 못 쓰거나 얼 수 있다.
  bool _wentAway = false;
  late final AppLifecycleListener _life;

  /// dispose 에서도 쓰려고 미리 잡아 둔다 (그때는 ref 를 못 쓴다).
  late final VideoRenderer _renderer;

  @override
  void initState() {
    super.initState();
    _renderer = ref.read(videoRendererProvider);
    _life = AppLifecycleListener(onHide: () => _wentAway = true);
    _decor.addListener(_decorated);
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_pick()));
  }

  @override
  void dispose() {
    _life.dispose();
    if (_progress != null) {
      unawaited(_renderer.cancel().catchError((Object _) {}));
    }
    _close();
    _at.dispose();
    _decor.dispose();
    _zoom.dispose();
    _hold.dispose();
    super.dispose();
  }

  /// 글자·스티커가 바뀌었다. 처음 쓰는 스티커 그림은 다 풀리면 한 번 더 그린다.
  void _decorated() {
    setState(() {});
    unawaited(
      stickerImages.load(_decor.placed).then((fresh) {
        if (fresh && mounted) setState(() {});
      }),
    );
  }

  void _close() {
    final stage = _stage;
    _stage = null;
    stage?.position
      ?..removeListener(_loop)
      ..removeListener(_follow);
    if (stage != null) unawaited(stage.dispose());
    _look?.dispose();
    _look = null;
    _scan?.dispose();
    _scan = null;
    _at.value = _middle;
    for (final path in [?_path, ?_baked?.path]) {
      // 고른 영상의 복사본과 구운 파일. 앨범에 있는 것은 그대로다.
      unawaited(_forget(path));
    }
    _path = null;
    _baked = null;
  }

  /// 고쳤는데 아직 저장도 공유도 안 했나.
  bool get _dirty {
    final stage = _stage;
    if (stage == null) return false;
    final touched =
        _filter != null ||
        _skinned ||
        _effect != null ||
        !_sound ||
        _speed != 1 ||
        _ratio != null ||
        !_decor.isEmpty ||
        _start > Duration.zero ||
        _end != _whole(stage);
    return touched && _kept != _choice;
  }

  /// 지금 고른 값과, 마지막으로 저장·공유한 값.
  Object get _choice => (
    _filter?.id,
    _effect?.id,
    _amount,
    [for (final id in _skinTools.keys) _skin[id] ?? 0].join(','),
    _sound,
    _start,
    _end,
    _speed,
    _ratio,
    _at.value,
    _decor.signature,
  );
  Object? _kept;

  bool get _skinned => _skin.values.any((v) => v != 0);

  /// 막대에 보일 값: 사람이 정한 값 → 얼굴 효과가 같이 켜는 값 → 0 (카메라와 같은 규칙, ADR 0064).
  int _skinValue(String id) => _skin[id] ?? _given(id);

  int _given(String id) => switch ((id, _worn?.recipe)) {
    ('skin.smooth', final r?) => r.skin?.$1 ?? 0,
    (eyeTool, final r?) => r.eyes,
    _ => 0,
  };

  FaceFx? get _worn => switch (_effect) {
    final e? => faceFxOf(e),
    _ => null,
  };

  bool get _needsFaces => _effect != null || _skinValue(eyeTool) > 0;

  /// 얼굴이 필요하면 찾기 시작한다. 구간이 늘면 더 본다.
  void _seek() {
    final stage = _stage;
    if (stage == null || !_needsFaces) return;
    (_scan ??= FaceScan(
      path: _path!,
      length: stage.length,
      scanner: ref.read(videoScannerProvider),
      finder: ref.read(videoFaceFinderProvider)(),
    )..addListener(_found)).want(_start, _end);
  }

  void _found() {
    if (!mounted) return;
    _follow();
    setState(() {});
  }

  /// 지금 장면의 얼굴 자리를 화면에 (자른 칸 0~1 로).
  void _follow() {
    final stage = _stage;
    final scan = _scan;
    final look = _look;
    if (stage == null || scan == null || look == null || !_needsFaces) return;
    final to = _toCell(stage);
    look.faces.value = [
      for (final f in scan.track.facesAt(stage.position.value, stage.length)) mapFace(f, to),
    ];
  }

  /// 원본 0~1 → 저장될 칸 0~1.
  Offset Function(Offset p) _toCell(VideoStage stage) {
    final c = _shot().cropOf(stage.size);
    return (p) => Offset((p.dx - c.left) / c.width, (p.dy - c.top) / c.height);
  }

  /// 카메라에서 직접 만들어 저장한 효과. 앱에 든 효과를 그대로 저장한 것은 아래 묶음에 이미 있어 뺀다.
  List<(String, FaceEffectDef)> _mine() {
    final catalog = ref.watch(faceEffectCatalogProvider);
    final seen = <String>{};
    return [
      for (final s in ref.watch(myEffectsProvider).value ?? const <SavedLook>[])
        if (s.faceEffect case final id?)
          if (catalog.byId(id) case final e? when e.mix != null && seen.add(id)) (s.name, e),
    ];
  }

  Future<void> _setEffect(FaceEffectDef? effect) async {
    if (effect?.isGlasses ?? false) await FxLight.load();
    if (!mounted) return;
    _changed(() {
      _raw = false;
      _effect = effect;
    });
  }

  /// 고를 수 있는 가장 긴 구간 (원본 시각). 저장되는 길이가 [VideoPage.longest] 를 넘지 않는 만큼.
  Duration get _most => VideoPage.longest * _speed;
  Duration _whole(VideoStage stage) => stage.length < _most ? stage.length : _most;

  /// 저장될 비율 (가로 ÷ 세로).
  double _shape(VideoStage stage) => _ratio ?? stage.size.aspectRatio;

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
    // 다른 영상을 고르면 길이·빠르기·비율은 처음부터 (필터와 피부는 그대로 이어 쓴다).
    _speed = 1;
    _ratio = null;
    _start = Duration.zero;
    _end = _whole(stage);
    _decor.reshape(_shape(stage));
    _look = _replay(stage);
    // 효과는 그대로 이어 쓰니 새 영상에서도 얼굴을 찾는다.
    _seek();
    stage.position
      ..addListener(_loop)
      ..addListener(_follow);
    setState(() => _playing = true);
    await stage.play();
  }

  /// 저장될 칸에 영상을 꽉 채워 틀고, 그 위에 필터를 그린다 — 자른 뒤의 모습이 곧 저장되는 모습이다.
  LiveLook _replay(VideoStage stage) => LiveLook.replay(
    _shot(),
    () => ClipRect(
      child: ValueListenableBuilder(
        valueListenable: _at,
        builder: (_, at, _) => FittedBox(
          fit: BoxFit.cover,
          alignment: Alignment(at.dx * 2 - 1, at.dy * 2 - 1),
          child: SizedBox.fromSize(size: stage.size, child: stage.view()),
        ),
      ),
    ),
  );

  void _setSpeed(double speed) {
    final stage = _stage;
    if (stage == null || speed == _speed) return;
    // 안 잘랐으면 늘 고를 수 있는 만큼 다. 잘라 두었으면 그 자리를 지킨다 (너무 길어질 때만 뒤를 줄인다).
    final untouched = _start == Duration.zero && _end == _whole(stage);
    setState(() {
      _speed = speed;
      if (untouched) {
        _end = _whole(stage);
      } else if (_end - _start > _most) {
        _end = _start + _most;
      }
    });
    unawaited(stage.setSpeed(speed));
    _seek();
  }

  void _setRatio(double? ratio) {
    final stage = _stage;
    if (stage == null || ratio == _ratio) return;
    final old = _look;
    setState(() {
      _ratio = ratio;
      _at.value = _middle;
      _look = _replay(stage);
    });
    _follow();
    _decor.reshape(_shape(stage));
    WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
  }

  /// 손으로 밀어 남길 자리를 맞춘다. [size] = 화면에 보이는 칸.
  void _pan(Offset delta, Size size) {
    final stage = _stage;
    if (stage == null) return;
    final k = math.max(size.width / stage.size.width, size.height / stage.size.height);
    final spare = Offset(stage.size.width * k - size.width, stage.size.height * k - size.height);
    double next(double at, double by, double room) =>
        room < 1 ? at : (at - by / room).clamp(0.0, 1.0);
    _at.value = Offset(
      next(_at.value.dx, delta.dx, spare.dx),
      next(_at.value.dy, delta.dy, spare.dy),
    );
    _follow();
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

  /// 지금 고른 모양. [withPro] 끔 = PRO 효과를 빼고 저장, [original] = 비교하는 동안 아무것도 안 입힘.
  /// [track] = 저장할 때 얼굴 자리 (자른 칸 0~1).
  VideoShot _shot({bool withPro = true, bool original = false, OverlayTrack? track}) {
    final stage = _stage!;
    final shape = _shape(stage);
    final f = original ? null : _filter;
    final e = original || (!withPro && _effect?.tier == ToolTier.pro) ? null : _effect;
    return VideoShot(
      path: _path!,
      lens: CameraLens.rear,
      flip: false,
      frame: Size(1000 * shape, 1000),
      aspectRatio: shape,
      cropAt: _at.value,
      layer: FilterLayer.of(f, CameraLens.rear, _amount),
      beauty: [
        if (!original)
          for (final MapEntry(key: id, value: param) in _skinTools.entries)
            if (_skinValue(id) != 0) _stepOf(id, param),
      ],
      track: track ?? OverlayTrack(),
      takenAt: DateTime.now(),
      hasSound: true,
      filterId: f?.id,
      faceEffect: e,
      faceFx: e == null ? null : faceFxOf(e),
      maxLongEdge: VideoPage.longEdge,
    );
  }

  RenderStep _stepOf(String id, String param) {
    final texture = id == 'skin.smooth' && _skin[id] == null ? _worn?.recipe.skin?.$2 : null;
    final params = <String, Object>{param: _skinValue(id), 'texture': ?texture};
    return RenderStep(
      tool: ToolRegistry.builtIn[id]!,
      op: EditOp(id: 'video.$id', type: id, params: params, createdAt: DateTime.utc(2026)),
      params: params,
    );
  }

  void _changed(VoidCallback change) {
    setState(change);
    _look?.show(_shot());
    _seek();
    _follow();
  }

  void _toggle() {
    final stage = _stage;
    if (stage == null || _progress != null) return;
    setState(() => _playing = !_playing);
    unawaited(_playing ? stage.play() : stage.pause());
  }

  /// 저장 막대에서 얼굴 찾기가 차지하는 몫.
  static const _scanShare = 0.3;

  /// [그만두기]를 누르면 끝난다. 굽기가 시작되기 전(얼굴 찾기·준비)에는 이것만 보고 멈춘다.
  Completer<void>? _stopped;

  void _cancelSave() {
    if (_stopped case final c? when !c.isCompleted) c.complete();
    unawaited(_renderer.cancel().catchError((Object _) {}));
  }

  void _checkStopped() {
    if (_stopped!.isCompleted) throw const EngineException(EngineErrorCode.cancelled);
  }

  /// 얼굴을 마저 찾는다. 찾다 멈췄으면 한 번 더 해 보고, 그래도 안 되면 이대로 저장할지 묻는다.
  Future<void> _finishScan(FaceScan scan) async {
    await Future.any([scan.settled(), _stopped!.future]);
    _checkStopped();
    if (!scan.failed || !mounted) return;
    await untilOnScreen();
    scan.again();
    await Future.any([scan.settled(), _stopped!.future]);
    _checkStopped();
    if (!scan.failed || !mounted) return;
    final l = AppLocalizations.of(context);
    final back = await showBcSheet(
      context,
      title: l.videoEditPartTitle,
      body: l.videoEditPartBody,
      primary: l.commonCancel,
      secondary: l.videoEditPartButton,
    );
    if (back != false) throw const EngineException(EngineErrorCode.cancelled);
  }

  /// 굽는다. 그사이 앱이 뒤로 갔다가 실패했으면 돌아온 뒤 처음부터 한 번 더.
  Future<VideoFile> _bake(VideoRenderJob job, void Function(double value) onProgress) async {
    for (var last = false; ; last = true) {
      _checkStopped();
      try {
        return await _renderer.render(job, onProgress: onProgress);
      } on EngineException {
        if (last || !_wentAway || _stopped!.isCompleted || !mounted) {
          unawaited(_forget(job.outPath));
          rethrow;
        }
      }
      await untilOnScreen();
      await _forget(job.outPath); // 굽다 만 것이 남아 있으면 같은 자리에 못 쓴다.
      onProgress(0);
    }
  }

  static Future<void> _forget(String path) =>
      File(path).delete().then((_) {}, onError: (Object _) {});

  Future<void> _save({required bool share, bool withoutPro = false}) async {
    final stage = _stage;
    if (stage == null || _progress != null) return;
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    void toast(String text) => messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));

    final to = _toCell(stage);
    var shot = _shot(withPro: !withoutPro);
    final plan = capturePlan(shot.layer, beauty: shot.beauty);
    final rights = ref.read(entitlementsProvider);
    final decision = ref.read(paywallGateProvider).export(plan, rights);
    if (!decision.allowed || (shot.faceEffect?.tier == ToolTier.pro && !rights.isPro)) {
      final without = await showBcSheet(
        context,
        title: l.videoEditProTitle,
        body: l.videoEditProBody,
        primary: l.videoEditWithoutPro,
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
          seconds: ((_end - _start) * (1 / _speed)).inSeconds,
          waitMs: watch.elapsedMilliseconds,
          trimmed: trimmed,
          speed: (_speed * 100).round(),
          ratio: videoRatios.keys.firstWhere((k) => videoRatios[k] == _ratio),
          decor: _decor.placed.length,
          filterId: shot.filterId ?? 'original',
          // 만든 효과의 id 는 내용 전체라 이름표만 남긴다.
          effectId: switch (shot.faceEffect) {
            null => 'none',
            final e when e.mix != null => 'mine',
            final e => e.id,
          },
          ending: ending,
        );
    _raw = false;
    _look?.show(_shot());
    // 재생과 굽기가 같이 돌면 둘 다 느려지고 뜨겁다.
    unawaited(stage.pause());
    setState(() => _progress = 0);
    _stopped = Completer<void>();
    _wentAway = false;
    try {
      final key = (
        plan.hash,
        shot.faceEffect?.id,
        _start,
        _end,
        _sound,
        _speed,
        _ratio,
        _at.value,
        _decor.signature,
        decision.watermark,
      );
      var path = _baked?.key == key ? _baked!.path : null;
      if (path == null) {
        // 얼굴을 아직 찾는 중이면 마저 찾고 굽는다 (앞 30%).
        final scan = _needsFaces ? _scan : null;
        if (scan != null) {
          void step() {
            if (mounted && _progress != null) {
              setState(() => _progress = scan.progress * _scanShare);
            }
          }

          scan.addListener(step);
          try {
            await _finishScan(scan);
          } finally {
            if (mounted) scan.removeListener(step);
          }
          if (!mounted) return;
          shot = _shot(withPro: !withoutPro, track: scan.track.moved(to));
        }
        final from = scan == null ? 0.0 : _scanShare;
        final dirs = await ref.read(appDirsProvider.future);
        final out =
            '${(await dirs.exports).path}/video_${DateTime.now().microsecondsSinceEpoch}.mp4';
        final job = await videoJobOf(
          shot,
          file: stage.size,
          length: stage.length,
          outPath: out,
          sound: _sound,
          watermark: decision.watermark,
          start: _start,
          end: trimmed ? _end : null,
          maxFps: VideoPage.fps,
          speed: _speed,
          decor: _decor.placed,
        );
        final made = await _bake(job, (v) {
          if (mounted && _progress != null) setState(() => _progress = from + v * (1 - from));
        });
        path = made.path;
        if (!mounted) return;
        // 앞서 구운 것은 이제 안 쓴다 (고칠 때마다 수십 MB 씩 쌓이지 않게).
        if (_baked case final old?) unawaited(_forget(old.path));
        _baked = (path: path, key: key);
      }
      if (share) {
        log(EvEnding.shared);
        try {
          await ref.read(sharerProvider).share(path, mime: 'video/mp4');
          _kept = _choice;
        } on Object {
          toast(l.aiShareFailedToast);
        }
      } else {
        await ref.read(mediaLibraryProvider).save(path, album: l.appName);
        _kept = _choice;
        log(EvEnding.saved);
        unawaited(HapticFeedback.mediumImpact());
        toast(l.captureSavedToast);
      }
    } on Object catch (e) {
      if (!mounted) return; // 화면이 사라지며 그만둔 것.
      // 엔진이 아닌 까닭(준비하다 파일을 못 읽음 등)도 말없이 끝내지 않는다.
      final stopped = e is EngineException && e.code == EngineErrorCode.cancelled;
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
        appBar: BcTopBar(
          close: true,
          closeKey: const ValueKey('video.close'),
          closeTooltip: l.commonClose,
          onClose: busy ? null : () => unawaited(_askLeave()),
          title: l.videoEditTitle,
          fade: false,
          actions: [
            if (stage != null) ...[
              IconButton(
                key: const ValueKey('video.share'),
                tooltip: l.captureReviewShare,
                onPressed: busy ? null : () => unawaited(_save(share: true)),
                icon: const Icon(Icons.ios_share),
              ),
              BcSaveButton(
                key: const ValueKey('video.save'),
                label: l.commonSave,
                onPressed: busy ? null : () => unawaited(_save(share: false)),
              ),
            ],
          ],
        ),
        // 글 쓰는 동안 뒤의 영상이 줄었다 늘었다 하지 않게.
        resizeToAvoidBottomInset: false,
        body: SafeArea(
          top: false,
          bottom: stage == null,
          child: stage == null
              ? _Waiting(failed: _failed, onPick: () => unawaited(_pick()))
              : _screen(context, stage),
        ),
        // 조절판을 아래 막대 자리에 둔다: 저장 알림이 탭을 덮지 않고 그 위에 뜬다.
        bottomNavigationBar: stage == null
            ? null
            : SafeArea(top: false, child: busy ? _saving(context) : _panel(context, stage)),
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
          aspectRatio: _shape(stage),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(BcRadius.lg),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Semantics(
                  button: true,
                  label: _playing ? l.videoEditPause : l.videoEditPlay,
                  child: LayoutBuilder(
                    builder: (context, box) => GestureDetector(
                      key: const ValueKey('video.screen'),
                      onTap: () {
                        // 다른 탭에서 글자를 눌렀으면 그 글자를 고치러 간다 (재생은 그대로).
                        if (!_touched) _toggle();
                        _touched = false;
                      },
                      onTapCancel: () => _touched = false,
                      onPanUpdate: _ratio == null ? null : (d) => _pan(d.delta, box.biggest),
                      onPanEnd: _ratio == null ? null : (_) => setState(() {}),
                      child: LiveCameraPreview(key: ValueKey(_ratio), look: _look!),
                    ),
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
                if (!_raw) ...[
                  IgnorePointer(
                    child: CustomPaint(painter: VideoDecorPainter(_decor, stickerImages)),
                  ),
                  if (_progress == null && (_decor.tool != null || !_decor.isEmpty)) _stageOf(),
                ],
                // 위에 둔다: 아래는 자막과 저장 알림 자리. 글자를 만지는 동안은 손잡이와 안 겹치게 비킨다.
                if (_decor.pickedLayer == null)
                  Positioned(
                    right: BcSpace.xs,
                    top: BcSpace.xs,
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
                        if (_filter != null || _effect != null || _skinned)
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

  bool _touched = false;

  /// 글자·스티커를 손으로 옮기고 키우는 겹.
  Widget _stageOf() => LayoutBuilder(
    builder: (context, box) => DecorStage(
      space: _decor.spaceIn(box.biggest),
      layers: _decor.placed,
      edit: DecorEdit(
        tool: _decor.tool,
        picked: _decor.pickedNumber,
        zoom: _zoom,
        hold: _hold,
        onSpace: (_) {},
        onPick: (tool, n) {
          if (_decor.tool == null) _touched = true;
          _openTab(tool == textTool ? _Tab.text : _Tab.sticker);
          _decor.pickNumber(n);
        },
        onChange: _decor.changeLayer,
        onDelete: _decor.deleteLayer,
        onDuplicate: () => addDecor(context, _decor, _decor.duplicateLayer),
        onCorner: () => _decor.tool == textTool
            ? unawaited(writeText(context, _decor, again: true))
            : _decor.flipLayer(),
        onBlank: _toggle,
      ),
    ),
  );

  void _openTab(_Tab tab) {
    setState(() {
      _tab = tab;
      if (tab == _Tab.text || tab == _Tab.sticker) _raw = false;
    });
    _look?.show(_shot(original: _raw));
    _decor.open(switch (tab) {
      _Tab.text => textTool,
      _Tab.sticker => stickerTool,
      _ => null,
    });
  }

  Widget _saving(BuildContext context) {
    final l = AppLocalizations.of(context);
    final value = _progress!;
    return Padding(
      padding: const EdgeInsets.all(BcSpace.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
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
            onPressed: _cancelSave,
            child: Text(l.videoCancel),
          ),
        ],
      ),
    );
  }

  /// 스티커 판의 높이 (보통 글자 크기에서).
  static const double _panelHeight = 212;

  Widget _panel(BuildContext context, VideoStage stage) {
    final l = AppLocalizations.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // 탭을 옮기거나 필터를 골라도 영상 크기가 출렁이지 않게 가장 높은 칸(필터·스티커) 높이를 늘 지킨다.
        Stack(
          key: const ValueKey('video.panel'),
          alignment: Alignment.center,
          children: [
            const SizedBox(height: _panelHeight),
            _stay(
              _Tab.filter,
              Column(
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
            // 칸 그림과 넘긴 자리를 지키려고 다른 탭에서도 살려 둔다.
            _stay(
              _Tab.effect,
              EffectRow(
                selected: _effect,
                scan: _scan,
                mine: _mine(),
                onSelect: (e) => unawaited(_setEffect(e)),
              ),
            ),
            if (_tab == _Tab.skin)
              SliderDeck(
                key: const ValueKey('video.slider.skin'),
                items: [
                  for (final MapEntry(key: id, value: name) in _skinTools.entries)
                    _skinItem(l, ToolRegistry.builtIn[id]!, name),
                ],
                onChanged: (id, v) => _changed(() {
                  _raw = false;
                  _skin[id] = v;
                }),
              ),
            if (_tab == _Tab.text) _pad(TextPanel(c: _decor)),
            if (_tab == _Tab.sticker) _pad(StickerPanel(c: _decor, cell: BcSize.touchTarget)),
            if (_tab == _Tab.trim)
              TrimBar(
                length: stage.length,
                start: _start,
                end: _end,
                longest: _most,
                speed: _speed,
                position: stage.position,
                onChanged: (start, end, {required moving}) {
                  final at = start != _start ? start : end;
                  setState(() {
                    _dragging = moving;
                    _start = start;
                    _end = end;
                  });
                  if (!moving) _seek();
                  // 미는 동안 그 장면을 보여 주고, 놓으면 처음부터 튼다.
                  unawaited(stage.seek(moving ? at : start));
                },
              ),
            if (_tab == _Tab.speed)
              _Choices(
                keyPrefix: 'video.speed',
                note: l.videoEditSpeedHint,
                items: [
                  for (final s in videoSpeeds)
                    ('$s', s == 1 ? l.videoEditSpeedNormal : l.videoEditSpeedValue(_plain(s))),
                ],
                selected: '$_speed',
                onSelect: (id) => _setSpeed(double.parse(id)),
              ),
            if (_tab == _Tab.ratio)
              _Choices(
                keyPrefix: 'video.ratio',
                note: _ratio == null ? l.videoEditRatioNote : l.videoEditRatioHint,
                items: [
                  for (final id in videoRatios.keys)
                    (id, id == 'original' ? l.videoEditRatioOriginal : id),
                ],
                selected: videoRatios.keys.firstWhere((k) => videoRatios[k] == _ratio),
                onSelect: (id) => _setRatio(videoRatios[id]),
              ),
          ],
        ),
        EditorTabs(
          keyPrefix: 'video.tab',
          labels: [
            (_Tab.filter.name, l.videoEditTabFilter),
            (_Tab.effect.name, l.videoEditTabEffect),
            (_Tab.skin.name, l.videoEditTabSkin),
            (_Tab.text.name, l.videoEditTabText),
            (_Tab.sticker.name, l.videoEditTabSticker),
            (_Tab.trim.name, l.videoEditTabTrim),
            (_Tab.speed.name, l.videoEditTabSpeed),
            (_Tab.ratio.name, l.videoEditTabRatio),
          ],
          selected: _tab.name,
          onSelect: (id) => _openTab(_Tab.values.byName(id)),
        ),
        const SizedBox(height: BcSpace.sm),
      ],
    );
  }

  /// 다른 탭에 있어도 살아 있는 칸. 안 보일 때는 손가락도 안 받는다 — 안 그러면 빈 곳을 눌렀는데 숨은 필터가 눌린다.
  Widget _stay(_Tab tab, Widget child) => IgnorePointer(
    ignoring: _tab != tab,
    child: Visibility.maintain(visible: _tab == tab, child: child),
  );

  static Widget _pad(Widget child) => Padding(
    padding: const EdgeInsets.only(left: BcSpace.lg),
    child: child,
  );

  DeckItem _skinItem(AppLocalizations l, ToolDef tool, String name) {
    final p = tool.params.firstWhere((p) => p.name == name);
    return DeckItem(
      id: tool.id,
      label: toolLabel(l, tool.id),
      toolId: tool.id,
      min: p.min!,
      max: p.max!,
      defaultValue: _given(tool.id),
      value: _skinValue(tool.id),
    );
  }

  /// 0.5 · 1.5 · 2 (뒤에 붙는 .0 없이).
  static String _plain(double v) => v == v.roundToDouble() ? '${v.round()}' : '$v';

  Widget _slider(String id, String label, int value, int usual, void Function(int v) set) =>
      SliderDeck(
        key: ValueKey('video.slider.$id'),
        items: [
          DeckItem(id: id, label: label, min: 0, max: 100, defaultValue: usual, value: value),
        ],
        onChanged: (_, v) => _changed(() => set(v)),
      );
}

/// 몇 개 중 하나 고르기 + 아래 한 줄 안내.
class _Choices extends StatelessWidget {
  const new({
    required this.keyPrefix,
    required this.note,
    required this.items,
    required this.selected,
    required this.onSelect,
  });

  final String keyPrefix;
  final String note;
  final List<(String, String)> items;
  final String selected;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    spacing: BcSpace.md,
    children: [
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg),
        child: Row(
          spacing: BcSpace.sm,
          children: [
            for (final (id, label) in items)
              ChoiceChip(
                key: ValueKey('$keyPrefix.$id'),
                label: Text(label),
                selected: id == selected,
                onSelected: (_) => onSelect(id),
              ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg),
        child: Text(
          keepWords(note),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    ],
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
