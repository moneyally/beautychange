import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/features/camera/fx/face_fx.dart';
import 'package:beautychange/features/camera/live/live_camera_engine.dart';
import 'package:beautychange/features/camera/live/live_camera_preview.dart';
import 'package:beautychange/features/camera/live/live_eyes.dart';
import 'package:beautychange/features/camera/video/video_shot.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/live_decor.dart';
import 'package:beautychange/features/editor/live/live_effects.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:beautychange/features/editor/live/live_stamp.dart';
import 'package:flutter/painting.dart';

/// 찍은 동영상을 화면에서 보던 그대로 굽게 할 일 하나를 만든다 (ADR 0048).
///
/// 색·피부·뽀샤시는 셰이더가 미리보기와 같은 식으로, 나머지(플래시·빛 샘·비네트·먼지·날짜·얼굴 효과)는 **앱의 그리기 함수
/// 그대로** 검은 바탕과 흰 바탕에 한 번씩 그려 넘긴다 → 셰이더가 두 그림의 차이로 어떤 겹침이든 푼다.
Future<VideoRenderJob> videoJobOf(
  VideoShot shot, {
  required Size file,
  required Duration length,
  required String outPath,
  required bool withFilter,
  required bool sound,
  bool watermark = false,
  Duration start = Duration.zero,
  Duration? end,
  int maxFps = 0,
  double speed = 1,
  List<Placed> decor = const [],
}) async {
  final photo = shot.outputOf(file);
  final layer = withFilter ? shot.layer : FilterLayer.original;
  final plan = capturePlan(layer, beauty: shot.beauty);
  final recipe = LiveRecipe.from(plan);
  final fx = recipe.effects;
  // 즉석 사진 묶음의 종이 테두리: 영상은 그 안쪽에 놓인다. H.264 라 바깥 크기는 짝수.
  final paper = framedSize(recipe.frame, photo);
  final out = Size(evenPixels(paper.width), evenPixels(paper.height));
  final inner = photoIn(recipe.frame, photo, out);
  // 겹침·눈 자리를 묻는 시각은 나가는 영상 기준이고, 얼굴을 적어 둔 시각은 원본 기준이다.
  Duration source(Duration at) => start + at * speed;
  final moving = (shot.faceFx != null || fx.sparkle > 0) && !shot.track.isEmpty;
  return VideoRenderJob(
    sourcePath: shot.path,
    outPath: outPath,
    width: out.width.round(),
    height: out.height.round(),
    crop: shot.cropOf(file),
    inner: Rect.fromLTWH(
      inner.left / out.width,
      inner.top / out.height,
      inner.width / out.width,
      inner.height / out.height,
    ),
    mirror: shot.flip,
    sound: sound,
    start: start,
    end: end,
    maxFps: maxFps,
    speed: speed,
    // 화소마다 0.17비트 × 30장 ≈ 1080×1440 에서 8Mbps. 알갱이가 있으면 더 준다 (뭉개지지 않게).
    bitrate: (out.width * out.height * 30 * (fx.grain > 0 ? 0.26 : 0.17)).round(),
    look: await _lookOf(
      layer,
      recipe,
      inner,
      out,
      shot.takenAt,
      watermark: watermark,
      decor: decor,
    ),
    overlay: moving ? (at) => _movingAt(shot, fx, inner.size, at, source(at), length) : null,
    eyes: _eyesOf(
      shot,
      recipe.reshape[eyeTool],
      photo,
      ((end ?? length) - start) * (1 / speed),
      source,
      length,
    ),
  );
}

/// 눈 크기: 나가는 영상의 시각마다 눈 자리. 켜지 않았거나 얼굴이 없으면 null.
Float64List? _eyesOf(
  VideoShot shot,
  double amount,
  Size box,
  Duration span,
  Duration Function(Duration at) source,
  Duration length,
) {
  if (amount <= 0 || shot.track.isEmpty) return null;
  const fps = VideoRenderJob.eyesFps;
  final cells = (span.inMicroseconds * fps / 1e6).ceil() + 1;
  final whole = wholeOf(box, shot);
  final out = Float64List(cells * maxEyes * 4);
  for (var i = 0; i < cells; i++) {
    final faces = shot.track.facesAt(source(Duration(microseconds: i * 1000000 ~/ fps)), length);
    out.setAll(i * maxEyes * 4, eyeUniforms(faces, amount, whole: whole, box: box));
  }
  return out;
}

Future<VideoLook> _lookOf(
  FilterLayer layer,
  LiveRecipe recipe,
  Rect inner,
  Size out,
  DateTime date, {
  required bool watermark,
  required List<Placed> decor,
}) async {
  if (decor.isNotEmpty) await stickerImages.load(decor);
  final fx = recipe.effects;
  final skin = recipe.skin;
  final photo = inner.size;
  final long = photo.longestSide;
  final frame = recipe.frame;
  final asset = layer.lutAsset;
  final strip = asset == null || layer.intensity <= 0 ? null : await lutStripImage(asset);
  final light = onlyEffects(fx, light: true);
  final dust = onlyEffects(fx, dust: true);
  final stamp = recipe.stamp;
  final grain = grainMix(fx, long);
  final tiles = await grainFor(fx);
  void effects(Canvas canvas, Size size, Effects e) => paintEffects(
    canvas,
    size,
    e,
    toOut: (x, y) => Offset(x * size.width, y * size.height),
    withBase: (_, _, _) {},
  );
  // 빛은 부드러워서 작게 그려도 같다 (1/3).
  final small = Size((photo.width / 3).ceilToDouble(), (photo.height / 3).ceilToDouble());
  return VideoLook(
    lut: strip == null ? Pixels.solid(0, 0, 0) : await _pixels(strip),
    lutSize: strip?.height ?? 0,
    intensity: (layer.intensity / 100).clamp(0, 1),
    skinProtect: (layer.skinProtect / 100).clamp(0, 1),
    smooth: skin.smooth,
    texture: skin.texture,
    warmth: skin.warmth,
    brightness: skin.brightness,
    shine: skin.shine,
    softMix: softMix(fx.soft),
    softSigma: softSigma(fx.softSize),
    bloom: fx.bloom,
    bloomSpread: bloomSpread(fx.bloomSize),
    halation: fx.halation,
    dodge: fx.flash <= 0
        ? Pixels.solid(0, 0, 0)
        : await _draw(small, (canvas) {
            canvas.drawColor(const Color(0xFF000000), BlendMode.src);
            paintFlashDodge(
              canvas,
              Offset.zero & small,
              small.longestSide,
              fx.flash,
              blend: BlendMode.srcOver,
            );
          }),
    tone: hasEffects(light)
        ? await pairOf(small, (canvas, size) => effects(canvas, size, light))
        : Pixels.plainPair(),
    stamp: hasEffects(dust) || stamp != null || watermark || frame != null || decor.isNotEmpty
        ? await pairOf(out, (canvas, size) {
            canvas
              ..save()
              ..translate(inner.left, inner.top);
            if (hasEffects(dust)) effects(canvas, photo, dust);
            if (stamp != null) paintStamp(canvas, photo, stamp, date);
            paintDecor(
              canvas,
              DecorSpace(
                recipe: const LiveRecipe(),
                baseW: photo.width.round(),
                baseH: photo.height.round(),
                outer: photo,
              ),
              decor,
            );
            if (watermark) DartExporter.paintWatermark(canvas, photo);
            canvas.restore();
            if (frame != null) {
              paintFrameBack(canvas, size, inner, frame);
              paintFrameFront(canvas, size, inner, frame);
            }
          })
        : Pixels.plainPair(),
    grainGray: tiles.gray == null ? Pixels.solid(128, 128, 128) : await _pixels(tiles.gray!),
    grainColor: tiles.color == null ? Pixels.solid(128, 128, 128) : await _pixels(tiles.color!),
    grayAmount: tiles.gray == null ? 0 : grain.gray,
    colorAmount: tiles.color == null ? 0 : grain.color,
    grainScale: grain.scale,
  );
}

/// 움직이는 겹(얼굴 효과·반짝이) 한 장. 짧은 변 540 — 영상에서는 이 정도면 원래 크기와 가려지지 않는다.
Future<Pixels> _movingAt(
  VideoShot shot,
  Effects fx,
  Size out,
  Duration at,
  Duration source,
  Duration length,
) {
  final k = out.shortestSide <= 540 ? 1.0 : 540 / out.shortestSide;
  final size = Size((out.width * k).ceilToDouble(), (out.height * k).ceilToDouble());
  return pairOf(size, (canvas, size) => paintMoving(canvas, size, shot, fx, at, source, length));
}

/// 움직이는 겹. 자리는 자르기 전 화면 0~1 이라 가운데 자른 만큼 옮긴다. [at] = 나가는 영상의 시각(반짝임 박자),
/// [source] = 원본의 시각(얼굴 자리).
void paintMoving(
  Canvas canvas,
  Size size,
  VideoShot shot,
  Effects fx,
  Duration at,
  Duration source,
  Duration length,
) {
  // 미리보기와 같은 자르기: 자른 칸이 [size] 가 되도록 전체 화면을 키운다.
  final whole = wholeOf(size, shot);
  final shift = Offset((size.width - whole.width) / 2, (size.height - whole.height) / 2);
  final beat = at.inMicroseconds / BcMotion.twinkle.inMicroseconds;
  canvas
    ..save()
    ..translate(shift.dx, shift.dy);
  if (fx.sparkle > 0) {
    paintEffects(
      canvas,
      whole,
      onlyEffects(fx, sparkle: true),
      toOut: (x, y) => Offset(x * whole.width, y * whole.height),
      withBase: (_, _, _) {},
      sparkles: shot.track.sparklesAt(source, length),
      twinkle: beat,
    );
  }
  if (shot.faceFx case final face?) {
    paintFaceFx(canvas, whole, shot.track.facesAt(source, length), face, t: beat);
  }
  canvas.restore();
}

/// 자른 칸 [size] 를 덮는 자르기 전 화면의 크기.
Size wholeOf(Size size, VideoShot shot) {
  final file = shot.frame.aspectRatio;
  return shot.aspectRatio > file
      ? Size(size.width, size.width / file)
      : Size(size.height * file, size.height);
}

/// [draw] 를 검은 바탕(왼쪽)과 흰 바탕(오른쪽)에 한 번씩.
Future<Pixels> pairOf(Size size, void Function(Canvas canvas, Size size) draw) =>
    _draw(Size(size.width * 2, size.height), (canvas) {
      for (final (i, ground) in const [Color(0xFF000000), Color(0xFFFFFFFF)].indexed) {
        canvas
          ..save()
          ..translate(size.width * i, 0)
          ..clipRect(Offset.zero & size)
          ..drawColor(ground, BlendMode.src);
        draw(canvas, size);
        canvas.restore();
      }
    });

Future<Pixels> _draw(Size size, void Function(Canvas canvas) draw) async {
  final recorder = ui.PictureRecorder();
  draw(Canvas(recorder, Offset.zero & size));
  final picture = recorder.endRecording();
  final image = await picture.toImage(size.width.round(), size.height.round());
  picture.dispose();
  try {
    return await _pixels(image);
  } finally {
    image.dispose();
  }
}

Future<Pixels> _pixels(ui.Image image) async {
  final data = await image.toByteData();
  if (data == null) throw const EngineException(EngineErrorCode.unknown, 'no pixels');
  return Pixels(image.width, image.height, Uint8List.sublistView(data));
}
