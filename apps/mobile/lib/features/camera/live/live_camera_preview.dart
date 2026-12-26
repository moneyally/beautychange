import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/features/camera/fx/face_fx.dart';
import 'package:beautychange/features/camera/live/live_camera_engine.dart';
import 'package:beautychange/features/camera/live/live_eyes.dart';
import 'package:beautychange/features/camera/live/live_shader.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_effects.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:beautychange/features/editor/live/live_stamp.dart';
import 'package:material_ui/material_ui.dart';

/// 실시간 카메라 미리보기 (ADR 0023): 플러그인 화면 → 필터 셰이더 → 비네트·그레인 → 반짝이.
///
/// 순서는 저장기(DartExporter)와 같다: 색(필터) 다음 효과, 반짝이가 맨 위. 살짝 흐리게·빛번짐·뽀샤시는 필터 셰이더 안에서 어림한다.
/// 종이 테두리는 찍은 뒤에만 두른다.
/// 필터 셰이더는 Impeller 에서만 걸린다 (ImageFilter.shader). 아니면 필터 없이 보이고 찍은 사진에만 입는다.
class LiveCameraPreview extends StatefulWidget {
  const new({required this.look, super.key});

  final LiveLook look;

  @override
  State<LiveCameraPreview> createState() => _LiveCameraPreviewState();
}

class _LiveCameraPreviewState extends State<LiveCameraPreview> {
  ui.FragmentProgram? _prog;
  GrainTiles _grain = noGrain;
  ui.Image? _blank;

  /// 반짝임 박자 (0 ~ [faceFxTurns] 바퀴). 멈춰 있으면 null.
  final ValueNotifier<double?> _twinkle = ValueNotifier(null);
  Timer? _beating;
  int _perTurn = 0;
  double _step = 0;
  bool _shown = true;

  @override
  void initState() {
    super.initState();
    widget.look.addListener(_onLook);
    widget.look.faces.addListener(_onFaces);
    unawaited(_load());
    _onLook();
  }

  Future<void> _load() async {
    final prog = ui.ImageFilter.isShaderFilterSupported ? await liveCameraProgram() : null;
    final grain = await grainFor(allGrain);
    final blank = await livePixel();
    if (!mounted) return;
    setState(() {
      _prog = prog;
      _grain = grain;
      _blank = blank;
    });
  }

  @override
  void didUpdateWidget(LiveCameraPreview old) {
    super.didUpdateWidget(old);
    if (!identical(old.look, widget.look)) {
      old.look.removeListener(_onLook);
      old.look.faces.removeListener(_onFaces);
      widget.look.addListener(_onLook);
      widget.look.faces.addListener(_onFaces);
      _onLook();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 다른 화면이 덮고 있으면 쉰다.
    _shown = TickerMode.valuesOf(context).enabled;
    _onLook();
  }

  /// 반짝임 한 바퀴를 나눈 칸 수 (발열 단계별): 1초에 약 30번, 뜨거워지면 20·10번으로 줄이다가 멈춘다.
  ///
  /// 화면 박자(1초 60~120번)에 맞추지 않고 타이머로 돈다: 화면 박자를 걸면 그릴 것이 안 바뀌어도 카메라·필터까지
  /// 화면 전체를 매번 다시 그린다 — 그리는 횟수가 곧 열이다 (오너 갤럭시, 2026-12-26).
  static const _beats = [48, 32, 16, 0];

  /// 알갱이 뿌리기 한 겹에서 그릴 가장 많은 수 (발열 단계별).
  static const _grains = [6000, 4500, 2500, 1500];

  void _onLook() {
    final look = widget.look;
    for (final layer in [look.left, ?look.right]) {
      final asset = layer.lutAsset;
      if (asset == null) continue;
      if (lutStripReady(asset) != null) continue;
      unawaited(
        lutStripImage(asset).then((_) {
          if (mounted) setState(() {});
        }),
      );
    }
    // 반짝이·얼굴 효과가 있을 때만 박자를 돌린다 (동작 줄이기면 멈춘 채로).
    final moving =
        _shown &&
        look.preview != null &&
        (look.effects.sparkle > 0 || look.faceFx != null) &&
        !WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.disableAnimations;
    _setBeat(moving ? _beats[look.heat.clamp(0, 3)] : 0);
  }

  void _setBeat(int perTurn) {
    if (perTurn == _perTurn) return;
    _beating?.cancel();
    _beating = null;
    // 빠르기가 바뀌어도 보던 자리에서 잇는다.
    if (_perTurn > 0) _step = _step * perTurn / _perTurn;
    _perTurn = perTurn;
    if (perTurn == 0) {
      _twinkle.value = null;
      return;
    }
    _beat();
  }

  final Stopwatch _sinceBeat = Stopwatch();

  /// 다음 박자를 한 번 건다.
  void _beat() {
    final each = BcMotion.twinkle * (1 / _perTurn);
    _sinceBeat
      ..reset()
      ..start();
    _beating = Timer(each, () => _advance(1));
  }

  void _advance(double beats) {
    _step = (_step + beats) % (_perTurn * faceFxTurns);
    _twinkle.value = _step / _perTurn;
    _beating?.cancel();
    _beat();
  }

  /// 새 얼굴 자리가 오면 어차피 다시 그린다 → 그때 박자도 같이 넘긴다. 따로 넘기면 카메라·필터까지 한 번 더 그린다.
  void _onFaces() {
    if (_perTurn == 0 || !(_beating?.isActive ?? false)) return;
    _advance(_sinceBeat.elapsedMicroseconds / (BcMotion.twinkle.inMicroseconds / _perTurn));
  }

  @override
  void dispose() {
    widget.look.removeListener(_onLook);
    widget.look.faces.removeListener(_onFaces);
    _beating?.cancel();
    _twinkle.dispose();
    super.dispose();
  }

  /// [eyes] = 눈 크기 칸 ([eyeUniforms]). 그릴 눈이 없으면 null.
  ui.ImageFilter? _filter(LiveLook look, [Float64List? eyes]) {
    final prog = _prog;
    final blank = _blank;
    if (prog == null || blank == null) return null;
    final l = liveLutOf(look.left);
    final r = look.split < 1 ? liveLutOf(look.right) : noLiveLut;
    final skin = look.skin;
    final fx = look.effects;
    if (l.$1 == 0 &&
        r.$1 == 0 &&
        skin == noSkin &&
        fx.soft <= 0 &&
        fx.bloom <= 0 &&
        fx.halation <= 0 &&
        eyes == null) {
      return null;
    }
    // 같은 값이면 앞 필터를 그대로 (다시 그릴 때마다 셰이더를 새로 만들지 않게).
    final key = (
      (l, r, look.split, skin),
      (fx.soft, fx.softSize, fx.bloom, fx.bloomSize, fx.halation),
      eyes == null ? '' : eyes.join(','),
      look.moving,
    );
    if (key == _filterKey) return _lastFilter;
    _filterKey = key;
    final shader = liveShader(
      prog,
      blank: blank,
      left: l,
      right: r,
      split: look.split,
      skin: skin,
      fx: fx,
      eyes: eyes,
      moving: look.moving,
    );
    return _lastFilter = ui.ImageFilter.shader(shader);
  }

  Object? _filterKey;
  ui.ImageFilter? _lastFilter;

  @override
  Widget build(BuildContext context) {
    final look = widget.look;
    return ListenableBuilder(
      listenable: look,
      builder: (context, _) {
        final source = look.preview;
        final info = look.info;
        if (source == null || info == null) return const SizedBox.shrink();
        final w = info.width.toDouble();
        final h = info.height.toDouble();
        Widget cover(Widget child) => FittedBox(
          fit: BoxFit.cover,
          clipBehavior: Clip.hardEdge,
          child: SizedBox(width: w, height: h, child: child),
        );
        Widget filtered(Widget child, [Float64List? eyes]) {
          final filter = _filter(look, eyes);
          return filter == null ? child : ImageFiltered(imageFilter: filter, child: child);
        }

        final eyes = look.eyes;
        final camera = eyes <= 0
            ? filtered(cover(source()))
            : LayoutBuilder(
                builder: (context, box) => ValueListenableBuilder(
                  valueListenable: look.faces,
                  builder: (context, faces, child) {
                    final size = box.biggest;
                    final k = math.max(size.width / w, size.height / h);
                    return filtered(
                      child!,
                      faces.isEmpty
                          ? null
                          : eyeUniforms(faces, eyes, whole: Size(w * k, h * k), box: size),
                    );
                  },
                  child: cover(source()),
                ),
              );
        final fx = look.effects;
        final tone = liveTone(fx);
        return Stack(
          fit: StackFit.expand,
          children: [
            ClipRect(child: camera),
            if (hasEffects(tone))
              IgnorePointer(
                child: CustomPaint(
                  key: const ValueKey('camera.live.effects'),
                  painter: _EffectsPainter(tone, grain: _grain),
                ),
              ),
            if (look.stamp case final stamp?)
              IgnorePointer(
                child: CustomPaint(
                  key: const ValueKey('camera.live.stamp'),
                  painter: _StampPainter(stamp),
                ),
              ),
            if (fx.sparkle > 0)
              IgnorePointer(
                child: cover(
                  ValueListenableBuilder(
                    valueListenable: look.sparkles,
                    builder: (context, points, _) => ListenableBuilder(
                      listenable: _twinkle,
                      builder: (context, _) => CustomPaint(
                        key: const ValueKey('camera.live.sparkles'),
                        painter: _SparklePainter(
                          (
                            grain: 0.0,
                            grainSize: 0.0,
                            grainColor: 0.0,
                            vignette: 0.0,
                            halation: 0.0,
                            sparkle: fx.sparkle,
                            sparkleSize: fx.sparkleSize,
                            sparkleStyle: fx.sparkleStyle,
                            sparkleSource: fx.sparkleSource,
                            leak: 'none',
                            dust: 0.0,
                            bloom: 0.0,
                            bloomSize: 0.5,
                            flash: 0.0,
                            soft: 0.0,
                            softSize: 0.3,
                          ),
                          points,
                          _twinkle.value,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            // 얼굴 효과 (귀·안경·글리터…, ADR 0034) — 필터·반짝이 위, 찍은 사진과 같은 그리기 함수.
            if (look.faceFx case final fx?)
              IgnorePointer(
                child: cover(
                  ValueListenableBuilder(
                    valueListenable: look.faces,
                    builder: (context, faces, _) => ListenableBuilder(
                      listenable: _twinkle,
                      builder: (context, _) => CustomPaint(
                        key: const ValueKey('camera.live.faceFx'),
                        painter: _FaceFxPainter(
                          faces,
                          fx,
                          _twinkle.value ?? 0,
                          _grains[look.heat.clamp(0, 3)],
                          look.faceShift,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _FaceFxPainter extends CustomPainter {
  const new(this.faces, this.fx, this.t, this.most, this.shift);

  final List<FaceGeometry> faces;
  final FaceFx fx;
  final double t;
  final int most;
  final Offset Function(int face) shift;

  @override
  void paint(Canvas canvas, Size size) {
    for (final (i, face) in faces.indexed) {
      final d = shift(i);
      canvas
        ..save()
        ..translate(d.dx * size.width, d.dy * size.height);
      paintFaceFx(canvas, size, [face], fx, t: t, most: most);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_FaceFxPainter old) =>
      !identical(old.faces, faces) || old.fx != fx || old.t != t || old.most != most;
}

class _EffectsPainter extends CustomPainter {
  const new(this.effects, {this.grain = noGrain});

  final Effects effects;
  final GrainTiles grain;

  @override
  void paint(Canvas canvas, Size size) => paintEffects(
    canvas,
    size,
    effects,
    toOut: (x, y) => Offset(x * size.width, y * size.height),
    withBase: (_, _, _) {},
    grain: grain,
  );

  @override
  bool shouldRepaint(_EffectsPainter old) => old.effects != effects || old.grain != grain;
}

/// 카메라 묶음의 날짜 (오늘). 찍은 사진과 같은 자리·글자.
class _StampPainter extends CustomPainter {
  const new(this.stamp);

  final Stamp stamp;

  @override
  void paint(Canvas canvas, Size size) => paintStamp(canvas, size, stamp, DateTime.now());

  @override
  bool shouldRepaint(_StampPainter old) => old.stamp != stamp;
}

class _SparklePainter extends CustomPainter {
  const new(this.effects, this.points, this.twinkle);

  final Effects effects;
  final List<SparklePoint> points;
  final double? twinkle;

  @override
  void paint(Canvas canvas, Size size) => paintEffects(
    canvas,
    size,
    effects,
    toOut: (x, y) => Offset(x * size.width, y * size.height),
    withBase: (_, _, _) {},
    sparkles: points,
    twinkle: twinkle,
  );

  @override
  bool shouldRepaint(_SparklePainter old) =>
      old.effects != effects || !identical(old.points, points) || old.twinkle != twinkle;
}
