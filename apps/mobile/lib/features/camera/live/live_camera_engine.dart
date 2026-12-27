import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/features/camera/fx/face_drift.dart';
import 'package:beautychange/features/camera/fx/face_fx.dart';
import 'package:beautychange/features/camera/fx/face_smooth.dart';
import 'package:beautychange/features/camera/fx/fx_glasses.dart';
import 'package:beautychange/features/camera/guide/view_guide.dart';
import 'package:beautychange/features/camera/guide/view_net.dart';
import 'package:beautychange/features/camera/live/camera_frame.dart';
import 'package:beautychange/features/camera/live/camera_source.dart';
import 'package:beautychange/features/camera/live/frame_faces.dart';
import 'package:beautychange/features/camera/live/live_eyes.dart';
import 'package:beautychange/features/camera/live/live_report.dart';
import 'package:beautychange/features/camera/video/loop_shot.dart';
import 'package:beautychange/features/camera/video/video_shot.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_effects.dart';
import 'package:beautychange/features/editor/live/live_makeup.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:beautychange/features/editor/live/live_stamp.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show Canvas, Size;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show Widget;
import 'package:image/image.dart' as img;

/// 바로 세운 가운데 정사각형 RGBA (`side`×`side`), 몇 번째인지, 어느 렌즈인지 (셀카면 전면용 색표).
///
/// `face` = 그 그림에서 가장 큰 얼굴 (0~1). 저장한 효과를 내 얼굴에 씌워 보여 줄 때 쓴다.
typedef LiveThumbFrame = ({Uint8List rgba, int side, int gen, CameraLens lens, FaceGeometry? face});

/// 실시간 카메라 엔진이 화면에 넘기는 것. 네이티브 엔진이면 [liveLook] 이 null (텍스처를 그대로 쓴다).
abstract interface class LiveCameraView {
  LiveLook? get liveLook;

  /// 껐다 켜지 않고 저장 비율만 바꾼다 (실시간 엔진은 같은 해상도로 받고 찍을 때 자른다).
  /// 그렇게 못 하는 엔진이면 false → 부르는 쪽이 카메라를 다시 연다.
  bool setAspectRatio(double ratio);

  /// 껐다 켜지 않고 찍는 방식만 바꾼다 (true = 소리 없이 장면 저장, false = 기기 사진). 못 하면 false.
  bool setSilent({required bool silent});

  /// 곧 찍는다 (셔터에 손이 닿았다). 쉬고 있던 프레임을 미리 받아 둔다 — 손을 뗄 때 기다리지 않게.
  void readyToShoot();

  /// 미리보기가 다른 화면에 가렸다(찍은 사진 확인). 카메라는 켜 두고 프레임 받기와 얼굴 찾기만 쉰다.
  void setCovered({required bool covered});

  /// 마지막으로 찍은 사진에 실제로 그려 넣은 얼굴 효과. 얼굴이 없어 못 그렸으면 null.
  FaceEffectDef? get drawnFaceEffect;
}

/// 왔다갔다(앞으로 갔다 되돌아오는 짧은 영상)를 찍을 수 있는 엔진.
abstract interface class LoopCameraEngine {
  bool get canLoop;

  /// 지금부터 [most] 까지 (또는 [endLoop] 를 부를 때까지) 모아 왔다갔다 하는 영상으로 (ADR 0063).
  /// [onTaken] = 다 모았다 (이제 묶기만 남음).
  Future<VideoShot> takeLoop({Duration most = loopTake, void Function()? onTaken});

  /// 그만 모은다 (셔터에서 손을 뗐다). 너무 일찍이면 영상이 될 만큼만 채우고 끝낸다.
  void endLoop();
}

/// 동영상을 찍을 수 있는 카메라 엔진 (ADR 0048). 네이티브 카메라 엔진이면 아직 없다.
abstract interface class VideoCameraEngine {
  bool get canRecord;

  /// 찍기 시작. 이미 찍는 중이거나 카메라가 꺼져 있으면 `busy`.
  Future<void> startVideo();

  /// 그만 찍고 찍은 것을 돌려준다. 시작이 아직 안 끝났으면 끝나길 기다렸다 멈춘다.
  Future<VideoShot> stopVideo();
}

/// 지금 미리보기에 그릴 모양 (필터 두 장·경계·효과). 필터를 바꾸면 알린다.
class LiveLook extends ChangeNotifier {
  new();

  /// 찍은 동영상을 다시 볼 때: [player] 화면 위에 찍을 때와 같은 필터·효과를 그린다 (굽기 전에 바로 보여 준다).
  /// 얼굴·반짝이 자리는 부르는 쪽이 재생 시각에 맞춰 [faces]·[sparkles] 에 넣는다.
  factory replay(VideoShot shot, Widget Function() player) {
    final recipe = LiveRecipe.from(capturePlan(shot.layer, beauty: shot.beauty));
    return LiveLook()
      .._preview = player
      .._info = CameraSourceInfo(
        lens: shot.lens,
        width: shot.frame.width.round(),
        height: shot.frame.height.round(),
      )
      .._left = shot.layer
      .._effects = recipe.effects
      .._stamp = recipe.stamp
      .._skin = recipe.skin
      .._eyes = recipe.reshape[eyeTool]
      .._faceEffect = shot.faceEffect
      .._faceFx = shot.faceFx;
  }

  /// 앨범 영상 보정에서 필터·피부·얼굴 효과를 바꿨을 때.
  void show(VideoShot shot) {
    final recipe = LiveRecipe.from(capturePlan(shot.layer, beauty: shot.beauty));
    _skin = recipe.skin;
    _eyes = recipe.reshape[eyeTool];
    _faceEffect = shot.faceEffect;
    _faceFx = shot.faceFx;
    _setFilter(shot.layer, null, 1, recipe.effects, recipe.stamp);
  }

  /// 원본 보기를 누르는 동안 필터·효과를 걷는다 (다시 보기 화면).
  void showOriginal(VideoShot shot, {required bool original}) {
    final layer = original ? FilterLayer.original : shot.layer;
    final recipe = LiveRecipe.from(capturePlan(layer, beauty: shot.beauty));
    _setFilter(layer, null, 1, recipe.effects, recipe.stamp);
  }

  Widget Function()? _preview;
  CameraSourceInfo? _info;
  FilterLayer _left = FilterLayer.original;
  FilterLayer? _right;
  double _split = 1;
  Effects _effects = noEffects;

  /// 반짝이 자리 (바로 세운 프레임 0~1). 프레임을 볼 때마다 바뀐다 — 필터와 따로 알려 효과 칸만 다시 그린다.
  final ValueNotifier<List<SparklePoint>> sparkles = ValueNotifier(const []);

  /// 필터 띠 동그라미용 작은 정사각형 프레임 (엔진 `thumbEvery` 마다, 렌즈를 바꾸면 바로).
  final ValueNotifier<LiveThumbFrame?> thumb = ValueNotifier(null);

  /// 지금 프레임 한 장을 [side] 정사각으로 (고르는 판을 열 때 한 번). 아직 프레임이 없으면 null.
  LiveThumbFrame? still({int side = 330}) => _still?.call(side);
  LiveThumbFrame? Function(int side)? _still;

  /// 구도 도우미 (ADR 0067). 켰고 카메라가 열려 있을 때만 있다.
  ViewGuide? get guide => _guide;
  ViewGuide? _guide;
  ViewGuide Function()? _makeGuide;
  bool _guiding = false;

  /// 이 엔진이 구도를 골라 줄 수 있나 (단추를 보일지).
  bool get canGuide => _makeGuide != null;

  void setGuide({required bool on}) {
    if (_guiding == on) return;
    _guiding = on;
    _syncGuide();
  }

  void _syncGuide() {
    final want = _guiding && _preview != null && _makeGuide != null;
    if (want == (_guide != null)) return;
    final old = _guide;
    _guide = want ? _makeGuide!() : null;
    notifyListeners();
    // 화면이 옛것을 놓은 다음에 치운다.
    if (old != null) scheduleMicrotask(() => unawaited(old.close()));
  }

  Skin _skin = noSkin;

  /// 카메라 피부 보정 (매끈·결·톤, 편집기와 같은 값). 미리보기 셰이더가 그리고 찍을 때 같은 계획을 저장기에 넘긴다.
  Skin get skin => _skin;

  double _eyes = 0;

  /// 눈 크기 0~1 (ADR 0064). 켜져 있으면 [faces] 의 눈마다 셰이더가 키운다.
  double get eyes => _eyes;

  void _setBeauty(LiveRecipe recipe) {
    final eyes = recipe.reshape[eyeTool];
    if (recipe.skin == _skin && eyes == _eyes) return;
    _skin = recipe.skin;
    _eyes = eyes;
    if (!followsFaces) faces.value = const [];
    notifyListeners();
  }

  /// 얼굴을 쉬지 않고 따라가야 하나 (효과나 눈 크기).
  bool get followsFaces => _faceEffect != null || _eyes > 0;

  /// 얼굴 효과를 붙이고 눈을 키울 얼굴 (바로 선 프레임 0~1, 흔들림을 줄인 것). [followsFaces] 일 때만 채운다.
  final ValueNotifier<List<FaceGeometry>> faces = ValueNotifier(const []);

  /// [i] 번째 얼굴을 지금 그릴 때 더 옮길 만큼 (찾는 동안 움직인 몫, [FaceDrift]).
  Offset faceShift(int i) => _drift.shiftOf(i, _now());
  final FaceDrift _drift = FaceDrift();
  DateTime Function() _now = DateTime.now;

  /// 엔진이 얼굴을 찾을 수 있나 (얼굴 효과 버튼을 보일지).
  bool canDrawFaces = false;

  FaceEffectDef? _faceEffect;
  FaceFx? _faceFx;

  /// 지금 얼굴 효과와 그릴 값 (ADR 0062). 없으면 null.
  FaceEffectDef? get faceEffect => _faceEffect;
  FaceFx? get faceFx => _faceFx;

  /// 지금 발열 단계 0~3. 뜨거우면 미리보기만 반짝임 박자를 늦추고 알갱이를 줄인다 (찍은 결과는 그대로).
  int get heat => _heat;
  int _heat = 0;

  void _setHeat(int level) {
    if (level == _heat) return;
    _heat = level;
    notifyListeners();
  }

  void _setFaceEffect(FaceEffectDef? effect, int? glitter) {
    _faceEffect = effect;
    _faceFx = effect == null ? null : faceFxOf(effect, glitter: glitter);
    if (!followsFaces) faces.value = const [];
    notifyListeners();
  }

  /// 필터 띠를 손으로 미는 중 ([split] 이 1 보다 작을 때도 넘기는 중이다).
  bool get moving => _moving || _split < 1;
  bool _moving = false;
  void setMoving({required bool on}) {
    if (_moving == on) return;
    _moving = on;
    notifyListeners();
  }

  /// 카메라 화면(다시 보기면 재생 화면) 위젯. 없으면 아직 안 열렸다.
  Widget Function()? get preview => _preview;
  CameraSourceInfo? get info => _info;
  FilterLayer get left => _left;
  FilterLayer? get right => _right;
  double get split => _split;
  Effects get effects => _effects;

  void _attach(CameraSource? source, CameraSourceInfo? info) {
    _preview = source?.preview;
    _info = info;
    notifyListeners();
    _syncGuide();
  }

  /// 카메라 묶음의 날짜 도장 (없으면 null).
  Stamp? get stamp => _stamp;
  Stamp? _stamp;

  void _setFilter(
    FilterLayer left,
    FilterLayer? right,
    double split,
    Effects effects,
    Stamp? stamp,
  ) {
    _stamp = stamp;
    _left = left;
    _right = right;
    _split = split;
    _effects = effects;
    notifyListeners();
  }

  @override
  void dispose() {
    sparkles.dispose();
    thumb.dispose();
    faces.dispose();
    unawaited(_guide?.close());
    super.dispose();
  }
}

/// 필터 한 장의 효과 단계 값 (filters.yaml effects × 강도, 편집기와 같은 식). 필터 없으면 효과 없음.
Effects effectsOfLayer(FilterLayer layer) {
  final id = filterIdOfAsset(layer.lutAsset);
  if (id == null) return noEffects;
  if (layer.ops.isNotEmpty) return LiveRecipe.from(capturePlan(layer)).effects;
  return LiveRecipe.effectsForFilter(id, layer.intensity / 100);
}

/// LUT 자산 경로 → 필터 id (전면 전용 LUT 도 그 필터로).
String? filterIdOfAsset(String? asset) {
  if (asset == null) return null;
  for (final f in FilterShelf.all) {
    if (f.lutAsset(CameraLens.rear) == asset || f.lutAsset(CameraLens.front) == asset) return f.id;
  }
  return null;
}

/// 새로 찾은 반짝이 자리를 앞 자리와 이어 준다: 가까운(긴 변 [gap] 비율 안) 앞 점은 반쯤 따라가고,
/// 짝 없는 새 점만 새로 생긴다. 프레임마다 반짝이가 튀어 다니지 않게.
List<SparklePoint> trackSparkles(
  List<SparklePoint> prev,
  List<SparklePoint> next, {
  double gap = 0.06,
  double follow = 0.5,
}) {
  final used = List<bool>.filled(prev.length, false);
  final out = <SparklePoint>[];
  for (final n in next) {
    var best = -1;
    var bestD = gap * gap;
    for (var i = 0; i < prev.length; i++) {
      if (used[i]) continue;
      final dx = prev[i].x - n.x;
      final dy = prev[i].y - n.y;
      final d = dx * dx + dy * dy;
      if (d < bestD) {
        bestD = d;
        best = i;
      }
    }
    if (best < 0) {
      out.add(n);
      continue;
    }
    used[best] = true;
    final p = prev[best];
    out.add((
      x: p.x + (n.x - p.x) * follow,
      y: p.y + (n.y - p.y) * follow,
      strength: p.strength + (n.strength - p.strength) * follow,
    ));
  }
  return out.take(maxSparkles).toList();
}

/// 네이티브 카메라 엔진이 아직 없는 빌드에서 쓰는 카메라 (ADR 0023).
///
/// - 미리보기: 공식 camera 플러그인 화면 위에 필터 셰이더(live_camera.frag)와 효과 칸을 Flutter 가 그린다.
/// - 반짝이: 프레임을 [analyzeEvery] 마다 작게 보고 밝은 점·얼굴 둘레를 찾는다 (편집기와 같은 고르기).
/// - 찍기: 셔터음 없이 마지막 프레임을 저장해 편집기 저장기(DartExporter)로 같은 필터·효과를 입힌다.
///   고화질 촬영을 켰을 때만 기기 사진 찍기 (셔터음이 날 수 있다 — 설정 화면이 알린다).
/// - 피부 보정(매끈·톤)은 미리보기 셰이더가 그리고 찍은 사진에도 같은 계획으로 넣는다. 얼굴형은 눈 크기만 그린다 ([drawsTool]).
/// - 얼굴 효과는 얼굴 점 위에 그린다 (ADR 0034).
class LiveCameraEngine
    implements CameraEngine, LiveCameraView, VideoCameraEngine, LoopCameraEngine {
  new({
    required this.source,
    required this.exporter,
    this.faces,
    this.views,
    this.analyzeEvery = const Duration(milliseconds: 150),
    this.facesEvery = const Duration(milliseconds: 400),
    this.idleFacesEvery = const Duration(seconds: 2),
    this.thumbEvery = const Duration(seconds: 2),
    this.heat,
    this.clips,
    this.heatEvery = const Duration(seconds: 10),
    this.soundAllowed,
    Future<Directory> Function()? captureDir,
    DateTime Function()? clock,
  }) : _captureDir = captureDir ?? _defaultDir,
       _clock = clock ?? DateTime.now {
    if (views case final make?) _look._makeGuide = () => ViewGuide(make());
    // 효과·필터·구도가 바뀌면 프레임이 필요해졌는지 본다.
    _look.addListener(_wake);
  }

  final CameraSource source;
  final DartExporter exporter;

  /// 얼굴 찾기 (없으면 반짝이 '얼굴 둘레'가 밝은 곳으로 바뀐다).
  final FrameFaceFinder? faces;

  /// 구도 고르기 (없으면 구도 도우미를 안 보여 준다). 켤 때마다 새로 만든다.
  final ViewFinder Function()? views;
  final Duration analyzeEvery;
  final Duration facesEvery;

  /// 얼굴을 쓰는 데가 필터 띠 동그라미뿐일 때.
  final Duration idleFacesEvery;

  /// 필터 띠 동그라미에 쓸 작은 프레임을 이만큼마다 (띠는 그때마다 보이는 칸만 다시 굽는다).
  final Duration thumbEvery;

  /// 지금 기기 발열 단계 0~3 (Android PowerManager.currentThermalStatus, iOS ProcessInfo.thermalState → DeviceHost).
  /// 카메라가 열려 있는 동안 [heatEvery] 마다 읽는다 — 앱 시작 때 한 번만 읽으면 쓰는 중 뜨거워지는 걸 모른다.
  /// 없으면(시험) 늘 0. Android 문서는 상태 읽기 자체엔 간격 제한이 없고 headroom 만 10초에 한 번이라 한다
  /// (developer.android.com/games/optimize/adpf/thermal). 상태가 바뀌면 [ThermalChanged] 를 보낸다.
  final Future<int> Function()? heat;
  final Duration heatEvery;

  /// 장면을 영상으로 묶는 일 (왔다갔다). 없으면 그 방식을 안 보여 준다.
  final ClipMaker? clips;

  /// 마이크를 이미 허락받았나 (카메라를 열 때마다 본다). 묻는 건 화면이 한다. 없으면 소리 없이.
  final Future<bool> Function()? soundAllowed;

  /// 동그라미 프레임 한 변 (동그라미 52dp 를 2배 남짓으로).
  static const thumbSide = 120;
  final Future<Directory> Function() _captureDir;
  final DateTime Function() _clock;

  /// 이 엔진은 얼굴형 전체를 그리지는 못한다 (피부 보정과 눈 크기만 — [drawsTool]). 얼굴 효과는 얼굴을 찾을 수 있으면 그린다
  /// ([drawsFaceEffects], ADR 0034).
  static const drawsReshape = false;

  /// 카메라 보정 판에 올릴 수 있는 도구: 피부 단계(매끈·톤·번들거림)와 눈 크기. 다른 얼굴형·화장·편집기 전용 피부(선명하게·주름 완화·원탭 보정)는 안 그린다.
  static bool drawsTool(ToolDef t) =>
      t.id == eyeTool ||
      (t.stage == RenderStage.skin &&
          liveSupportsTool(t) &&
          !makeupTools.contains(t.id) &&
          !editorOnlySkinTools.contains(t.id));

  /// 카메라 셰이더(live_camera.frag)엔 없는 피부 도구.
  static const editorOnlySkinTools = {'skin.detail', 'skin.wrinkle', 'skin.redness', 'beauty.auto'};

  bool get drawsFaceEffects => faces != null;

  late final LiveLook _look = LiveLook()
    .._now = _clock
    .._still = (side) => switch (_last) {
      final f? when _open => (
        rgba: uprightSquareRgba(f, side: side),
        side: side,
        gen: _thumbGen,
        lens: _lens,
        face: _squareFace(f),
      ),
      _ => null,
    };
  final _events = StreamController<EngineEvent>.broadcast();

  CameraConfig? _config;
  CameraLens _lens = CameraLens.rear;
  CameraFrame? _last;
  DateTime? _lastAt;
  DateTime? _lastLook;
  DateTime? _lastFaces;
  DateTime? _lastThumb;
  int _thumbGen = 0;
  bool _findingFaces = false;
  List<FaceGeometry> _faceGeo = const [];
  final FaceSmoother _smooth = FaceSmoother();
  bool _open = false;
  bool _sound = false;

  /// 찍는 중이면 시작 작업과 그동안 본 얼굴·반짝이.
  Future<void>? _starting;
  OverlayTrack? _track;
  bool _sawFace = false;
  DateTime? _lastGuide;
  Timer? _heatTimer;
  int _heat = 0;

  // ───── 프레임은 쓸 데가 있을 때만 받는다 ─────
  //
  // 한 장(1080p)을 Dart 로 넘기는 데 화면 스레드에서 약 32MB 를 복사한다(플러그인이 색 판 셋을 보내고 한 덩어리로 또 보낸다).
  // 늘 받으면 1초에 1GB 라 폰이 뜨거워지고 화면이 끊긴다 (오너 갤럭시, 2026-12-26). 필터는 그래픽 칩이 카메라 그림에 바로 입히니
  // 프레임이 필요 없다 → 얼굴 효과·눈 크기·반짝이·구도·왔다갔다 때만 이어 받고, 평소엔 동그라미용으로 [thumbEvery] 마다 한 장,
  // 셔터에 손이 닿으면 바로 받기 시작한다.

  /// 지금 받는 중인가.
  bool _streaming = false;

  /// 켜고 끄기는 한 줄로 (겹치면 플러그인이 흐름을 놓친다).
  Future<void> _flow = Future.syncValue(null);
  Timer? _wakeTimer;
  bool _covered = false;
  DateTime? _readyUntil;
  Completer<CameraFrame>? _waiting;

  /// 셔터에 손이 닿은 뒤 이만큼은 계속 받아 둔다.
  static const _readyFor = Duration(seconds: 2);

  /// 이보다 오래된 프레임은 '지금'이 아니다 → 새 장을 기다려 찍는다.
  static const _fresh = Duration(milliseconds: 150);

  /// 새 장이 이만큼 안 오면 가진 것으로 찍는다.
  static const _frameWait = Duration(milliseconds: 700);

  /// 프레임을 이어 받고 있나 (시험·점검용).
  bool get streaming => _streaming;

  bool _needsFrames(DateTime now) {
    if (_covered) return false;
    final guiding = _look.guide != null && _heat < 2;
    return _look.followsFaces ||
        _look.effects.sparkle > 0 ||
        guiding ||
        _loop != null ||
        _waiting != null ||
        (_readyUntil?.isAfter(now) ?? false) ||
        _thumbDue(now);
  }

  bool _thumbDue(DateTime now) =>
      _lastThumb == null || now.difference(_lastThumb!) >= slowed(thumbEvery, _heat);

  /// 쉬는 중인데 필요해졌으면 받기 시작한다. 멈추는 건 [_onFrame] 이 한 장 받은 뒤에만 한다.
  void _wake() {
    if (!_open || _streaming || _starting != null || !_needsFrames(_clock())) return;
    _wakeTimer?.cancel();
    _streaming = true;
    _flow = _flow
        .then((_) async {
          if (_open && _streaming && _starting == null) await source.startFrames(_onFrame);
        })
        .catchError((Object _) {
          _streaming = false;
        });
  }

  void _restIfIdle(DateTime now) {
    if (!_open || !_streaming || _starting != null || _needsFrames(now)) return;
    _streaming = false;
    _flow = _flow.then((_) => source.stopFrames()).catchError((Object _) {});
    if (_covered) return;
    // 다음 동그라미 때 한 장.
    _wakeTimer?.cancel();
    _wakeTimer = Timer(slowed(thumbEvery, _heat), _wake);
  }

  @override
  void readyToShoot() {
    _readyUntil = _clock().add(_readyFor);
    _wake();
  }

  @override
  void setCovered({required bool covered}) {
    _covered = covered;
    _wakeTimer?.cancel();
    _wake();
  }

  /// 지금 장면. 쉬던 중이면 새 장을 기다린다.
  Future<CameraFrame?> _frameNow() async {
    final last = _last;
    final at = _lastAt;
    if (last != null && at != null && _clock().difference(at) <= _fresh) return last;
    final next = _waiting ??= Completer<CameraFrame>();
    _wake();
    try {
      return await next.future.timeout(_frameWait);
    } on TimeoutException {
      return _last;
    } finally {
      if (identical(_waiting, next)) _waiting = null;
    }
  }

  StreamSubscription<EngineErrorCode>? _faults;

  /// 왔다갔다 장면의 긴 변 (영상이 된다).
  static const loopEdge = 1280;

  /// 지금 발열 단계 (0 보통 · 1 조금 · 2 심함 · 3 위험).
  int get heatLevel => _heat;

  /// 발열을 읽는 타이머가 돌고 있나. 카메라를 닫으면 멈춰야 한다 (닫은 뒤에도 깨어나면 배터리를 쓴다).
  bool get watchingHeat => _heatTimer?.isActive ?? false;

  /// 발열 단계별 간격 배수. 뜨거우면 반짝이 찾기·동그라미 굽기·얼굴 찾기를 덜 자주 한다.
  /// 필터·피부 셰이더(화면 그리기)와 찍은 사진은 그대로 — 결과는 같고 화면 따라오기만 느려진다.
  /// Apple 권장(serious = 화면 갱신·애니메이션 줄이기, critical = 대부분 멈추기)을 따른다.
  static Duration slowed(Duration base, int heat) => base * const [1, 1, 3, 6][heat.clamp(0, 3)];

  /// 얼굴 효과를 켰을 때 얼굴 찾기 최소 간격. 보통은 쉬지 않고(한 번에 하나) 찾는다.
  static Duration faceEffectEvery(int heat) => const [
    Duration.zero,
    Duration(milliseconds: 66),
    Duration(milliseconds: 150),
    Duration(milliseconds: 400),
  ][heat.clamp(0, 3)];

  Future<void> _readHeat() async {
    final read = heat;
    if (read == null || !_open) return;
    final int level;
    try {
      level = (await read()).clamp(0, 3);
    } on Object {
      return;
    }
    if (!_open || level == _heat) return;
    _heat = level;
    _look._setHeat(level);
    _events.add(ThermalChanged(level));
  }

  @override
  LiveLook get liveLook => _look;

  @override
  bool setAspectRatio(double ratio) {
    final c = _config;
    if (c == null) return false;
    _config = CameraConfig(
      lens: c.lens,
      aspectRatio: ratio,
      mirrorFront: c.mirrorFront,
      silent: c.silent,
      targetFps: c.targetFps,
    );
    // 폰 카메라는 4:3·16:9 장면 중 맞는 것으로 다시 연다 (9:16 을 4:3 에서 자르면 화질이 떨어진다).
    if (_open && _starting == null) unawaited(_reshape(ratio));
    return true;
  }

  @override
  bool setSilent({required bool silent}) {
    final c = _config;
    if (c == null) return false;
    _config = CameraConfig(
      lens: c.lens,
      aspectRatio: c.aspectRatio,
      mirrorFront: c.mirrorFront,
      silent: silent,
      targetFps: c.targetFps,
    );
    return true;
  }

  Future<void> _reshape(double ratio) async {
    try {
      final info = await source.setAspect(ratio);
      if (info != null && _open) _look._attach(source, info);
    } on Object {
      // 못 바꾸면 지금 장면에서 잘라 쓴다 (찍은 사진은 그대로 고른 비율).
    }
  }

  static Future<Directory> _defaultDir() => Directory.systemTemp.createTemp('bc_capture');

  @override
  Future<CameraSession> open(CameraConfig config) async {
    _config = config;
    return await _start(config.lens);
  }

  Future<CameraSession> _start(CameraLens lens) async {
    final CameraSourceInfo info;
    try {
      _sound = await (soundAllowed?.call() ?? Future.syncValue(false)).catchError(
        (Object _) => false,
      );
      final config = _config;
      info = await source.open(
        lens,
        sound: _sound,
        aspect: config?.aspectRatio ?? 3 / 4,
        // 사진 칸은 늘 묶는다 → '소리 끔'을 켜고 꺼도 다시 열지 않는다 (ADR 0073).
        photo: true,
      );
      // 끊는 일은 기다리지 않는다 (구독 끊기는 바로 끝나고, 기다리면 시험의 가짜 시계에서 영영 안 돌아온다).
      unawaited(_faults?.cancel());
      _faults = source.faults.listen((code) {
        if (_open) _events.add(EngineFault(code));
      });
      _streaming = true;
      await source.startFrames(_onFrame);
    } on MissingPluginException {
      throw const EngineException(EngineErrorCode.unsupported);
    } on PlatformException catch (e) {
      throw EngineException(_codeOf(e.code), e.message);
    }
    _lens = info.lens;
    _open = true;
    _heatTimer?.cancel();
    if (heat != null) {
      unawaited(_readHeat());
      _heatTimer = Timer.periodic(heatEvery, (_) => unawaited(_readHeat()));
    }
    _last = null;
    _lastAt = null;
    _covered = false;
    _readyUntil = null;
    _faceGeo = const [];
    _look.sparkles.value = const [];
    _look.faces.value = const [];
    _look
      ..canDrawFaces = drawsFaceEffects
      .._attach(source, info);
    return CameraSession(
      // 네이티브 텍스처가 아니라 플러그인 미리보기를 쓴다 (화면은 liveLook 을 본다).
      textureId: -1,
      width: info.width,
      height: info.height,
      lens: info.lens,
      hasFlash: info.hasFlash,
      maxZoom: math.max(1, info.maxZoom),
    );
  }

  /// camera 플러그인 오류 코드 (CameraException.code) → 엔진 오류.
  static EngineErrorCode _codeOf(String code) => switch (code) {
    'CameraAccessDenied' ||
    'CameraAccessDeniedWithoutPrompt' ||
    'CameraAccessRestricted' => EngineErrorCode.unknown,
    'cameraNotFound' || 'CameraNotFound' => EngineErrorCode.unsupported,
    'cameraInUse' || 'CameraInUse' || 'maxCamerasInUse' => EngineErrorCode.cameraInUse,
    _ => EngineErrorCode.unknown,
  };

  @override
  Future<CameraSession> switchLens(CameraLens lens) async {
    // 렌즈를 바꾸면 다음 프레임으로 동그라미도 바로 바꾼다 (뒤 → 셀카).
    _lastThumb = null;
    await _stop();
    return await _start(lens);
  }

  @override
  Future<void> setFilter(FilterLayer left, {FilterLayer? right, double split = 1}) async {
    _look._setFilter(
      left,
      split >= 1 ? null : right,
      split.clamp(0.0, 1.0),
      effectsOfLayer(left),
      left.ops.isEmpty ? null : LiveRecipe.from(capturePlan(left)).stamp,
    );
  }

  /// 지금 보정 계획에서 이 엔진이 그리는 단계만 (피부). 찍을 때 필터와 같이 저장기에 넘긴다.
  List<RenderStep> _beauty = const [];

  @override
  Future<void> setBeautyPlan(RenderPlan plan) async {
    _beauty = [
      for (final s in plan.steps)
        if (drawsTool(s.tool)) s,
    ];
    _showBeauty();
  }

  void _showBeauty() => _look._setBeauty(LiveRecipe.from(RenderPlan.build(_stackOf(_beauty))));

  @override
  Future<void> setFaceEffect(FaceEffectDef? effect, {int? glitter}) async {
    if (!drawsFaceEffects) return;
    if (effect?.isGlasses ?? false) await FxLight.load();
    _look._setFaceEffect(effect, glitter);
  }

  @override
  Future<void> setZoom(double ratio) {
    _look.guide?.zoomed();
    return source.setZoom(ratio);
  }

  @override
  Future<void> setFocusPoint(double x, double y) => source.setFocusPoint(x, y);

  @override
  Stream<EngineEvent> get events => _events.stream;

  void _onFrame(CameraFrame frame) {
    if (!_open) return;
    final now = _clock();
    _last = frame;
    _lastAt = now;
    _waiting?.complete(frame);
    _waiting = null;
    liveReport.frames++;
    _loop?.add(now, frame);
    final hot = _heat;
    // 찍는 동안엔 띠를 가려 두니 동그라미도 굽지 않는다.
    if (_track == null && !_covered && _thumbDue(now)) {
      _lastThumb = now;
      _look.thumb.value = (
        rgba: uprightSquareRgba(frame, side: thumbSide),
        side: thumbSide,
        gen: ++_thumbGen,
        lens: _lens,
        face: _squareFace(frame),
      );
    }
    // 뜨거우면 구도 도우미부터 쉰다 (찍는 데 꼭 필요한 것이 아니다).
    if (_look.guide case final g?
        when _track == null &&
            hot < 2 &&
            (_lastGuide == null || now.difference(_lastGuide!) >= ViewGuide.watchEvery)) {
      _lastGuide = now;
      g.push(frame, _config?.aspectRatio ?? 3 / 4);
    }
    final effects = _look.effects;
    if (effects.sparkle > 0 &&
        (_lastLook == null || now.difference(_lastLook!) >= slowed(analyzeEvery, hot))) {
      _lastLook = now;
      final (luma, w, h) = uprightLuma(frame);
      final found = findSparklesLuma(luma, w, h, source: effects.sparkleSource, faces: _faceGeo);
      _look.sparkles.value = trackSparkles(_look.sparkles.value, found);
      _track?.addSparkles(now, _look.sparkles.value);
    } else if (effects.sparkle <= 0 && _look.sparkles.value.isNotEmpty) {
      _look.sparkles.value = const [];
    }
    final finder = faces;
    // 얼굴 효과를 켜면 얼굴을 쉬지 않고 찾는다 (한 번에 하나) — 효과가 얼굴을 따라가게.
    // 얼굴 둘레 반짝이는 가끔, 아무도 안 쓰면 동그라미(저장한 효과를 씌운 내 얼굴)만큼만 — 쉬지 않는 얼굴 찾기가 곧 열이다.
    final every = _look.followsFaces
        ? faceEffectEvery(hot)
        : slowed(effects.sparkle > 0 ? facesEvery : idleFacesEvery, hot);
    if (finder != null &&
        !_findingFaces &&
        (_lastFaces == null || now.difference(_lastFaces!) >= every)) {
      _lastFaces = now;
      _findingFaces = true;
      final watch = Stopwatch()..start();
      unawaited(
        finder
            .find(frame)
            .then(
              (found) {
                liveReport
                  ..looks += 1
                  ..lookMs += watch.elapsedMilliseconds
                  ..faces = found.length;
                if (!_open) return;
                _faceGeo = found;
                if (_look.followsFaces) {
                  // 빠르기·흔들림은 답이 온 때가 아니라 그 얼굴이 찍힌 때로 잰다 (찾는 시간이 들쭉날쭉해도 고르게).
                  final kept = _smooth.push(
                    found,
                    Duration(microseconds: now.microsecondsSinceEpoch),
                  );
                  _look
                    .._drift.push(kept, now)
                    ..faces.value = kept;
                  // 찾는 데 걸린 시간만큼 늦게 나온 답이다 → 그 얼굴이 찍힌 때로 적어야 저장본에서 안 밀린다.
                  _track?.addFaces(now, _look.faces.value);
                  if (_look.faces.value.isNotEmpty) _sawFace = true;
                }
                _events.add(FacesDetected([for (final (i, f) in found.indexed) _boxOf(i, f)]));
              },
              onError: (Object e) {
                liveReport.trouble = '$e';
              },
            )
            .whenComplete(() => _findingFaces = false),
      );
    }
    _restIfIdle(now);
  }

  FaceGeometry? _squareFace(CameraFrame f) => squareFaceOf(_faceGeo, f);

  static FaceBox _boxOf(int i, FaceGeometry f) {
    var l = 1.0;
    var t = 1.0;
    var r = 0.0;
    var b = 0.0;
    for (final p in f.oval) {
      l = math.min(l, p.dx);
      t = math.min(t, p.dy);
      r = math.max(r, p.dx);
      b = math.max(b, p.dy);
    }
    // 실제 안경은 네이티브 엔진만 안다 (ML Kit 윤곽엔 안경 정보가 없다).
    return FaceBox(trackId: i, left: l, top: t, right: r, bottom: b, wearsGlasses: false);
  }

  @override
  Future<CaptureResult> capture() async {
    final config = _config;
    if (!_open || config == null) throw const EngineException(EngineErrorCode.busy);
    final dir = await _captureDir();
    final stamp = _clock().microsecondsSinceEpoch;
    final front = _lens == CameraLens.front;
    final String raw;
    final bool silent;
    final fx = _look.faceFx;
    // 찍는 순간의 것을 잡아 둔다 (파일을 만드는 동안 필터를 넘겨도 찍은 것은 그대로).
    final effect = _look.faceEffect;
    final layer = _look.left;
    final beauty = _beauty;
    _drawnFaceEffect = null;
    var shotFaces = const <FaceGeometry>[];
    // 기기 사진을 저장할 때 좌우를 뒤집나 (조용한 촬영은 장면을 이미 화면 그대로 받는다).
    var mirror = false;
    // 조용한 촬영 프레임은 이미 화면 비율로 잘려 있다. 기기 사진만 아래에서 정한다.
    String? aspect;
    CropRect? crop;
    if (config.silent) {
      // 조용한 촬영: 지금 장면 (화면과 같은 방향·거울·비율).
      // 화면은 전면을 거울로 보여 준다. '보이는 그대로 저장'을 끄면 거울을 풀어 저장한다.
      final unmirror = front && !config.mirrorFront;
      final ratio = config.aspectRatio;
      raw = '${dir.path}/frame_$stamp.bmp';
      CameraFrame? frame;
      if (_look.followsFaces) {
        frame = await _frameNow();
        if (frame == null) throw const EngineException(EngineErrorCode.busy);
        // 화면의 얼굴은 한 박자 앞 장면에서 찾은 것이라, 고개를 움직이며 찍으면 안경이 밀린다 → 이 프레임에서 다시 찾는다.
        final found = await faces?.find(frame).catchError((Object _) => const <FaceGeometry>[]);
        final seen = found == null || found.isEmpty ? _faceGeo : found;
        // 얼굴 효과·눈 크기: 찾은 얼굴(화면 방향)을 저장할 그림(거울·가운데 자르기)으로 옮긴다.
        final uw = frame.uprightWidth;
        final uh = frame.uprightHeight;
        final box = centerCrop(uw, uh, ratio);
        shotFaces = [
          for (final g in seen)
            mapFace(g, (p) {
              final x = (unmirror ? 1 - p.dx : p.dx) * uw;
              return Offset((x - box.x) / box.w, (p.dy * uh - box.y) / box.h);
            }),
        ];
      }
      // 폰 카메라는 원래 크기 장면을 바로 세워 잘라 준다 (받는 장면은 얼굴 찾기용으로 작다).
      final grabbed = await source
          .grab(raw, aspect: ratio, flip: unmirror)
          .then<GrabbedShot?>((g) => g, onError: (Object _) => null);
      if (grabbed == null) {
        var shot = frame ?? await _frameNow();
        if (shot == null) throw const EngineException(EngineErrorCode.busy);
        if (unmirror) shot = shot.withMirror(!shot.mirror);
        final bytes = await _frameToBmp(shot, ratio);
        await File(raw).writeAsBytes(bytes, flush: true);
      }
      silent = true;
    } else {
      // 고화질 촬영: 기기 사진 (셔터음은 기기 설정에 따른다 — 우회하지 않는다).
      try {
        raw = await source.takePicture();
      } on PlatformException catch (e) {
        throw EngineException(_codeOf(e.code), e.message);
      }
      silent = false;
      // 기기 사진은 거울 없이 나온다 (CameraX ImageCapture 는 미리보기만 거울 — 흉내 갤럭시 실측 2026-12-27).
      // '셀카를 거울처럼 저장'(기본 켬)이면 화면에서 본 그대로 좌우를 뒤집어 저장한다. 아이폰 플러그인은 실제 폰 확인 전.
      mirror = front && config.mirrorFront;
      // 기기 사진은 센서 비율(보통 3:4)로 나온다 → 화면에서 고른 비율(1:1·9:16)과 다르면 가운데를 자른다.
      final want = cropAspectOf(config.aspectRatio);
      final size = want == null ? null : await photoSize(raw);
      final c = size == null
          ? null
          : resolveCrop(width: size.width, height: size.height, aspect: want);
      if (c != null && !c.isFull) {
        aspect = want;
        crop = c;
      }
      // 기기 사진은 미리보기와 화각이 달라 그 사진에서 얼굴을 다시 찾는다 (자른다면 자른 그림 기준으로 옮김).
      if (fx != null) {
        shotFaces = await _facesIn(raw);
        if (crop case final k?) {
          shotFaces = [
            for (final g in shotFaces)
              mapFace(g, (p) => Offset((p.dx - k.x) / k.w, (p.dy - k.y) / k.h)),
          ];
        }
        // 가운데 자르기라 뒤집기와 순서가 바뀌어도 같다 → 자른 자리에서 좌우만 뒤집는다.
        if (mirror) {
          shotFaces = [for (final g in shotFaces) mapFace(g, (p) => Offset(1 - p.dx, p.dy))];
        }
      }
    }
    void Function(Canvas, Size)? overlay;
    if (fx != null && shotFaces.isNotEmpty) {
      final faces = shotFaces;
      overlay = (canvas, size) => paintFaceFx(canvas, size, faces, fx);
      _drawnFaceEffect = effect;
    }
    // 조용한 촬영은 화면에서 보던 그 얼굴로 눈을 키운다. 기기 사진은 저장기가 그 사진에서 다시 찾는다.
    final known = silent ? shotFaces : null;
    final out = '${dir.path}/capture_$stamp.jpg';
    final plan = capturePlan(layer, beauty: beauty, aspect: aspect, mirror: mirror);
    final filterId =
        filterIdOfAsset(layer.lutAsset) == null || (layer.intensity <= 0 && layer.ops.isEmpty)
        ? null
        : filterIdOfAsset(layer.lutAsset);
    // 필터를 입히면 입히기 전 사진도 남긴다 → 편집기에서 필터를 바꾸거나 빼고, 저장 때 PRO 필터를 뺄 수 있다
    // (ADR 0019 보탬). 조용한 촬영의 프레임(BMP)은 크니 JPEG 로 바꿔 두고, 기기 사진은 그대로 쓴다.
    // 얼굴 효과는 입히기 전 사진에도 넣는다 (기기 사진도 그대로 두지 않고 효과를 그려 새로 쓴다).
    final keep = filterId == null
        ? null
        : (silent || overlay != null || aspect != null || mirror
              ? '${dir.path}/capture_${stamp}_raw.jpg'
              : raw);
    final (result, _) = await _dropping(
      silent ? raw : null,
      () => (
        exporter.export(
          ExportRequest(sourcePath: raw, plan: plan, outPath: out, quality: 95),
          lens: _lens,
          overlay: overlay,
          known: known,
        ),
        keep == null || keep == raw
            ? Future<ExportResult?>.value()
            : exporter.export(
                ExportRequest(
                  sourcePath: raw,
                  // 입히기 전 사진 = 필터만 뺀 것 (피부 보정은 찍을 때 정한 것이라 그대로).
                  plan: capturePlan(
                    FilterLayer.original,
                    beauty: beauty,
                    aspect: aspect,
                    mirror: mirror,
                  ),
                  outPath: keep,
                  quality: 95,
                ),
                lens: _lens,
                overlay: overlay,
                known: known,
              ),
      ).wait,
    );
    return CaptureResult(
      path: result.path,
      width: result.width,
      height: result.height,
      lens: _lens,
      silent: silent,
      rawPath: keep,
      filterId: filterId,
      filterAmount: filterId == null ? 0 : layer.intensity,
      ops: filterId == null ? const {} : layer.ops,
    );
  }

  FaceEffectDef? _drawnFaceEffect;

  @override
  FaceEffectDef? get drawnFaceEffect => _drawnFaceEffect;

  /// [job] 이 끝나면(안 돼도) 다 쓴 [path] 를 지운다.
  static Future<T> _dropping<T>(String? path, Future<T> Function() job) async {
    try {
      return await job();
    } finally {
      if (path != null) unawaited(File(path).delete().then((_) {}, onError: (Object _) {}));
    }
  }

  /// 기기 사진에서 얼굴 표면 점을. 얼굴 점 부품이 못 찾으면 편집기의 얼굴 찾기로.
  Future<List<FaceGeometry>> _facesIn(String path) async {
    try {
      final codec = await ui.instantiateImageCodec(
        await File(path).readAsBytes(),
        targetWidth: 1080,
      );
      final image = (await codec.getNextFrame()).image;
      codec.dispose();
      try {
        final found = await faces?.still(image) ?? const <FaceGeometry>[];
        if (found.isNotEmpty) return found;
      } finally {
        image.dispose();
      }
    } on Object {
      // 못 푸는 사진이면 아래 길로.
    }
    try {
      return await exporter.faces.facesFor(path);
    } on Object {
      return const [];
    }
  }

  @override
  bool get canRecord => true;

  @override
  Future<void> startVideo() {
    if (!_open || _starting != null) {
      throw const EngineException(EngineErrorCode.busy);
    }
    _track = OverlayTrack();
    _sawFace = _look.faces.value.isNotEmpty;
    final needsFrames = _look.effects.sparkle > 0 || _look.followsFaces;
    _wakeTimer?.cancel();
    return _starting =
        _camera(() async {
          await _flow;
          await source.startVideo(onFrame: needsFrames ? _onFrame : null);
        }).onError((e, s) {
          _starting = null;
          _track = null;
          // 못 찍어도 사진은 계속 찍을 수 있게 프레임을 되살린다.
          _resumeFrames();
          Error.throwWithStackTrace(e!, s);
        });
  }

  @override
  Future<VideoShot> stopVideo() async {
    final starting = _starting;
    final track = _track;
    final config = _config;
    if (starting == null || track == null || config == null) {
      throw const EngineException(EngineErrorCode.busy);
    }
    try {
      await starting;
      track.close(_clock());
      final clip = await _camera(source.stopVideo);
      final front = _lens == CameraLens.front;
      final info = _look.info;
      final layer = _look.left;
      final id = filterIdOfAsset(layer.lutAsset);
      final faces = _look.faceEffect != null && _sawFace;
      return VideoShot(
        path: clip.path,
        lens: _lens,
        // 화면은 전면을 거울로 보여 준다. '보이는 그대로 저장'을 끄면 거울을 푼다.
        flip: clip.mirrored != (front && config.mirrorFront),
        frame: Size((info?.width ?? 9).toDouble(), (info?.height ?? 16).toDouble()),
        aspectRatio: config.aspectRatio,
        layer: layer,
        beauty: _beauty,
        track: front && !config.mirrorFront ? track.flipped() : track,
        takenAt: _clock(),
        hasSound: _sound,
        filterId: layer.intensity <= 0 && layer.ops.isEmpty ? null : id,
        faceEffect: faces ? _look.faceEffect : null,
        faceFx: faces ? _look.faceFx : null,
      );
    } finally {
      _starting = null;
      _track = null;
      _resumeFrames();
    }
  }

  /// 녹화가 끝나면(또는 못 시작하면) 플러그인은 프레임을 멈춘 채다 → 필요하면 다시.
  void _resumeFrames() {
    _streaming = false;
    _wake();
  }

  _LoopTake? _loop;

  /// 모으기가 채 시작되기 전에 손을 뗐다.
  bool _loopOver = false;

  @override
  void endLoop() {
    _loopOver = true;
    _loop?.finish();
  }

  @override
  bool get canLoop => clips != null;

  @override
  Future<VideoShot> takeLoop({Duration most = loopTake, void Function()? onTaken}) async {
    _loopOver = false;
    final maker = clips;
    final config = _config;
    if (maker == null) throw const EngineException(EngineErrorCode.unsupported);
    if (!_open || config == null || _loop != null || _starting != null) {
      throw const EngineException(EngineErrorCode.busy);
    }
    final front = _lens == CameraLens.front;
    final unmirror = front && !config.mirrorFront;
    final aspect = config.aspectRatio;
    final dir = await _captureDir();
    final stamp = _clock().microsecondsSinceEpoch;
    final raw = File('${dir.path}/loop_$stamp.yuv');
    final sink = raw.openWrite();
    // 모으는 동안 한 장씩 바꿔 적는다 → 다 모으면 거의 끝나 있다.
    var writing = Future<void>.value();
    final marks = _loopMarks();
    ({int w, int h})? size;
    // 왔다갔다는 영상이 되니 장면을 크게 받는다 (평소엔 얼굴 찾기에 맞춰 작게).
    final least = math.min(loopEdge, math.max(_look.info?.width ?? 0, _look.info?.height ?? 0));
    source.setFrameEdge(loopEdge);
    final take = _loop = _LoopTake(
      (at, frame) {
        if (size == null) {
          final c = loopCrop(frame, aspect);
          size = (w: c.w, h: c.h);
        }
        marks?.add(at, frame);
        writing = writing.then((_) async {
          sink.add(await loopFrame(unmirror ? frame.withMirror(!frame.mirror) : frame, aspect));
        });
        // 아래에서 기다리며 받는다. 그 전에 난 오류가 떠돌지 않게.
        unawaited(writing.catchError((Object _) {}));
      },
      most: most,
      least: least,
    );
    if (_loopOver) take.finish();
    _wake();
    try {
      final took = await take.done.future;
      _loop = null;
      onTaken?.call();
      final shots = take.shots.length;
      final (faces, sparkles) =
          await marks?.done() ?? (const <List<FaceGeometry>>[], const <List<SparklePoint>>[]);
      await writing;
      await sink.close();
      final order = loopOrder(shots);
      final fps = loopFps(shots, took);
      final clip = await maker.clip(
        ClipJob(
          framesPath: raw.path,
          outPath: '${dir.path}/loop_$stamp.mp4',
          width: size!.w,
          height: size!.h,
          order: order,
          fps: fps,
        ),
      );
      final info = _look.info;
      final layer = _look.left;
      final seen = _look.faceEffect != null && faces.any((f) => f.isNotEmpty);
      final track = loopTrack(order, fps, faces: faces, sparkles: sparkles);
      return VideoShot(
        path: clip.path,
        lens: _lens,
        flip: false,
        frame: Size((info?.width ?? 9).toDouble(), (info?.height ?? 16).toDouble()),
        aspectRatio: aspect,
        layer: layer,
        beauty: _beauty,
        track: unmirror ? track.flipped() : track,
        takenAt: _clock(),
        hasSound: false,
        filterId: layer.intensity <= 0 && layer.ops.isEmpty
            ? null
            : filterIdOfAsset(layer.lutAsset),
        faceEffect: seen ? _look.faceEffect : null,
        faceFx: seen ? _look.faceFx : null,
      );
    } on FileSystemException catch (e) {
      throw EngineException(EngineErrorCode.unknown, e.message);
    } finally {
      take.stop();
      _loop = null;
      source.setFrameEdge(0);
      await sink.close().then((_) => raw.delete()).then((_) {}, onError: (Object _) {});
    }
  }

  /// 모으는 장면마다 얼굴·반짝이 자리를 찾는 일. 켠 것이 없으면 null.
  ///
  /// 화면에서 보던 자리는 한 박자 늦어서 장면마다 다시 찾는다. 모으면서 바로 찾고 장면은 놓는다 — 다 모아 두면
  /// 한 장 3MB 가 마흔 장이다.
  _LoopMarks? _loopMarks() {
    final finder = _look.followsFaces ? faces : null;
    final fx = _look.effects;
    if (finder == null && fx.sparkle <= 0) return null;
    final smooth = FaceSmoother();
    return _LoopMarks((at, frame, marks) async {
      if (finder != null) {
        final found = await finder.find(frame).catchError((Object _) => const <FaceGeometry>[]);
        marks.faces.add(smooth.push(found, Duration(microseconds: at.microsecondsSinceEpoch)));
      }
      if (fx.sparkle > 0) {
        final (luma, w, h) = uprightLuma(frame);
        final near = marks.faces.lastOrNull ?? _faceGeo;
        marks.sparkles.add(
          trackSparkles(
            marks.sparkles.lastOrNull ?? const [],
            findSparklesLuma(luma, w, h, source: fx.sparkleSource, faces: near),
          ),
        );
      }
    });
  }

  static Future<T> _camera<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on PlatformException catch (e) {
      throw EngineException(_codeOf(e.code), e.message);
    }
  }

  Future<void> _stop() async {
    _open = false;
    unawaited(_faults?.cancel());
    _faults = null;
    _loop?.stop();
    _heatTimer?.cancel();
    _heatTimer = null;
    _wakeTimer?.cancel();
    await faces?.close().catchError((Object _) {});
    await _flow;
    _streaming = false;
    // 프레임이 안 멈춰도 카메라는 꼭 끈다.
    await source.stopFrames().catchError((Object _) {});
    try {
      await source.close();
    } on PlatformException {
      // 이미 닫힌 카메라 — 그대로 둔다.
    }
    _look._attach(null, null);
  }

  @override
  Future<void> close() => _stop();
}

/// 왔다갔다로 모으는 장면마다 얼굴·반짝이 자리를 차례대로.
class _LoopMarks {
  new(this._mark);

  final Future<void> Function(DateTime at, CameraFrame frame, _LoopMarks marks) _mark;
  final List<List<FaceGeometry>> faces = [];
  final List<List<SparklePoint>> sparkles = [];
  Future<void> _line = Future.syncValue(null);

  void add(DateTime at, CameraFrame frame) => _line = _line.then((_) => _mark(at, frame, this));

  Future<(List<List<FaceGeometry>>, List<List<SparklePoint>>)> done() async {
    await _line;
    return (faces, sparkles);
  }
}

/// 왔다갔다 찍기에서 장면을 고르게 모은다.
class _LoopTake {
  new(this.onFrame, {required this.most, this.least = 0}) {
    _late = Timer(most * 3, stop);
  }

  /// 긴 변이 이보다 작은 장면은 건너뛴다 — 모으기를 시작하며 장면 크기를 키우는데, 그 전에 부탁해 둔 작은 장이 한 장 올 수 있다.
  final int least;

  /// 처음 받은 장면 크기. 영상 한 편은 한 크기라 다른 크기는 건너뛴다.
  (int, int)? _size;

  /// 이만큼 차면 저절로 끝난다.
  final Duration most;
  bool _finishing = false;

  final void Function(DateTime at, CameraFrame frame) onFrame;

  /// 모은 장면이 찍힌 때 (장면은 [onFrame] 이 쓰고 놓는다).
  final List<DateTime> shots = [];

  /// 다 모으면 걸린 시간. 카메라가 멈추면 오류.
  final Completer<Duration> done = Completer();

  /// 카메라가 장면을 안 주면 (뜨거워서 멈춤 등) 끝없이 기다리지 않는다.
  late final Timer _late;

  void add(DateTime at, CameraFrame frame) {
    if (done.isCompleted) return;
    final size = (frame.uprightWidth, frame.uprightHeight);
    if (math.max(size.$1, size.$2) < least) return;
    if (_size != null && _size != size) return;
    _size = size;
    if (shots.isNotEmpty) {
      final since = at.difference(shots.first);
      if (since > most) {
        _end();
        return;
      }
      if (since < loopEvery * shots.length) return;
    }
    shots.add(at);
    onFrame(at, frame);
    if (_finishing) finish();
  }

  /// 손을 뗐다. 아직 몇 장 안 되면 영상이 될 만큼만 더 모은다.
  void finish() {
    _finishing = true;
    if (shots.length >= loopLeast) _end();
  }

  void _end() {
    _late.cancel();
    if (done.isCompleted) return;
    if (shots.length < loopLeast) {
      done.completeError(const EngineException(EngineErrorCode.busy, 'too few frames'));
    } else {
      done.complete(shots.last.difference(shots.first));
    }
  }

  void stop() => _end();
}

/// 프레임 → 바로 세워 자른 BMP (Isolate 에서). 보낼 수 있는 값만 받는 동기 함수라
/// 익명 함수가 둘러싼 범위(엔진·자산 묶음 등)를 데려가지 않는다 (live_photo.dart _decodeInIsolate 참고).
Future<Uint8List> _frameToBmp(CameraFrame shot, double aspect) => Isolate.run(() {
  final px = uprightRgba(shot, aspect: aspect);
  final image = img.Image.fromBytes(
    width: px.w,
    height: px.h,
    bytes: px.rgba.buffer,
    numChannels: 4,
  );
  return img.encodeBmp(image);
});

/// 찍은 사진에 입힐 계획: 지금 필터 한 장 (강도 그대로). 저장기가 필터 기본 효과(반짝이 등)도 같이 그린다.
/// [aspect] = 고화질 촬영 사진(센서 비율 그대로 나옴)을 화면에서 고른 비율로 가운데 자를 때 (edit.crop 값 이름).
/// [mirror] = 거울 없이 나온 전면 기기 사진을 화면에서 본 그대로(좌우 뒤집어) 저장할 때.
RenderPlan capturePlan(
  FilterLayer layer, {
  List<RenderStep> beauty = const [],
  String? aspect,
  bool mirror = false,
}) {
  final id = filterIdOfAsset(layer.lutAsset);
  var stack = _stackOf(beauty);
  if (mirror) {
    stack = stack.apply(
      EditOp(
        id: 'cam.mirror',
        type: 'edit.rotate',
        params: const {'angle': 0.0, 'flipH': true, 'flipV': false},
        createdAt: DateTime.utc(2026),
      ),
    );
  }
  if (aspect != null) {
    stack = stack.apply(
      EditOp(
        id: 'cam.crop',
        type: 'edit.crop',
        params: {'rect': CropRect.full.toJson(), 'aspect': aspect},
        createdAt: DateTime.utc(2026),
      ),
    );
  }
  if (id != null) {
    for (final op in lookOps(id, layer.intensity, layer.ops, at: DateTime.utc(2026))) {
      stack = stack.apply(op);
    }
  }
  return RenderPlan.build(stack);
}

/// 카메라 비율(가로/세로) → edit.crop 비율 이름 (모르는 비율이면 null = 자르지 않음).
String? cropAspectOf(double ratio) {
  for (final (r, name) in const [
    (3 / 4, 'r3_4'),
    (9 / 16, 'r9_16'),
    (1.0, 'r1_1'),
    (4 / 5, 'r4_5'),
  ]) {
    if ((ratio - r).abs() < 1e-3) return name;
  }
  return null;
}

/// 보정 계획 단계를 다시 편집 줄로 (같은 값, 같은 도구).
EditStack _stackOf(List<RenderStep> steps) {
  var stack = EditStack.empty;
  for (final s in steps) {
    stack = stack.apply(
      EditOp(
        id: 'cam.${s.tool.id}',
        type: s.tool.id,
        params: s.params,
        createdAt: DateTime.utc(2026),
      ),
    );
  }
  return stack;
}
