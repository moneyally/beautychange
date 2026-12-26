import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/features/camera/live/live_eyes.dart';
import 'package:beautychange/features/editor/live/live_effects.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:beautychange/features/editor/live/lut_files.dart';
import 'package:flutter/services.dart';

/// 실시간 필터 셰이더(shaders/live_camera.frag)에 값을 넣는 곳. 미리보기와 필터 띠 동그라미가 같이 쓴다.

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
        final codec = await ui.instantiateImageCodec(await loadLutBytes(asset, bundle: bundle));
        final frame = await codec.getNextFrame();
        codec.dispose();
        return _lutReady[asset] = frame.image;
      } on Object {
        return null;
      }
    });

/// 이미 풀어 둔 LUT 띠. 아직이면 null ([lutStripImage] 로 건다).
ui.Image? lutStripReady(String asset) => _lutReady[asset];

/// 필터 칸 하나: (LUT 한 변, 강도, 피부 보호, LUT 그림). 아직 안 풀렸거나 원본이면 0.
typedef LiveLut = (double, double, double, ui.Image?);
const LiveLut noLiveLut = (0, 0, 0, null);

/// [asset] 을 주면 [layer] 의 것 대신 그 LUT (셀카면 전면 전용 색표).
LiveLut liveLutOf(FilterLayer? layer, {String? asset}) {
  final path = asset ?? layer?.lutAsset;
  if (layer == null || path == null || layer.intensity <= 0) return noLiveLut;
  final strip = _lutReady[path];
  if (strip == null) return noLiveLut;
  return (
    strip.height.toDouble(),
    (layer.intensity / 100).clamp(0.0, 1.0),
    (layer.skinProtect / 100).clamp(0.0, 1.0),
    strip,
  );
}

/// 셰이더 하나에 값을 모두 넣는다. 0·1 칸(크기)과 0번 그림(입력)은 거는 쪽이 넣는다
/// (ImageFilter 로 걸면 엔진이, 붓으로 그리면 [paintLiveLook] 이).
ui.FragmentShader liveShader(
  ui.FragmentProgram program, {
  required ui.Image blank,
  required LiveLut left,
  required Effects fx,
  LiveLut right = noLiveLut,
  double split = 1,
  Skin skin = noSkin,
  Float64List? eyes,
  bool moving = false,
}) {
  final shader = program.fragmentShader()
    ..setFloat(2, left.$1)
    ..setFloat(3, left.$2)
    ..setFloat(4, left.$3)
    ..setFloat(5, 0)
    ..setFloat(6, right.$1)
    ..setFloat(7, right.$2)
    ..setFloat(8, right.$3)
    ..setFloat(9, 0)
    ..setFloat(10, split >= 1 ? 1 : split)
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
    ..setImageSampler(1, left.$4 ?? blank)
    ..setImageSampler(2, right.$4 ?? blank);
  for (var i = 0; i < maxEyes * 4; i++) {
    shader.setFloat(21 + i, eyes?[i] ?? 0);
  }
  // 손으로 넘기는 동안만 가볍게 (멈추면 저장본과 같은 그림).
  shader.setFloat(21 + maxEyes * 4, moving ? 1 : 0);
  return shader;
}

/// 셰이더가 안 그리는 효과(입자·비네트·플래시·빛 샘·먼지)만. 빛번짐·뽀샤시·살짝 흐리게는 셰이더가 같이 그린다.
Effects liveTone(Effects fx) => (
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
  bloom: 0.0,
  bloomSize: fx.bloomSize,
  flash: fx.flash,
  soft: 0.0,
  softSize: fx.softSize,
);

/// 까만 점 하나 (LUT 가 없을 때 채우는 그림).
Future<ui.Image> livePixel() {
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

/// 작은 프레임 [photo] 에 미리보기와 같은 셰이더로 모양을 입힌 그림을 바로 돌려준다.
///
/// 그래픽 칩 안에서만 끝난다 — 픽셀을 메모리로 읽어 오지 않는다. 읽어 오면 그동안 화면 그리기가 멈춰서
/// 필터 띠를 넘길 때마다 걸렸다 (오너 갤럭시, 2026-12-26).
ui.Image paintLiveLook(
  ui.Image photo, {
  required ui.FragmentProgram program,
  required ui.Image blank,
  required LiveLut lut,
  required Effects fx,
  GrainTiles grain = noGrain,
}) {
  final size = ui.Size(photo.width.toDouble(), photo.height.toDouble());
  final shader = liveShader(program, blank: blank, left: lut, fx: fx)
    ..setFloat(0, size.width)
    ..setFloat(1, size.height)
    ..setImageSampler(0, photo, filterQuality: ui.FilterQuality.low);
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder)..drawRect(ui.Offset.zero & size, ui.Paint()..shader = shader);
  final tone = liveTone(fx);
  if (hasEffects(tone)) {
    paintEffects(
      canvas,
      size,
      tone,
      toOut: (x, y) => ui.Offset(x * size.width, y * size.height),
      withBase: (_, _, _) {},
      grain: grain,
    );
  }
  final picture = recorder.endRecording();
  final out = picture.toImageSync(photo.width, photo.height);
  picture.dispose();
  shader.dispose();
  return out;
}
