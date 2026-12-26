import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/features/camera/fx/face_fx.dart';
import 'package:beautychange/features/camera/live/live_camera_engine.dart';
import 'package:beautychange/features/camera/live/live_eyes.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_effects.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:beautychange/features/editor/live/live_stamp.dart';
import 'package:flutter/services.dart';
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

/// 셰이더 프로그램 (한 번만 읽는다). 못 읽으면 null — 필터 없이 보인다.
Future<ui.FragmentProgram?> liveCameraProgram() =>
    _program ??= ui.FragmentProgram.fromAsset('shaders/live_camera.frag')
        .then<ui.FragmentProgram?>((p) => p, onError: (Object _) => null);
Future<ui.FragmentProgram?>? _program;

/// LUT 띠 그림 (자산 경로별로 한 번만 푼다). 셰이더가 가까운 점으로 칸 한가운데를 읽는다.
final Map<String, Future<ui.Image?>> _lutImages = {};
final Map<String, ui.Image> _lutReady = {};

Future<ui.Image?> lutStripImage(String asset, {AssetBundle? bundle}) =>
    _lutImages.putIfAbsent(asset, () async {
      try {
        final data = await (bundle ?? rootBundle).load(asset);
        final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
        final frame = await codec.getNextFrame();
        codec.dispose();
        return _lutReady[asset] = frame.image;
      } on Object {
        return null;
      }
    });

class _LiveCameraPreviewState extends State<LiveCameraPreview> with SingleTickerProviderStateMixin {
  ui.FragmentProgram? _prog;
  GrainTiles _grain = noGrain;
  ui.Image? _blank;
  late final AnimationController _twinkle = AnimationController(
    vsync: this,
    duration: BcMotion.twinkle * faceFxTurns,
  );

  @override
  void initState() {
    super.initState();
    widget.look.addListener(_onLook);
    unawaited(_load());
    _onLook();
  }

  Future<void> _load() async {
    final prog = ui.ImageFilter.isShaderFilterSupported ? await liveCameraProgram() : null;
    final grain = await grainFor(allGrain);
    final blank = await _onePixel();
    if (!mounted) return;
    setState(() {
      _prog = prog;
      _grain = grain;
      _blank = blank;
    });
  }

  static Future<ui.Image> _onePixel() {
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      Uint8List.fromList(const [0, 0, 0, 255]),
      1,
      1,
      ui.PixelFormat.rgba8888,
      done.complete,
    );
    return done.future;
  }

  @override
  void didUpdateWidget(LiveCameraPreview old) {
    super.didUpdateWidget(old);
    if (!identical(old.look, widget.look)) {
      old.look.removeListener(_onLook);
      widget.look.addListener(_onLook);
      _onLook();
    }
  }

  /// 반짝임 한 바퀴를 나눈 칸 수 (발열 단계별). 화면이 초당 120번 새로 그려져도 반짝이는 초당 30번이면 충분하고,
  /// 뜨거워지면 20·10번으로 줄이다가 멈춘다 — 그리는 횟수가 곧 열이다.
  static const _beats = [48, 32, 16, 0];

  /// 알갱이 뿌리기 한 겹에서 그릴 가장 많은 수 (발열 단계별).
  static const _grains = [6000, 4500, 2500, 1500];

  double? _beat(int heat) {
    final n = _beats[heat.clamp(0, 3)];
    return _twinkle.isAnimating && n > 0 ? (_twinkle.value * faceFxTurns * n).floor() / n : null;
  }

  void _onLook() {
    final look = widget.look;
    for (final layer in [look.left, ?look.right]) {
      final asset = layer.lutAsset;
      if (asset == null) continue;
      if (_lutReady.containsKey(asset)) continue;
      unawaited(
        lutStripImage(asset).then((_) {
          if (mounted) setState(() {});
        }),
      );
    }
    // 반짝이·얼굴 효과가 있을 때만 박자를 돌린다 (동작 줄이기면 멈춘 채로).
    final moving =
        (look.effects.sparkle > 0 || look.faceFx != null) &&
        _beats[look.heat.clamp(0, 3)] > 0 &&
        !WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.disableAnimations;
    if (moving && !_twinkle.isAnimating) {
      _twinkle.repeat();
    } else if (!moving && _twinkle.isAnimating) {
      _twinkle.stop();
    }
  }

  @override
  void dispose() {
    widget.look.removeListener(_onLook);
    _twinkle.dispose();
    super.dispose();
  }

  /// 셰이더에 넣을 필터 칸: (LUT 한 변, 강도, 피부 보호, LUT 그림). 아직 안 풀렸거나 원본이면 0.
  (double, double, double, ui.Image?) _slot(FilterLayer? layer) {
    final asset = layer?.lutAsset;
    if (layer == null || asset == null || layer.intensity <= 0) return (0, 0, 0, null);
    final cached = _lutReady[asset];
    if (cached == null) return (0, 0, 0, null);
    return (
      cached.height.toDouble(),
      (layer.intensity / 100).clamp(0.0, 1.0),
      (layer.skinProtect / 100).clamp(0.0, 1.0),
      cached,
    );
  }

  /// [eyes] = 눈 크기 칸 ([eyeUniforms]). 그릴 눈이 없으면 null.
  ui.ImageFilter? _filter(LiveLook look, [Float64List? eyes]) {
    final prog = _prog;
    final blank = _blank;
    if (prog == null || blank == null) return null;
    final l = _slot(look.left);
    final r = look.split < 1 ? _slot(look.right) : (0.0, 0.0, 0.0, null);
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
    );
    if (key == _filterKey) return _lastFilter;
    _filterKey = key;
    final shader = prog.fragmentShader()
      // 0·1 칸(uSize)은 엔진이 넣는다.
      ..setFloat(2, l.$1)
      ..setFloat(3, l.$2)
      ..setFloat(4, l.$3)
      ..setFloat(5, 0)
      ..setFloat(6, r.$1)
      ..setFloat(7, r.$2)
      ..setFloat(8, r.$3)
      ..setFloat(9, 0)
      ..setFloat(10, look.split >= 1 ? 1 : look.split)
      // 피부 보정 (편집기 live_tone.frag 와 같은 값).
      ..setFloat(11, skin.smooth)
      ..setFloat(12, skin.texture)
      ..setFloat(13, skin.warmth)
      ..setFloat(14, skin.brightness)
      ..setFloat(15, skin.shine)
      // 살짝 흐리게·뽀샤시 (live_effects.dart paintEffects 와 같은 값).
      ..setFloat(16, softMix(fx.soft))
      ..setFloat(17, softSigma(fx.softSize))
      ..setFloat(18, fx.bloom)
      ..setFloat(19, bloomSpread(fx.bloomSize))
      ..setFloat(20, fx.halation)
      ..setImageSampler(1, l.$4 ?? blank)
      ..setImageSampler(2, r.$4 ?? blank);
    for (var i = 0; i < maxEyes * 4; i++) {
      shader.setFloat(21 + i, eyes?[i] ?? 0);
    }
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
        final tone = (
          grain: fx.grain,
          grainSize: fx.grainSize,
          grainColor: fx.grainColor,
          vignette: fx.vignette,
          halation: 0.0,
          sparkle: 0.0,
          sparkleSize: fx.sparkleSize,
          sparkleStyle: fx.sparkleStyle,
          sparkleSource: fx.sparkleSource,
          leak: fx.leak,
          dust: fx.dust,
          // 빛번짐·뽀샤시·살짝 흐리게는 필터 셰이더가 같이 그린다 (_filter).
          bloom: 0.0,
          bloomSize: fx.bloomSize,
          flash: fx.flash,
          soft: 0.0,
          softSize: fx.softSize,
        );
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
                    builder: (context, points, _) => AnimatedBuilder(
                      animation: _twinkle,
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
                          _beat(look.heat),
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
                    builder: (context, faces, _) => AnimatedBuilder(
                      animation: _twinkle,
                      builder: (context, _) => CustomPaint(
                        key: const ValueKey('camera.live.faceFx'),
                        painter: _FaceFxPainter(
                          faces,
                          fx,
                          _beat(look.heat) ?? 0,
                          _grains[look.heat.clamp(0, 3)],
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
  const new(this.faces, this.fx, this.t, this.most);

  final List<FaceGeometry> faces;
  final FaceFx fx;
  final double t;
  final int most;

  @override
  void paint(Canvas canvas, Size size) => paintFaceFx(canvas, size, faces, fx, t: t, most: most);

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
