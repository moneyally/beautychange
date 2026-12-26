import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/features/editor/live/baked.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_bend.dart';
import 'package:beautychange/features/editor/live/live_decor.dart';
import 'package:beautychange/features/editor/live/live_draw.dart';
import 'package:beautychange/features/editor/live/live_effects.dart';
import 'package:beautychange/features/editor/live/live_heal.dart';
import 'package:beautychange/features/editor/live/live_look.dart';
import 'package:beautychange/features/editor/live/live_makeup.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:beautychange/features/editor/live/live_mosaic.dart';
import 'package:beautychange/features/editor/live/live_person.dart';
import 'package:beautychange/features/editor/live/live_stamp.dart';
import 'package:beautychange/features/editor/live/live_tint.dart';
import 'package:beautychange/features/editor/live/lut_files.dart';
import 'package:beautychange/features/editor/live/open_photo.dart';
import 'package:beautychange/features/editor/live/per_face.dart';
import 'package:beautychange/features/editor/live/push_field.dart';
import 'package:beautychange/features/editor/live/push_layer.dart';
import 'package:beautychange/features/editor/live/warp_render.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/foundation.dart' show listEquals, visibleForTesting;
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

/// 필터 LUT 표를 앱 자산에서 읽는다 (한 번 읽은 건 기억). 편집 사진은 뒤 카메라 사진으로 보고 뒤 LUT 를 쓴다.
class LutCache {
  final _tables = <String, Future<LutTable>>{};

  /// 따라 한 색감이면([ColorLook]) 그 사진 [photo] 에 맞춘 표를 만든다.
  /// [lens] 가 전면이면 전면 전용 LUT 가 있는 필터는 그것 (카메라 찍기 — 미리보기와 같은 색).
  Future<LutTable> table(
    String filterId, {
    AssetBundle? bundle,
    CameraLens lens = CameraLens.rear,
    String? photo,
  }) {
    if (ColorLook.isLook(filterId)) return _lookTable(filterId, photo);
    final f = FilterShelf.byId(filterId);
    if (f == null) return Future.error(ArgumentError('모르는 필터: $filterId'));
    final asset = f.lutAsset(lens);
    final skin = f.skinProtect / 100;
    return _tables.putIfAbsent(asset, () async {
      final bytes = await loadLutBytes(asset, bundle: bundle);
      // 피부 보호까지 표에 구워 둔다 (filters.yaml skin_protect, 흑백·톤 필터는 0).
      return await _decodeInIsolate(bytes, skin);
    });
  }

  final _looks = <(String, String?), Future<LutTable>>{};
  final _photos = <String, Future<ColorLook?>>{};

  /// 따라 한 색감 표는 사진마다 하나씩이라, 마지막 몇 개만 든다 (표 하나 0.4MB).
  static const _keepLooks = 40;

  Future<LutTable> _lookTable(String id, String? photo) {
    final look = ColorLook.parse(id);
    if (look == null) return Future.error(ArgumentError('모르는 색감: $id'));
    if (_looks.length >= _keepLooks && !_looks.containsKey((id, photo))) {
      _looks.remove(_looks.keys.first)?.ignore();
    }
    return _looks[(id, photo)] ??= () async {
      final own = photo == null ? null : await lookOf(photo);
      return await lookTableInIsolate(look, own ?? ColorLook.plain);
    }();
  }

  /// 사진 한 장의 색감 (사진마다 한 번 잰다).
  Future<ColorLook?> lookOf(String path) {
    if (_photos.length >= _keepLooks && !_photos.containsKey(path)) {
      _photos.remove(_photos.keys.first)?.ignore();
    }
    return _photos[path] ??= lookOfPhoto(path);
  }
}

/// Isolate 로 보내는 일은 보낼 수 있는 값(바이트·숫자)만 받는 동기 함수 안에서 만든다.
/// 익명 함수는 둘러싼 범위를 통째로 데려가서, 그 범위에 자산 묶음(캐시에 SynchronousFuture 가 든)이 있으면
/// 'object is unsendable' 로 실패한다 (시험이 잡은 실제 버그 — 앱이 다른 자산을 읽은 뒤에만 났다).
Future<LutTable> _decodeInIsolate(Uint8List bytes, double skin) =>
    Isolate.run(() => decodeLutPng(bytes).withSkinProtect(skin));

Future<Uint8List> _applyInIsolate(Uint8List rgba, LutTable lut, double amount) =>
    Isolate.run(() => applyLutRgba(rgba, lut, amount));

/// 앱 LUT PNG(16비트 띠) → 표. 띠 모양이 아니면 FormatException.
LutTable decodeLutPng(Uint8List bytes) {
  final image = img.decodePng(bytes);
  if (image == null) throw const FormatException('LUT PNG 를 읽을 수 없어요');
  final size = image.height;
  if (image.width != size * size) throw const FormatException('LUT 띠 크기가 맞지 않아요');
  final px = <int>[];
  for (final p in image) {
    px
      ..add(p.r.toInt())
      ..add(p.g.toInt())
      ..add(p.b.toInt());
  }
  return LutTable.fromStrip(size, px, channels: 3, maxValue: image.maxChannelValue.toInt());
}

/// 사진 파일을 긴 변 [maxLongEdge] 이하로 풀어 ui.Image 로.
Future<ui.Image> decodePhoto(String path, {required int maxLongEdge}) async {
  final bytes = await File(path).readAsBytes();
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  final desc = await ui.ImageDescriptor.encoded(buffer);
  final long = math.max(desc.width, desc.height);
  final scale = maxLongEdge > 0 && long > maxLongEdge ? maxLongEdge / long : 1.0;
  try {
    return await withRetries(() async {
      final codec = await desc.instantiateCodec(
        targetWidth: (desc.width * scale).round(),
        targetHeight: (desc.height * scale).round(),
      );
      try {
        return (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
    });
  } finally {
    desc.dispose();
    buffer.dispose();
  }
}

/// 사진의 바로 세운 크기 (풀지 않고 머리만 읽는다 — [decodePhoto] 와 같은 기준). 못 읽으면 null.
Future<Size?> photoSize(String path) async {
  try {
    final buffer = await ui.ImmutableBuffer.fromUint8List(await File(path).readAsBytes());
    final desc = await ui.ImageDescriptor.encoded(buffer);
    final size = Size(desc.width.toDouble(), desc.height.toDouble());
    desc.dispose();
    buffer.dispose();
    return size;
  } on Object {
    return null;
  }
}

/// ui.Image 에 LUT 를 끝까지(강도 1) 씌운 새 그림. 무거운 일은 Isolate 에서.
Future<ui.Image> bakeLut(ui.Image source, LutTable lut, {double amount = 1}) async {
  final (width, height) = (source.width, source.height);
  final data = await source.toByteData();
  if (data == null) throw StateError('픽셀을 읽지 못했어요');
  final rgba = data.buffer.asUint8List();
  // Isolate.run 결과는 Isolate.exit 로 복사 없이 돌아온다 (Flutter 동시성 문서).
  final out = await _applyInIsolate(rgba, lut, amount);
  final buffer = await ui.ImmutableBuffer.fromUint8List(out);
  final desc = ui.ImageDescriptor.raw(
    buffer,
    width: width,
    height: height,
    pixelFormat: ui.PixelFormat.rgba8888,
  );
  final codec = await desc.instantiateCodec();
  final frame = await codec.getNextFrame();
  codec.dispose();
  desc.dispose();
  buffer.dispose();
  return frame.image;
}

/// 같은 레시피를 캔버스에 그린다 (미리보기·저장 공통): 원본 → 필터(섞기) → 색 행렬 → 돌리기·뒤집기 → 자르기.
///
/// [size] 는 결과(자른 뒤) 칸. 자르기는 셰이더보다 앞인 여기서 끝낸다 — 톤 셰이더는 이미 잘린 그림만 받는다.
void paintRecipe(Canvas canvas, Size size, ui.Image base, ui.Image? filtered, LiveRecipe r) {
  withRecipeSpace(canvas, size, base.width, base.height, r, (dst) {
    canvas.saveLayer(dst, Paint()..colorFilter = ColorFilter.matrix(r.matrix));
    drawBent(canvas, base, dst, Paint()..filterQuality = FilterQuality.medium, r.bend);
    if (filtered != null && r.filterAmount > 0) {
      // 먼저 보여 주는 작은 필터 그림도 같은 자리에 맞춰 늘린다 (자기 크기 기준).
      drawBent(
        canvas,
        filtered,
        dst,
        Paint()
          ..filterQuality = FilterQuality.medium
          ..color = Color.fromRGBO(0, 0, 0, r.filterAmount),
        r.bend,
      );
    }
    canvas.restore();
  });
}

/// 원본 그림([baseW]×[baseH])을 레시피대로 놓을 자리 dst 를 정하고 [draw] 를 부른다:
/// 자르기 칸만큼 옮기고 → 가운데에서 돌리고·뒤집고 → 90° 단위가 아니면 빈 모서리가 안 보이게 키운다.
/// 원본 0~1 자리를 결과 칸으로 옮기는 계산은 [LiveRecipe.baseToOut] (같은 식, 시험이 대조).
void withRecipeSpace(
  Canvas canvas,
  Size size,
  int baseW,
  int baseH,
  LiveRecipe r,
  void Function(Rect dst) draw,
) {
  final rot = r.rotatedSize(baseW, baseH);
  final crop = r.cropFor(rot.w, rot.h);
  // 자르기 전 전체 그림이 차지할 칸. 잘린 칸이 [size] 를 꽉 채우게 늘리고, 자를 자리만큼 옮긴다.
  final full = Size(size.width / crop.w, size.height / crop.h);
  canvas
    ..save()
    ..clipRect(Offset.zero & size)
    ..translate(-crop.x * full.width, -crop.y * full.height)
    ..save()
    ..translate(full.width / 2, full.height / 2)
    ..rotate(r.angle * math.pi / 180)
    ..scale(r.flipH ? -1 : 1, r.flipV ? -1 : 1);
  // 돌린 뒤 가로세로가 바뀌면 원본 그리는 칸도 바꾼다.
  final w = r.swapsSides ? full.height : full.width;
  final h = r.swapsSides ? full.width : full.height;
  final cover = tiltCover(w, h, splitAngle(r.angle).tilt);
  draw(Rect.fromCenter(center: Offset.zero, width: w * cover, height: h * cover));
  canvas
    ..restore()
    ..restore();
}

/// 결과 칸 [size] 의 자리 → 원본 0~1: 돌리기·자르기를 거꾸로, 얼굴형으로 휜 것도 거꾸로
/// (휘기는 결과 → 원본 식이라 그대로 쓴다 — 큰 얼굴부터 휘었으니 거꾸로는 작은 얼굴부터).
Offset tapToBase(
  LiveRecipe r,
  List<FaceGeometry> faces,
  int baseW,
  int baseH,
  Size size,
  Offset p, {
  PushField? push,
}) {
  final b = r.outToBase(baseW, baseH, size, p);
  if (push == null && !hasWarp(faces, r.reshape, own: r.reshapeOwn)) return b;
  final s = Size(baseW.toDouble(), baseH.toDouble());
  var x = Offset(b.dx * baseW, b.dy * baseH);
  // 손으로 민 것이 맨 나중이라 거꾸로는 맨 먼저.
  if (push != null) x = push.source(x, w: s.width, h: s.height);
  for (final f in warpFaces(faces).reversed) {
    x = warpSource(x, orderedWarps(faceWarps(f, r.reshapeOwn.of(f, r.reshape), s)));
  }
  return Offset(x.dx / baseW, x.dy / baseH);
}

/// 화장 단계를 [size] 칸에 그린다 (미리보기·저장 공통, 톤·필터 다음·효과 앞). [baseW]×[baseH] 는 원본(바로 세운) 크기.
void paintRecipeMakeup(
  Canvas canvas,
  Size size,
  int baseW,
  int baseH,
  LiveRecipe r,
  List<FaceGeometry> faces, {
  PushField? push,
}) {
  if (!r.hasMakeup) return;
  final after = _pushWarps(push, baseW, baseH);
  final stage = MakeupStage();
  for (final f in faces) {
    addMakeup(
      stage,
      r.makeupOwn.of(f, r.makeup),
      [f],
      baseW: baseW,
      baseH: baseH,
      toOut: (x, y) => r.baseToOut(baseW, baseH, size, x, y),
      reshape: r.reshapeOwn.of(f, r.reshape),
      after: after,
    );
  }
  stage.paint(canvas, size);
}

List<LocalWarp> _pushWarps(PushField? push, int w, int h) => [
  if (push != null) FieldWarp(push, Size(w.toDouble(), h.toDouble())),
];

/// 얼굴 [f] 의 테두리를 결과 칸 [size] 의 길로 (돌리기·자르기·얼굴형까지 반영). [grow] 만큼 키운다.
Path facePath(
  LiveRecipe r,
  FaceGeometry f,
  int baseW,
  int baseH,
  Size size, {
  double grow = 1,
  PushField? push,
}) {
  final warps = [
    ...orderedWarps(
      faceWarps(f, r.reshapeOwn.of(f, r.reshape), Size(baseW.toDouble(), baseH.toDouble())),
    ),
    ..._pushWarps(push, baseW, baseH),
  ];
  final pts = [
    for (final p in f.oval)
      if (warpForward(Offset(p.dx * baseW, p.dy * baseH), warps) case final w)
        r.baseToOut(baseW, baseH, size, w.dx / baseW, w.dy / baseH),
  ];
  final c = FaceGeometry.meanOf(pts);
  // 테두리 점은 순서를 믿지 않는다 (FaceGeometry.oval) — 가운데에서 본 각도로 세운다.
  pts.sort((a, b) => (a - c).direction.compareTo((b - c).direction));
  return Path()..addPolygon([for (final p in pts) c + (p - c) * grow], true);
}

/// 톤 단계를 [w]×[h] 칸에 (미리보기·저장 공통): 모두에게 건 피부 값으로 칠하고, 따로 정한 얼굴은
/// 그 얼굴 자리만 제 값으로 덮는다 (테두리는 부드럽게, ADR 0037). [baseW]×[baseH] 는 원본(바로 세운) 크기.
void paintRecipeTone(
  Canvas canvas,
  ui.FragmentProgram program,
  ui.Image mid,
  ui.Image blur,
  LiveRecipe r,
  int w,
  int h, {
  required int baseW,
  required int baseH,
  ui.Image? curve,
  List<FaceGeometry> faces = const [],
  PushField? push,
}) {
  void tone(Skin skin) => paintTone(
    canvas,
    program,
    mid,
    blur,
    r.tone,
    w,
    h,
    skin: skin,
    finish: r.finish,
    curve: curve,
  );
  tone(r.skin);
  if (r.skinOwn.isEmpty) return;
  final size = Size(w.toDouble(), h.toDouble());
  for (final f in faces) {
    final mine = r.skinOwn.of(f, r.skin);
    if (!f.usable || mine == r.skin) continue;
    final path = facePath(r, f, baseW, baseH, size, grow: 1.08, push: push);
    final soft = path.getBounds().width * 0.06;
    final area = path.getBounds().inflate(soft * 3).intersect(Offset.zero & size);
    if (area.isEmpty) continue;
    canvas
      ..saveLayer(area, Paint())
      ..clipRect(area);
    tone(mine);
    canvas
      ..saveLayer(area, Paint()..blendMode = BlendMode.dstIn)
      ..drawPath(
        path,
        Paint()
          ..color = const Color(0xFFFFFFFF)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, soft),
      )
      ..restore()
      ..restore();
  }
}

/// 인물·배경 단계를 [size] 칸에 (미리보기·저장 공통, 화장 다음·효과 앞). [person] = 얼굴형·손으로 민 것까지 똑같이 휜 사람 지도.
/// [photo] 는 이 단계 앞까지 끝난 사진(색·톤·화장)을 다시 그리는 함수.
void paintRecipeDepth(
  Canvas canvas,
  Size size,
  int baseW,
  int baseH,
  LiveRecipe r,
  ui.Image? person,
  void Function(Canvas canvas) photo,
) {
  if (person == null || r.depth.isNone) return;
  paintDepth(
    canvas,
    size,
    r.depth,
    photo: photo,
    mask: (c, paint) =>
        withRecipeSpace(c, size, baseW, baseH, r, (dst) => drawBent(c, person, dst, paint, r.bend)),
  );
}

/// 효과 단계를 [size] 칸에 그린다 (미리보기·저장 공통). [base] 는 얼굴형까지 휜 원본 (빛번짐용).
void paintRecipeEffects(
  Canvas canvas,
  Size size,
  ui.Image base,
  LiveRecipe r, {
  List<SparklePoint> sparkles = const [],
  GrainTiles grain = noGrain,
  void Function(Canvas canvas)? result,
}) {
  paintEffects(
    canvas,
    size,
    r.effects,
    toOut: (x, y) => r.baseToOut(base.width, base.height, size, x, y),
    withBase: (c, layer, image) => withRecipeSpace(c, size, base.width, base.height, r, (dst) {
      c.saveLayer(dst.inflate(dst.longestSide * 0.05), layer);
      drawBent(c, base, dst, image, r.bend);
      c.restore();
    }),
    sparkles: sparkles,
    grain: grain,
    result: result,
  );
}

/// 효과까지 끝난 결과를 작게 (모자이크 칸의 색). 반짝이·그레인은 칸으로 뭉개면 사라지므로 뺀다.
ui.Picture _smallResult(
  ui.Image base,
  ui.Image? filtered,
  LiveRecipe r,
  int w,
  int h, {
  required ui.FragmentProgram? program,
  required (ui.Image, ui.Image)? tone,
  required ui.Image? curve,
  required List<FaceGeometry> faces,
  required PushField? push,
  required ui.Image? person,
}) => _record((c) {
  final size = Size(w.toDouble(), h.toDouble());
  void photo(Canvas c) {
    if (program != null && tone != null) {
      paintRecipeTone(
        c,
        program,
        tone.$1,
        tone.$2,
        r,
        w,
        h,
        curve: curve,
        faces: faces,
        baseW: base.width,
        baseH: base.height,
        push: push,
      );
    } else {
      paintRecipe(c, size, base, filtered, r);
    }
    paintRecipeMakeup(c, size, base.width, base.height, r, faces, push: push);
  }

  photo(c);
  paintRecipeDepth(c, size, base.width, base.height, r, person, photo);
  if (hasEffects(r.effects)) paintRecipeEffects(c, size, base, r);
});

/// 미리보기용 작은 결과 (그래픽 칩에서 바로).
ui.Image smallResultSync(
  ui.Image base,
  ui.Image? filtered,
  LiveRecipe r, {
  ui.FragmentProgram? program,
  ui.Image? curve,
  List<FaceGeometry> faces = const [],
  PushField? push,
  ui.Image? person,
}) {
  final out = r.outputSize(base.width, base.height);
  final (:w, :h) = mosaicSourceSize(out.w, out.h);
  final tone = r.hasTone && program != null ? toneInputsSync(base, filtered, r, w, h) : null;
  final pic = _smallResult(
    base,
    filtered,
    r,
    w,
    h,
    program: program,
    tone: tone,
    curve: curve,
    faces: faces,
    push: push,
    person: person,
  );
  final image = pic.toImageSync(w, h);
  pic.dispose();
  _dropPair(tone);
  return image;
}

/// 저장용 작은 결과: 다 그려질 때까지 기다린다.
Future<ui.Image> smallResult(
  ui.Image base,
  ui.Image? filtered,
  LiveRecipe r, {
  ui.FragmentProgram? program,
  ui.Image? curve,
  List<FaceGeometry> faces = const [],
  PushField? push,
  ui.Image? person,
}) async {
  final out = r.outputSize(base.width, base.height);
  final (:w, :h) = mosaicSourceSize(out.w, out.h);
  final tone = r.hasTone && program != null ? await toneInputs(base, filtered, r, w, h) : null;
  final pic = _smallResult(
    base,
    filtered,
    r,
    w,
    h,
    program: program,
    tone: tone,
    curve: curve,
    faces: faces,
    push: push,
    person: person,
  );
  final image = await pic.toImage(w, h);
  pic.dispose();
  _dropPair(tone);
  return image;
}

void _dropPair((ui.Image, ui.Image)? pair) {
  if (pair == null) return;
  pair.$1.dispose();
  if (!identical(pair.$1, pair.$2)) pair.$2.dispose();
}

/// 톤 셰이더 (shaders/live_tone.frag). 한 번만 읽는다. 못 읽으면 null (톤은 그리지 않고 나머지는 그대로).
Future<ui.FragmentProgram?> liveToneProgram() =>
    _toneProgram ??= ui.FragmentProgram.fromAsset('shaders/live_tone.frag')
        .then<ui.FragmentProgram?>((p) => p, onError: (Object _) => null);
Future<ui.FragmentProgram?>? _toneProgram;

/// 선명도용 흐림 세기: 그림 긴 변에 비례 (미리보기·저장 크기가 달라도 같은 느낌).
double clarityBlurSigma(int width, int height) => math.max(width, height) / 200;

/// 톤 단계 입력 그림 그리기: 레시피를 [w]×[h] 로 + (선명도면) 흐린 것. 미리보기·저장 공통.
void _drawMid(Canvas c, ui.Image base, ui.Image? filtered, LiveRecipe r, int w, int h) =>
    paintRecipe(c, Size(w.toDouble(), h.toDouble()), base, filtered, r);

void _drawBlur(Canvas c, ui.Image mid) {
  final sigma = clarityBlurSigma(mid.width, mid.height);
  c.drawImage(
    mid,
    Offset.zero,
    Paint()
      ..imageFilter = ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.clamp),
  );
}

ui.Picture _record(void Function(Canvas c) draw) {
  final rec = ui.PictureRecorder();
  draw(Canvas(rec));
  return rec.endRecording();
}

/// 미리보기용: 그래픽 칩에서 바로 (toImageSync).
(ui.Image mid, ui.Image blur) toneInputsSync(
  ui.Image base,
  ui.Image? filtered,
  LiveRecipe r,
  int w,
  int h,
) {
  final p1 = _record((c) => _drawMid(c, base, filtered, r, w, h));
  final mid = p1.toImageSync(w, h);
  p1.dispose();
  if (!r.needsBlur) return (mid, mid);
  final p2 = _record((c) => _drawBlur(c, mid));
  final blur = p2.toImageSync(w, h);
  p2.dispose();
  return (mid, blur);
}

/// 저장용: 다 그려질 때까지 기다린다 (toImage).
Future<(ui.Image mid, ui.Image blur)> toneInputs(
  ui.Image base,
  ui.Image? filtered,
  LiveRecipe r,
  int w,
  int h,
) async {
  final p1 = _record((c) => _drawMid(c, base, filtered, r, w, h));
  final mid = await p1.toImage(w, h);
  p1.dispose();
  if (!r.needsBlur) return (mid, mid);
  final p2 = _record((c) => _drawBlur(c, mid));
  final blur = await p2.toImage(w, h);
  p2.dispose();
  return (mid, blur);
}

/// 톤 셰이더를 돌린 횟수 (시험이 헛일을 안 하는지 센다).
@visibleForTesting
int tonePasses = 0;

/// 톤 셰이더로 [w]×[h] 칸을 칠한다 (미리보기·저장 공통).
/// 곡선이 있으면 [curve] = [curveImage] 로 만든 256×1 그림 ([finish] 의 곡선과 같은 표).
void paintTone(
  Canvas canvas,
  ui.FragmentProgram program,
  ui.Image mid,
  ui.Image blur,
  Tone t,
  int w,
  int h, {
  Skin skin = noSkin,
  Finish finish = noFinish,
  ui.Image? curve,
}) {
  tonePasses++;
  final useCurve = finish.curve != null && curve != null;
  final hsl = finish.hsl;
  final shader = program.fragmentShader()
    ..setFloat(0, w.toDouble())
    ..setFloat(1, h.toDouble())
    ..setFloat(2, t.highlights)
    ..setFloat(3, t.shadows)
    ..setFloat(4, t.vibrance)
    ..setFloat(5, t.clarity)
    ..setFloat(6, skin.smooth)
    ..setFloat(7, skin.texture)
    ..setFloat(8, skin.warmth)
    ..setFloat(9, skin.brightness)
    ..setFloat(10, skin.shine)
    ..setFloat(11, skin.detail)
    ..setFloat(12, useCurve ? 1 : 0)
    ..setFloat(13, hsl != null ? 1 : 0);
  // 색상 8 · 채도 8 · 밝기 8 → uHue0·uHue1·uSat0·uSat1·uLum0·uLum1 (각 vec4).
  for (var i = 0; i < 24; i++) {
    shader.setFloat(14 + i, hsl?[i] ?? 0);
  }
  shader
    ..setImageSampler(0, mid)
    ..setImageSampler(1, blur)
    // 곡선 표는 칸 사이를 곧게 이어 읽는다 (Dart finishOf 와 같은 식). 곡선이 없으면 읽지 않는 자리라 아무 그림.
    ..setImageSampler(2, useCurve ? curve : mid, filterQuality: FilterQuality.low);
  canvas.drawRect(Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), Paint()..shader = shader);
  shader.dispose();
}

/// 곡선 표(256칸 × r·g·b 바이트) → 256×1 그림 (바로 만든다 — 미리보기 그리기 중에도 쓸 수 있게).
ui.Image curveImage(Uint8List table) {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final paint = Paint()..isAntiAlias = false;
  for (var i = 0; i < 256; i++) {
    paint.color = Color.fromARGB(255, table[i * 3], table[i * 3 + 1], table[i * 3 + 2]);
    canvas.drawRect(Rect.fromLTWH(i.toDouble(), 0, 1, 1), paint);
  }
  final picture = recorder.endRecording();
  final image = picture.toImageSync(256, 1);
  picture.dispose();
  return image;
}

/// 편집기 미리보기 (네이티브 엔진이 없을 때). 계획이 바뀌면 바로 다시 그린다 — 필터를 바꿀 때만 한 번 굽는다.
class LivePhoto extends StatefulWidget {
  const new({
    super.key,
    required this.sourcePath,
    required this.plan,
    required this.luts,
    this.applyCrop = true,
    this.overlay,
    this.faces = const [],
    this.onTapBase,
    this.person,
    this.parts,
    this.ring,
    this.brush,
    this.decor,
    this.stickers,
    this.failed,
  });

  final String sourcePath;
  final RenderPlan plan;
  final LutCache luts;

  /// false 면 자르기 없이 전체 그림 (자르기 틀을 고르는 동안).
  final bool applyCrop;

  /// 그림 칸 위에 꼭 맞게 얹는 것 (자르기 틀). 그림이 차지한 칸 크기 그대로 받는다.
  final Widget Function(BuildContext context, DecorSpace space)? overlay;

  /// 이 사진에서 찾은 얼굴 (0~1). 비어 있으면 얼굴형은 그리지 않는다.
  final List<FaceGeometry> faces;

  /// 사람 지도 (불투명 회색, person_store.dart). null 이면 인물·배경 단계는 그리지 않는다. 받은 쪽이 복사해 쓴다.
  final ui.Image? person;

  /// 이 사진에서 잰 머리카락·목 (live_tint.dart). null 이면 염색·목 톤은 그리지 않는다.
  final FaceParts? parts;

  /// 사진을 누르면 그 자리를 원본 0~1 로 알려 준다 (잡티 붓). null 이면 누르기를 받지 않는다.
  final ValueChanged<Offset>? onTapBase;

  /// 테두리로 잠깐 보여 줄 얼굴 (여러 명 중 방금 고른 사람, ADR 0037). null 이면 없음.
  final FaceGeometry? ring;

  /// 손으로 다듬는 붓 (push_layer.dart). null 이면 손가락을 받지 않는다.
  final PushBrush? brush;

  /// 글자·스티커를 만지는 층 (decor_stage.dart). null 이면 그리기만. 이 폴더는 화면 코드를 모른다
  /// (그리기만 떼어 내 맥 그래픽에서 돌린다, tool/device/gpu_probe).
  final Widget Function(DecorSpace space, List<Placed> layers)? decor;

  /// 풀어 둔 스티커 그림 (기본 = 앱 전체가 함께 쓰는 것).
  final StickerImages? stickers;

  /// 사진을 끝내 못 풀었을 때 보일 것 (받은 함수를 부르면 다시 푼다). null 이면 빈 자리.
  final Widget Function(BuildContext context, VoidCallback retry)? failed;

  /// 미리보기 긴 변 상한. 폰 화면 사진 칸(긴 변 ~1300 물리 픽셀)보다 조금 크게 — 필터를 바꿀 때 굽는 시간이 픽셀 수에 비례한다.
  static const previewLongEdge = 1400;

  /// 필터를 바꿀 때·막대를 끄는 동안 쓰는 작은 그림의 긴 변.
  static const int quickLongEdge = 480;

  /// 막대를 끄는 동안 화면에 굳히는 그림의 긴 변 상한. 밑그림이 [quickLongEdge] 라 이보다 커도 더 또렷하지 않다.
  static const double quickBakeEdge = quickLongEdge * 2.0;

  /// 톤·얼굴형 막대가 멈추고 이만큼 지나면 선명한 그림으로 다시 그린다.
  static const toneSettle = Duration(milliseconds: 200);

  /// 사진을 푸는 데 이만큼 넘게 걸리면 도는 표시를 보인다 (보통은 그 전에 뜬다).
  static const slowOpen = Duration(milliseconds: 700);

  @override
  State<LivePhoto> createState() => _LivePhotoState();
}

class _LivePhotoState extends State<LivePhoto> {
  ui.Image? _base;
  ui.Image? _small;
  ui.Image? _filtered;
  ui.Image? _filteredSmall;
  String? _filteredFor;
  bool _failed = false;
  bool _slow = false;
  Timer? _slowTimer;
  VoidCallback? _letGo;
  int _gen = 0;
  ui.FragmentProgram? _program;
  ui.FragmentProgram? _warpProgram;

  // 염색·목 톤 겹 (색마다 그대로·필터까지)과, 그 겹을 얹은 그림 (원본·작은 그림·필터 각각).
  Map<String, (ui.Image, ui.Image?)> _layers = const {};
  String? _layersFor;
  final _mixes = <int, _Mixed>{};

  // 잡티를 지운 그림 (원본·작은 그림·필터 각각, 같은 그림·같은 자리면 다시 안 만든다).
  final _heals = <int, _Healed>{};

  // 얼굴형으로 휜 그림 (원본·필터 각각, 같은 입력이면 다시 안 만든다).
  _Warped? _warpBase;
  _Warped? _warpFiltered;

  // 사람 지도 (창고 그림의 복사본)와 얼굴형으로 휜 것.
  ui.Image? _person;
  _Warped? _warpPerson;

  // 손으로 다듬은 그물과, 그 그물로 옮긴 그림 (원본·필터 각각).
  final _field = PushFieldCache();
  final _pushed = <int, _Pushed>{};

  /// 지금 긋고 있는 획 (손을 떼면 편집 기록으로).
  PushStroke? _stroke;

  // 톤 단계 입력 (레시피가 같으면 다시 안 만든다).
  LiveRecipe? _toneFor;
  ui.Image? _toneFiltered;
  ui.Image? _toneSource;
  (ui.Image, ui.Image)? _toneImages;

  // 톤까지 끝난 사진 (그 위에 화장·효과·배경 흐림을 섞을 때 — 섞는 쪽이 바뀌어도 톤 셰이더를 다시 안 돌린다).
  final _toned = _Toned();

  // 효과 단계: 반짝이 자리(찾은 출처·얼굴 기준) · 그레인 무늬.
  List<SparklePoint> _sparkles = const [];
  String? _sparklesFor;

  // 날짜 도장에 찍을 촬영일 (사진마다 한 번 읽는다).
  DateTime? _date;
  String? _dateFor;
  GrainTiles _grain = noGrain;

  // 모자이크 칸 그림 (보정이 바뀌거나 새 칸 크기가 나오면 다시).
  MosaicTiles _tiles = const {};
  (ui.Image, ui.Image?, LiveRecipe, ui.Image?, PushField?, int, ui.Image?, List<FaceGeometry>)?
  _tilesFor;

  // 곡선 표 그림 (곡선 값이 바뀔 때만 새로). 바꾼 뒤 옛 그림은 다음 화면이 그려진 다음에 놓는다
  // (그리던 그림이 놓인 그림을 읽지 않게).
  ui.Image? _curveImage;
  String? _curveKey;

  // 밑그림을 다시 만드는 막대를 끄는 중이면 작은 그림으로 (손을 떼고 [LivePhoto.toneSettle] 뒤 선명하게).
  Object? _lastTone;
  bool _quickTone = false;
  Timer? _settle;

  // 앱이 뒤에 있는 동안 그래픽 칩에서 바로 만든 그림은 비어 있을 수 있다 → 돌아오면 다 버리고 다시 만든다.
  late final AppLifecycleListener _life;
  bool _wasAway = false;
  int _epoch = 0;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(
      onHide: () => _wasAway = true,
      onResume: () {
        if (!_wasAway) return;
        _wasAway = false;
        setState(_forget);
        unawaited(_shrink(_gen));
      },
    );
    _person = widget.person?.clone();
    unawaited(_load());
    unawaited(
      liveToneProgram().then((p) {
        if (mounted) setState(() => _program = p);
      }),
    );
    unawaited(
      liveWarpProgram().then((p) {
        if (mounted) setState(() => _warpProgram = p);
      }),
    );
    unawaited(
      grainFor(allGrain).then((g) {
        if (mounted) setState(() => _grain = g);
      }),
    );
  }

  /// 반짝이를 그려야 하면 작은 그림에서 자리를 한 번 찾는다 (출처·얼굴이 바뀔 때만 다시).
  Future<void> _ensureDate() async {
    final path = widget.sourcePath;
    if (_dateFor == path) return;
    _dateFor = path;
    final d = await photoDate(path);
    if (!mounted || _dateFor != path) return;
    setState(() => _date = d);
  }

  Future<void> _ensureSparkles(Effects e) async {
    final path = widget.sourcePath;
    if (e.sparkle <= 0) return;
    final key = '${e.sparkleSource}|${identityHashCode(widget.faces)}|$path';
    if (key == _sparklesFor) return;
    _sparklesFor = key;
    // 저장기와 똑같이 파일에서 그 크기로 풀어야 같은 자리를 고른다 (줄인 그림에서 찾으면 저장본과 달라진다).
    final (Uint8List, int, int)? px;
    try {
      final small = await decodePhoto(path, maxLongEdge: sparkleSearchLongEdge);
      try {
        px = await sparkleSearchPixels(small);
      } finally {
        small.dispose();
      }
    } on Object {
      return;
    }
    if (px == null || !mounted || _sparklesFor != key) return;
    final found = findSparkles(px.$1, px.$2, px.$3, source: e.sparkleSource, faces: widget.faces);
    setState(() => _sparkles = found);
  }

  StickerImages get _stickers => widget.stickers ?? stickerImages;

  /// 새로 얹은 스티커 그림을 풀고, 다 풀리면 다시 그린다.
  Future<void> _ensureStickers(List<Placed> layers) async {
    if (await _stickers.load(layers) && mounted) setState(() {});
  }

  /// 모자이크 칸 그림. 획만 늘 때는(같은 칸 크기) 만든 것을 다시 쓴다.
  MosaicTiles _mosaic(
    ui.Image source,
    ui.Image? filtered,
    LiveRecipe r,
    PushField? field,
    List<MosaicStroke> strokes,
    ui.Image? person,
  ) {
    if (strokes.isEmpty) {
      _dropTiles();
      return const {};
    }
    final curve = r.finish.curve == null ? null : _curve(r.finish);
    final old = _tilesFor;
    final fresh =
        old != null &&
        identical(old.$1, source) &&
        identical(old.$2, filtered) &&
        _RecipePainter.same(old.$3, r) &&
        old.$3.finish.key == r.finish.key &&
        old.$3.makeup == r.makeup &&
        old.$3.makeupOwn == r.makeupOwn &&
        old.$3.effects == r.effects &&
        identical(old.$4, curve) &&
        identical(old.$5, field) &&
        old.$6 == (field?.version ?? 0) &&
        old.$3.depth == r.depth &&
        identical(old.$7, person) &&
        // 얼굴은 사진보다 늦게 찾힌다 — 그때 화장이 칠해진 색으로 다시.
        identical(old.$8, widget.faces) &&
        strokes.every(
          (s) =>
              s.mode == MosaicMode.erase ||
              _tiles.containsKey((s.cells, s.mode == MosaicMode.blur)),
        );
    if (fresh) return _tiles;
    _dropTiles();
    final small = smallResultSync(
      source,
      filtered,
      r,
      program: _program,
      curve: curve,
      faces: widget.faces,
      push: field,
      person: person,
    );
    final out = r.outputSize(source.width, source.height);
    final size = Size(out.w.toDouble(), out.h.toDouble());
    _tiles = mosaicTilesSync(small, strokes, size, _spaceOf(r, source, size).unit);
    small.dispose();
    _tilesFor = (source, filtered, r, curve, field, field?.version ?? 0, person, widget.faces);
    return _tiles;
  }

  static DecorSpace _spaceOf(LiveRecipe r, ui.Image base, Size outer, {Frame? frame}) =>
      DecorSpace(recipe: r, baseW: base.width, baseH: base.height, outer: outer, frame: frame);

  void _dropTiles() {
    final old = _tiles;
    _tiles = const {};
    _tilesFor = null;
    if (old.isEmpty) return;
    // 그리던 그림이 놓인 그림을 읽지 않게 다음 화면이 그려진 뒤에.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final i in old.values) {
        i.dispose();
      }
    });
  }

  ui.Image? _curve(Finish f) {
    final table = f.curve;
    if (table == null) return null;
    final key = f.key;
    if (key == _curveKey && _curveImage != null) return _curveImage;
    final old = _curveImage;
    if (old != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
    _curveKey = key;
    return _curveImage = curveImage(table);
  }

  @override
  void dispose() {
    _life.dispose();
    _settle?.cancel();
    _slowTimer?.cancel();
    _letGo?.call();
    _forget();
    _base?.dispose();
    _small?.dispose();
    _filtered?.dispose();
    _filteredSmall?.dispose();
    _person?.dispose();
    for (final (a, b) in _layers.values) {
      a.dispose();
      b?.dispose();
    }
    super.dispose();
  }

  /// 만들어 둔 그림을 모두 버린다. 다음에 그릴 때 원본에서 다시 만든다.
  void _forget() {
    _epoch++;
    _curveImage?.dispose();
    _curveImage = null;
    _curveKey = null;
    _toned.drop();
    _dropTone();
    _dropTiles();
    _warpBase?.dispose();
    _warpBase = null;
    _warpFiltered?.dispose();
    _warpFiltered = null;
    _warpPerson?.dispose();
    _warpPerson = null;
    for (final m in _mixes.values) {
      m.dispose();
    }
    _mixes.clear();
    for (final h in _heals.values) {
      h.dispose();
    }
    _heals.clear();
    for (final p in _pushed.values) {
      p.dispose();
    }
    _pushed.clear();
  }

  void _noteTone(Object tone) {
    if (_lastTone != null && tone != _lastTone) {
      _quickTone = true;
      _settle?.cancel();
      _settle = Timer(LivePhoto.toneSettle, () {
        if (mounted) setState(() => _quickTone = false);
      });
    }
    _lastTone = tone;
  }

  void _dropTone() {
    final t = _toneImages;
    if (t != null) {
      t.$1.dispose();
      if (!identical(t.$1, t.$2)) t.$2.dispose();
    }
    _toneImages = null;
    _toneFor = null;
  }

  /// 염색·목 톤을 얹은 그림. 얹을 게 없으면 [image] 그대로. 세기만 바뀌면 겹은 다시 굽지 않는다.
  ui.Image _mixed(ui.Image image, List<Tint> tints, int slot, {bool filtered = false}) {
    final layers = [
      for (final t in tints)
        if (_layers[t.key] case final l?) (filtered ? l.$2 ?? l.$1 : l.$1, t.amount),
    ];
    final old = _mixes[slot];
    if (old != null && identical(old.source, image) && listEquals(old.layers, layers)) {
      return old.image;
    }
    if (old != null) WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    _mixes.remove(slot);
    if (layers.isEmpty) return image;
    return (_mixes[slot] = _Mixed(image, layers, mixTintsSync(image, layers))).image;
  }

  void _setLayers(Map<String, (ui.Image, ui.Image?)> next) {
    final old = _layers;
    _layers = next;
    if (old.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final (a, b) in old.values) {
        a.dispose();
        b?.dispose();
      }
    });
  }

  /// 고른 색의 겹을 굽는다: 작은 그림으로 바로 보여 주고, 선명한 것이 구워지면 바꾼다.
  Future<void> _ensureTints() async {
    final (base, parts) = (_base, widget.parts);
    final r = LiveRecipe.from(widget.plan);
    if (base == null) return;
    if (parts == null || r.tints.isEmpty) {
      _layersFor = null;
      if (_layers.isNotEmpty) setState(() => _setLayers(const {}));
      return;
    }
    final keys = [for (final t in r.tints) t.key];
    final want =
        '${keys.join('+')}|${r.filterId}|${identityHashCode(parts)}|${identityHashCode(base)}';
    if (want == _layersFor) return;
    _layersFor = want;
    try {
      final filter = switch (r.filterId) {
        final id? => await widget.luts.table(id, photo: widget.sourcePath),
        null => null,
      };
      for (final from in [?_small, base]) {
        final next = <String, (ui.Image, ui.Image?)>{};
        for (final key in keys) {
          if (await tintPair(from, parts, key, filter) case final pair?) next[key] = pair;
        }
        if (!mounted || _layersFor != want) {
          for (final (a, b) in next.values) {
            a.dispose();
            b?.dispose();
          }
          return;
        }
        setState(() => _setLayers(next));
      }
    } on Object {
      // 못 구우면 원래 머리색 그대로 (오류 화면 없이). 다음에 바뀌면 다시 해 본다.
      if (mounted && _layersFor == want) _layersFor = null;
    }
  }

  /// 잡티·주름을 고친 그림. 할 게 없으면 [image] 그대로. [slot] 마다(원본·작은 그림·필터) 하나씩 기억한다.
  /// 필터 그림도 같은 자리를 지운다 — 지우기는 둘레 피부 평균이라 필터 앞·뒤 차이가 눈에 안 띈다 (저장은 원본에서 지우고 굽는다).
  ui.Image _healed(ui.Image image, RestoreJob job, int slot) {
    final old = _heals[slot];
    if (job.isEmpty) {
      if (old != null) {
        _drop(old);
        _heals.remove(slot);
      }
      return image;
    }
    if (old != null && identical(old.source, image) && old.job == job) {
      return old.image;
    }
    if (old != null) _drop(old);
    final made = _Healed(image, job, healImageSync(image, job));
    _heals[slot] = made;
    return made.image;
  }

  /// 옛 그림은 다음 화면이 그려진 뒤에 놓는다 (그리던 그림이 놓인 그림을 읽지 않게).
  void _drop(_Healed h) => WidgetsBinding.instance.addPostFrameCallback((_) => h.dispose());

  /// 얼굴형으로 휜 그림. 휠 게 없으면 [image] 그대로. 같은 그림·같은 값·같은 얼굴이면 만든 걸 다시 쓴다.
  ui.Image _warped(
    ui.Image image,
    Reshape v,
    Own<Reshape> own,
    _Warped? Function() get,
    void Function(_Warped?) set,
  ) {
    final program = _warpProgram;
    if (program == null || !hasWarp(widget.faces, v, own: own)) {
      get()?.dispose();
      set(null);
      return image;
    }
    final old = get();
    if (old != null &&
        identical(old.source, image) &&
        old.reshape == v &&
        old.own == own &&
        identical(old.faces, widget.faces)) {
      return old.image;
    }
    old?.dispose();
    final made = _Warped(
      image,
      v,
      own,
      widget.faces,
      warpImageSync(program, image, widget.faces, v, own: own),
    );
    set(made);
    return made.image;
  }

  /// 손으로 다듬은 그림. 민 게 없으면 [image] 그대로. 획이 늘 때만 다시 만든다.
  ui.Image _push(ui.Image image, PushField? field, int slot) {
    final old = _pushed[slot];
    if (field == null) {
      if (old != null) WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
      _pushed.remove(slot);
      return image;
    }
    if (old != null &&
        identical(old.source, image) &&
        identical(old.field, field) &&
        old.version == field.version) {
      return old.image;
    }
    if (old != null) WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    return (_pushed[slot] = _Pushed(
      image,
      field,
      field.version,
      pushImageSync(image, field),
    )).image;
  }

  /// 톤이 있으면 셰이더 입력 그림을 바로(sync) 만든다. 톤 값만 바뀌면 만든 그림을 다시 쓰고 셰이더만 다시 돈다.
  /// [source] 는 이미 얼굴형까지 휜 그림 (막대를 끄는 동안엔 작은 그림).
  (ui.Image, ui.Image)? _tone(ui.Image source, ui.Image? filtered, LiveRecipe r) {
    final program = _program;
    if (!r.hasTone || program == null) return null;
    if (_toneImages != null &&
        _toneFor != null &&
        identical(_toneSource, source) &&
        _RecipePainter.sameBase(_toneFor!, r) &&
        identical(_toneFiltered, filtered)) {
      return _toneImages;
    }
    _dropTone();
    final out = r.outputSize(source.width, source.height);
    final made = toneInputsSync(source, filtered, r, out.w, out.h);
    _toneImages = made;
    _toneFor = r;
    _toneFiltered = filtered;
    _toneSource = source;
    return made;
  }

  @override
  void didUpdateWidget(LivePhoto old) {
    super.didUpdateWidget(old);
    // 긋는 중에 다른 손가락으로 도구를 바꿨다 → 끝내지 못한 획은 버린다 (기록에 없는 획이 화면에만 남지 않게).
    if (widget.brush == null) _stroke = null;
    final person = widget.person;
    if (person == null ? _person != null : !(_person?.isCloneOf(person) ?? false)) {
      _swap(() => _person, (i) => _person = i, person?.clone());
    }
    if (old.sourcePath != widget.sourcePath) {
      unawaited(_load());
    } else {
      unawaited(_ensureFilter());
      unawaited(_ensureTints());
    }
  }

  Future<void> _load() async {
    final gen = ++_gen;
    final path = widget.sourcePath;
    _letGo?.call();
    _letGo = openPhotos.keep(path);
    _failed = false;
    _slow = false;
    // 앞 사진은 바로 치운다 — 새 사진이 늦거나 안 열려도 다른 사진을 보여 주지 않는다.
    _swap(() => _base, (i) => _base = i, null);
    _swap(() => _small, (i) => _small = i, null);
    _swap(() => _filtered, (i) => _filtered = i, null);
    _swap(() => _filteredSmall, (i) => _filteredSmall = i, null);
    _filteredFor = null;
    _setLayers(const {});
    _layersFor = null;
    _slowTimer?.cancel();
    _slowTimer = Timer(LivePhoto.slowOpen, () {
      if (mounted && gen == _gen) setState(() => _slow = true);
    });
    try {
      final image = await openPhotos.take(path);
      if (!mounted || gen != _gen) return image.dispose();
      _slowTimer?.cancel();
      setState(() => _base = image);
    } on Object {
      if (!mounted || gen != _gen) return;
      _slowTimer?.cancel();
      return setState(() => _failed = true);
    }
    // 작은 그림은 막대를 끄는 동안만 쓴다. 사진부터 보여 준다.
    await _shrink(gen);
    if (!mounted || gen != _gen) return;
    await _ensureFilter();
    unawaited(_ensureTints());
    unawaited(_prefetch(gen));
  }

  /// 풀어 둔 사진을 줄여 작은 그림을 만든다 (파일을 또 풀지 않는다).
  Future<void> _shrink(int gen) async {
    final base = _base;
    if (base == null) return;
    try {
      final k = math.min(1, LivePhoto.quickLongEdge / math.max(base.width, base.height));
      final (w, h) = ((base.width * k).round(), (base.height * k).round());
      final pic = _record(
        (c) => c.drawImageRect(
          base,
          Rect.fromLTWH(0, 0, base.width.toDouble(), base.height.toDouble()),
          Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
          Paint()..filterQuality = FilterQuality.medium,
        ),
      );
      final small = await pic.toImage(w, h);
      pic.dispose();
      if (!mounted || gen != _gen) return small.dispose();
      setState(() => _swap(() => _small, (i) => _small = i, small));
    } on Object {
      // 없으면 선명한 그림으로만 그린다.
    }
  }

  /// 옛 그림은 다음 화면이 그려진 뒤에 놓는다 (그리던 그림이 놓인 그림을 읽지 않게).
  void _swap(ui.Image? Function() get, void Function(ui.Image?) set, ui.Image? next) {
    final old = get();
    if (old != null) WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    set(next);
  }

  /// 사진이 뜬 뒤 필터 표를 하나씩 미리 읽어 둔다 — 처음 고르는 필터도 표 읽는 시간(~0.1초) 없이 바로.
  Future<void> _prefetch(int gen) async {
    for (final f in FilterShelf.shown) {
      if (!mounted || gen != _gen) return;
      try {
        await widget.luts.table(f.id);
      } on Object {
        // 못 읽은 필터는 고를 때 다시 시도한다.
      }
    }
  }

  Future<void> _ensureFilter() async {
    final base = _base;
    final id = LiveRecipe.from(widget.plan).filterId;
    if (base == null || id == null || id == _filteredFor) return;
    _filteredFor = id;
    final gen = _gen;
    bool stale() => !mounted || gen != _gen || _filteredFor != id;
    try {
      final lut = await widget.luts.table(id, photo: widget.sourcePath);
      // 먼저 작은 그림으로 바로 보여 주고(수십 ms), 선명한 그림이 구워지면 바꾼다 — 필터 바꿀 때 멈칫 줄이기.
      final small = _small;
      if (small != null) {
        final quick = await bakeLut(small, lut);
        if (stale()) return quick.dispose();
        setState(() {
          _swap(() => _filtered, (i) => _filtered = i, quick);
          _swap(() => _filteredSmall, (i) => _filteredSmall = i, quick.clone());
        });
      }
      final baked = await bakeLut(base, lut);
      if (stale()) return baked.dispose();
      setState(() {
        _swap(() => _filtered, (i) => _filtered = i, baked);
        // 작은 그림 없이 구웠으면 앞 필터의 작은 것이 남지 않게.
        if (small == null) _swap(() => _filteredSmall, (i) => _filteredSmall = i, null);
      });
    } on Object {
      // 필터를 못 구우면 원본을 그대로 보여 준다 (오류 화면 없이).
      if (stale()) return;
      setState(() {
        _swap(() => _filtered, (i) => _filtered = i, null);
        _swap(() => _filteredSmall, (i) => _filteredSmall = i, null);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final base = _base;
    // 사진을 푸는 동안은 빈 자리 (보통 한순간이다). 오래 걸리면 도는 표시, 못 풀었으면 [LivePhoto.failed].
    if (base == null) {
      return SizedBox.expand(
        key: ValueKey(_failed ? 'live.failed' : 'live.loading'),
        child: _failed
            ? widget.failed?.call(context, () => setState(() => unawaited(_load())))
            : _slow
            ? const Center(child: CircularProgressIndicator())
            : null,
      );
    }
    final r = LiveRecipe.from(widget.plan, crop: widget.applyCrop);
    final out = r.outputSize(base.width, base.height);
    final photo = Size(out.w.toDouble(), out.h.toDouble());
    final paper = framedSize(r.frame, photo);
    _noteTone((
      (r.tone, r.skin, r.reshape, r.heal, r.skinOwn, r.reshapeOwn),
      // 밝기·필터 세기·기울기는 톤 셰이더의 밑그림과 흐린 그림까지 새로 만들 때만 (톤이 없으면 그냥 그려도 가볍다).
      r.hasTone ? (Object.hashAll(r.matrix), r.filterAmount, r.angle, r.bend) : null,
    ));
    // 잡티 → 얼굴형 → 톤 순서 (저장기와 같은 순서). 막대를 끄는 동안은 작은 그림으로 — 손 떼면 선명한 그림.
    final job = r.heal.jobFor(widget.faces);
    final small = _quickTone ? _small : null;
    final smallFilter = small == null ? null : _filteredSmall;
    final rawFiltered = r.filterId == _filteredFor ? smallFilter ?? _filtered : null;
    // 긋고 있는 획은 붓에 따라 밀기 또는 모자이크.
    final hide = widget.brush?.mosaic;
    final pen = widget.brush?.draw;
    final drawn = [...r.draw, if ((pen, _stroke) case (final f?, final s?)) f(s)];
    final hidden = [...r.mosaic, if ((hide, _stroke) case (final f?, final s?)) f(s)];
    // 펜·모자이크로 긋는 획은 사진을 밀지 않는다.
    final pushing = hide == null && pen == null ? _stroke : null;
    final field = _field.of([...r.push, ?pushing], base.width, base.height);
    final warped = _warped(
      small != null
          ? _healed(_mixed(small, r.tints, 1), job, 1)
          : _healed(_mixed(base, r.tints, 0), job, 0),
      r.reshape,
      r.reshapeOwn,
      () => _warpBase,
      (w) => _warpBase = w,
    );
    final source = _push(warped, field, 0);
    final warpedFilter = rawFiltered == null
        ? null
        : _warped(
            smallFilter != null
                ? _healed(_mixed(rawFiltered, r.tints, 3, filtered: true), job, 3)
                : _healed(_mixed(rawFiltered, r.tints, 2, filtered: true), job, 2),
            r.reshape,
            r.reshapeOwn,
            () => _warpFiltered,
            (w) => _warpFiltered = w,
          );
    final filtered = warpedFilter == null ? null : _push(warpedFilter, field, 1);
    final tone = _tone(source, filtered, r);
    final program = _program;
    final effects = hasEffects(r.effects);
    final makeup = r.hasMakeup && widget.faces.isNotEmpty;
    if (r.effects.sparkle > 0) unawaited(_ensureSparkles(r.effects));
    if (r.stamp != null) unawaited(_ensureDate());
    if (r.decor.isNotEmpty) unawaited(_ensureStickers(r.decor));
    // 사람 지도도 사진과 똑같이 휜다 (얼굴을 줄이면 배경과의 경계도 같이 움직인다).
    final rawPerson = r.depth.isNone ? null : _person;
    final person = rawPerson == null
        ? null
        : _push(
            _warped(rawPerson, r.reshape, r.reshapeOwn, () => _warpPerson, (w) => _warpPerson = w),
            field,
            2,
          );
    final tiles = _mosaic(source, filtered, r, field, hidden, person);
    final date = _dateFor == widget.sourcePath ? _date : null;
    // 위에 섞는 것이 있으면 사진을 여러 번 다시 그린다 → 톤 셰이더는 한 번만 돌리고 그 그림을 쓴다.
    final blended = effects || makeup || person != null;
    if (!blended) _toned.drop();
    final under = tone != null && program != null
        ? _TonePainter(
            program,
            tone.$1,
            tone.$2,
            r,
            _curve(r.finish),
            faces: widget.faces,
            baseW: base.width,
            baseH: base.height,
            push: field,
            toned: blended ? _toned : null,
          )
        : _RecipePainter(source, filtered, r);
    final content = Stack(
      fit: StackFit.expand,
      children: [
        Baked(
          key: const ValueKey('editor.live.baked'),
          pixelWidth: out.w,
          maxEdge: small == null ? RenderBaked.maxLongEdge : LivePhoto.quickBakeEdge,
          epoch: _epoch,
          child: CustomPaint(
            key: const ValueKey('editor.live'),
            painter: under,
            foregroundPainter: blended
                ? _EffectsPainter(
                    source,
                    r,
                    _sparkles,
                    _grain,
                    faces: makeup ? widget.faces : const [],
                    effects: effects,
                    push: field,
                    under: under,
                    person: person,
                  )
                : null,
          ),
        ),
        // 획을 긋는 동안 점 하나마다 바뀌는 것은 따로 굳힌다 — 아래 사진의 피부·화장·효과를 다시 그리지 않게.
        if (hidden.isNotEmpty || drawn.isNotEmpty || (r.stamp != null && date != null))
          Baked(
            key: const ValueKey('editor.live.over'),
            pixelWidth: out.w,
            epoch: _epoch,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (hidden.isNotEmpty)
                  CustomPaint(
                    key: const ValueKey('editor.live.mosaic'),
                    painter: _MosaicPainter(r, hidden, tiles, base.width, base.height),
                  ),
                if ((r.stamp, date) case (final stamp?, final day?))
                  IgnorePointer(
                    child: CustomPaint(
                      key: const ValueKey('editor.live.stamp'),
                      painter: _StampPainter(stamp, day),
                    ),
                  ),
                if (drawn.isNotEmpty)
                  IgnorePointer(
                    child: CustomPaint(
                      key: const ValueKey('editor.live.draw'),
                      painter: _DrawPainter(r, drawn, base.width, base.height),
                    ),
                  ),
              ],
            ),
          ),
        if (widget.ring case final f?)
          _FaceRing(
            key: ValueKey('editor.live.ring.${faceIdOf(f)}'),
            recipe: r,
            face: f,
            baseW: base.width,
            baseH: base.height,
          ),
        if (widget.brush case final brush?)
          PushLayer(
            key: const ValueKey('editor.live.push'),
            brush: brush,
            recipe: r,
            baseW: base.width,
            baseH: base.height,
            onChanged: (s) => setState(() => _stroke = s),
            onDone: (s) {
              // 편집 기록에 들어간 계획이 같은 프레임에 내려온다 — 그림이 번쩍이지 않는다.
              setState(() => _stroke = null);
              brush.onStroke(s);
            },
          ),
        if (widget.overlay case final overlay?)
          LayoutBuilder(
            builder: (context, box) => overlay(context, _spaceOf(r, base, box.biggest)),
          ),
        if (widget.onTapBase case final onTap?)
          LayoutBuilder(
            builder: (context, box) => GestureDetector(
              key: const ValueKey('editor.live.tap'),
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) => onTap(
                tapToBase(
                  r,
                  widget.faces,
                  base.width,
                  base.height,
                  box.biggest,
                  d.localPosition,
                  push: field,
                ),
              ),
            ),
          ),
      ],
    );
    return Center(
      child: AspectRatio(
        aspectRatio: paper.width / paper.height,
        child: Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.none,
          children: [
            if (r.frame case final f?)
              CustomPaint(
                key: const ValueKey('editor.live.frame'),
                painter: _FramePainter(f, photo, front: false),
              ),
            // 프레임이 있으면 사진은 종이 안쪽 칸에. 사진 위에서 일어나는 일(붓·누르기)은 전부 이 칸 기준이다.
            CustomSingleChildLayout(delegate: _PhotoSlot(r.frame, photo), child: content),
            if (r.frame case final f?)
              IgnorePointer(child: CustomPaint(painter: _FramePainter(f, photo, front: true))),
            // 흰 종이가 흰 화면에 묻히지 않게 끝을 알려 주는 가는 줄 (저장되지 않는다).
            if (r.frame != null)
              IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(border: Border.all(color: const Color(0x33808080))),
                ),
              ),
            if (r.decor.isNotEmpty)
              IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(
                    key: const ValueKey('editor.live.decor'),
                    painter: _DecorPainter(r, base.width, base.height, _stickers, [
                      for (final p in r.decor)
                        if (p.layer.sticker case final id?) _stickers[id] != null,
                    ]),
                  ),
                ),
              ),
            if (widget.decor case final stage?)
              LayoutBuilder(
                builder: (context, box) =>
                    stage(_spaceOf(r, base, box.biggest, frame: r.frame), r.decor),
              ),
          ],
        ),
      ),
    );
  }
}

/// 종이 안에서 사진이 놓이는 칸.
class _PhotoSlot extends SingleChildLayoutDelegate {
  const new(this.frame, this.photo);

  final Frame? frame;
  final Size photo;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.tight(photoIn(frame, photo, constraints.biggest).size);

  @override
  Offset getPositionForChild(Size size, Size childSize) => photoIn(frame, photo, size).topLeft;

  @override
  bool shouldRelayout(_PhotoSlot old) => old.frame != frame || old.photo != photo;
}

class _FramePainter extends CustomPainter {
  const new(this.frame, this.photo, {required this.front});

  final Frame frame;
  final Size photo;
  final bool front;

  @override
  void paint(Canvas canvas, Size size) {
    final inner = photoIn(frame, photo, size);
    front
        ? paintFrameFront(canvas, size, inner, frame)
        : paintFrameBack(canvas, size, inner, frame);
  }

  @override
  bool shouldRepaint(_FramePainter old) => old.frame != frame || old.photo != photo;
}

class _MosaicPainter extends CustomPainter {
  const new(this.recipe, this.strokes, this.tiles, this.baseW, this.baseH);

  final LiveRecipe recipe;
  final List<MosaicStroke> strokes;
  final MosaicTiles tiles;
  final int baseW;
  final int baseH;

  @override
  void paint(Canvas canvas, Size size) {
    final space = DecorSpace(recipe: recipe, baseW: baseW, baseH: baseH, outer: size);
    paintMosaic(canvas, size, strokes, tiles, toOut: space.toOut, unit: space.unit);
  }

  @override
  bool shouldRepaint(_MosaicPainter old) =>
      !identical(old.tiles, tiles) ||
      !listEquals(old.strokes, strokes) ||
      !_RecipePainter.sameBase(old.recipe, recipe);
}

class _DrawPainter extends CustomPainter {
  const new(this.recipe, this.strokes, this.baseW, this.baseH);

  final LiveRecipe recipe;
  final List<DrawStroke> strokes;
  final int baseW;
  final int baseH;

  @override
  void paint(Canvas canvas, Size size) {
    final space = DecorSpace(recipe: recipe, baseW: baseW, baseH: baseH, outer: size);
    paintDraw(canvas, size, strokes, toOut: space.toOut, unit: space.unit);
  }

  @override
  bool shouldRepaint(_DrawPainter old) =>
      !listEquals(old.strokes, strokes) || !_RecipePainter.sameBase(old.recipe, recipe);
}

class _DecorPainter extends CustomPainter {
  const new(this.recipe, this.baseW, this.baseH, this.images, this.loaded);

  final LiveRecipe recipe;
  final int baseW;
  final int baseH;
  final StickerImages images;

  /// 스티커 그림이 풀렸는지 (풀리면 다시 그린다).
  final List<bool> loaded;

  @override
  void paint(Canvas canvas, Size size) => paintDecor(
    canvas,
    DecorSpace(recipe: recipe, baseW: baseW, baseH: baseH, outer: size, frame: recipe.frame),
    recipe.decor,
    images: images,
  );

  @override
  bool shouldRepaint(_DecorPainter old) =>
      !listEquals(old.recipe.decor, recipe.decor) ||
      old.recipe.frame != recipe.frame ||
      !listEquals(old.loaded, loaded) ||
      !_RecipePainter.sameBase(old.recipe, recipe);
}

/// 염색·목 톤을 얹은 그림 하나와 무엇으로 만들었는지.
class _Mixed {
  new(this.source, this.layers, this.image);

  final ui.Image source;
  final List<(ui.Image, double)> layers;
  final ui.Image image;

  void dispose() => image.dispose();
}

/// 잡티를 지운 그림 하나와 무엇으로 만들었는지.
class _Healed {
  new(this.source, this.job, this.image);

  final ui.Image source;
  final RestoreJob job;
  final ui.Image image;

  void dispose() {
    if (!identical(image, source)) image.dispose();
  }
}

/// 손으로 다듬은 그림 하나와 무엇으로 만들었는지.
class _Pushed {
  new(this.source, this.field, this.version, this.image);

  final ui.Image source;
  final PushField field;
  final int version;
  final ui.Image image;

  void dispose() {
    if (!identical(image, source)) image.dispose();
  }
}

/// 얼굴형으로 휜 그림 하나와 무엇으로 만들었는지.
class _Warped {
  new(this.source, this.reshape, this.own, this.faces, this.image);

  final ui.Image source;
  final Reshape reshape;
  final Own<Reshape> own;
  final List<FaceGeometry> faces;
  final ui.Image image;

  void dispose() {
    if (!identical(image, source)) image.dispose();
  }
}

class _RecipePainter extends CustomPainter {
  new(this.base, this.filtered, this.recipe);

  final ui.Image base;
  final ui.Image? filtered;
  final LiveRecipe recipe;

  @override
  void paint(Canvas canvas, Size size) => paintRecipe(canvas, size, base, filtered, recipe);

  @override
  bool shouldRepaint(_RecipePainter old) =>
      old.base != base || old.filtered != filtered || !same(old.recipe, recipe);

  static bool same(LiveRecipe a, LiveRecipe b) =>
      a.tone == b.tone && a.skin == b.skin && a.skinOwn == b.skinOwn && sameBase(a, b);

  /// 톤 말고 같은가 = 톤 셰이더 입력(밑그림·흐린 그림)을 다시 만들 필요가 없는가.
  /// 톤 막대를 움직이는 동안은 셰이더 계산만 다시 한다 (막대마다 사진 전체를 다시 그리지 않게).
  static bool sameBase(LiveRecipe a, LiveRecipe b) =>
      a.filterId == b.filterId &&
      a.filterAmount == b.filterAmount &&
      a.angle == b.angle &&
      a.flipH == b.flipH &&
      a.flipV == b.flipV &&
      a.bend == b.bend &&
      a.needsBlur == b.needsBlur &&
      a.reshape == b.reshape &&
      a.reshapeOwn == b.reshapeOwn &&
      a.cropAspect == b.cropAspect &&
      CropRect.tryParse(a.cropRect) == CropRect.tryParse(b.cropRect) &&
      _listEq(a.matrix, b.matrix);

  static bool _listEq(List<double> a, List<double> b) {
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

class _StampPainter extends CustomPainter {
  new(this.stamp, this.date);

  final Stamp stamp;
  final DateTime date;

  @override
  void paint(Canvas canvas, Size size) => paintStamp(canvas, size, stamp, date);

  @override
  bool shouldRepaint(_StampPainter old) => old.stamp != stamp || old.date != date;
}

/// 사진 위에 얹는 단계: 화장(ADR 0035) → 효과. 저장기(dart_exporter)와 같은 순서·같은 함수.
class _EffectsPainter extends CustomPainter {
  new(
    this.base,
    this.recipe,
    this.sparkles,
    this.grain, {
    this.faces = const [],
    this.effects = true,
    this.push,
    this.under,
    this.person,
  });

  final ui.Image base;
  final LiveRecipe recipe;
  final List<SparklePoint> sparkles;
  final GrainTiles grain;
  final List<FaceGeometry> faces;
  final bool effects;
  final PushField? push;

  /// 휜 것까지 맞춘 사람 지도 (인물·배경 단계를 쓸 때만).
  final ui.Image? person;

  /// 이 효과 아래에 깔린 사진 (색·톤까지 끝난 것). '살짝 흐리게'·배경 흐림이 한 번 더 그린다.
  final CustomPainter? under;

  @override
  void paint(Canvas canvas, Size size) {
    void makeup(Canvas c) =>
        paintRecipeMakeup(c, size, base.width, base.height, recipe, faces, push: push);
    void photo(Canvas c) {
      under?.paint(c, size);
      makeup(c);
    }

    void depth(Canvas c) =>
        paintRecipeDepth(c, size, base.width, base.height, recipe, person, photo);
    makeup(canvas);
    depth(canvas);
    if (!effects) return;
    paintRecipeEffects(
      canvas,
      size,
      base,
      recipe,
      sparkles: sparkles,
      grain: grain,
      result: (c) {
        photo(c);
        depth(c);
      },
    );
  }

  @override
  bool shouldRepaint(_EffectsPainter old) =>
      old.base != base ||
      old.recipe.effects != recipe.effects ||
      old.recipe.makeup != recipe.makeup ||
      old.recipe.makeupOwn != recipe.makeupOwn ||
      !identical(old.faces, faces) ||
      old.effects != effects ||
      old.recipe.depth != recipe.depth ||
      !identical(old.person, person) ||
      !_RecipePainter.sameBase(old.recipe, recipe) ||
      !identical(old.sparkles, sparkles) ||
      old.grain != grain ||
      ((recipe.effects.soft > 0 || person != null) && _underChanged(old.under));

  bool _underChanged(CustomPainter? old) {
    final now = under;
    if (now == null || old == null) return !identical(now, old);
    return now.runtimeType != old.runtimeType || now.shouldRepaint(old);
  }
}

/// 톤 셰이더까지 끝난 사진 한 장. 같은 사진·같은 값이면 다시 안 만든다.
class _Toned {
  ui.Image? _image;
  _TonePainter? _of;

  ui.Image of(_TonePainter p) {
    final (image, had) = (_image, _of);
    if (image != null && had != null && !p.shouldRepaint(had)) return image;
    image?.dispose();
    final pic = _record(p._tone);
    final made = pic.toImageSync(p.mid.width, p.mid.height);
    pic.dispose();
    _of = p;
    return _image = made;
  }

  void drop() {
    _image?.dispose();
    _image = null;
    _of = null;
  }
}

class _TonePainter extends CustomPainter {
  new(
    this.program,
    this.mid,
    this.blur,
    this.recipe,
    this.curve, {
    required this.faces,
    required this.baseW,
    required this.baseH,
    this.push,
    this.toned,
  });

  final ui.FragmentProgram program;
  final ui.Image mid;
  final ui.Image blur;
  final LiveRecipe recipe;
  final ui.Image? curve;
  final List<FaceGeometry> faces;
  final int baseW;
  final int baseH;
  final PushField? push;

  /// 있으면 셰이더를 바로 돌리지 않고 여기에 만들어 둔 그림을 그린다.
  final _Toned? toned;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(size.width / mid.width, size.height / mid.height);
    if (toned?.of(this) case final image?) {
      canvas.drawImage(image, Offset.zero, Paint()..filterQuality = FilterQuality.medium);
    } else {
      _tone(canvas);
    }
    canvas.restore();
  }

  void _tone(Canvas canvas) => paintRecipeTone(
    canvas,
    program,
    mid,
    blur,
    recipe,
    mid.width,
    mid.height,
    curve: curve,
    faces: faces,
    baseW: baseW,
    baseH: baseH,
    push: push,
  );

  @override
  bool shouldRepaint(_TonePainter old) =>
      old.mid != mid ||
      old.blur != blur ||
      old.recipe.tone != recipe.tone ||
      old.recipe.skin != recipe.skin ||
      old.recipe.skinOwn != recipe.skinOwn ||
      old.recipe.finish.key != recipe.finish.key ||
      !identical(old.faces, faces) ||
      old.curve != curve;
}

/// 방금 고른 얼굴의 테두리: 또렷이 보였다가 스르르 사라진다 (보정을 보는 데 방해되지 않게).
class _FaceRing extends StatelessWidget {
  const new({
    super.key,
    required this.recipe,
    required this.face,
    required this.baseW,
    required this.baseH,
  });

  final LiveRecipe recipe;
  final FaceGeometry face;
  final int baseW;
  final int baseH;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: TweenAnimationBuilder<double>(
      tween: Tween(begin: 1, end: 0),
      duration: BcMotion.focusRing,
      curve: Curves.easeInQuint,
      builder: (context, v, _) => CustomPaint(painter: _RingPainter(recipe, face, baseW, baseH, v)),
    ),
  );
}

class _RingPainter extends CustomPainter {
  new(this.recipe, this.face, this.baseW, this.baseH, this.show);

  final LiveRecipe recipe;
  final FaceGeometry face;
  final int baseW;
  final int baseH;
  final double show;

  @override
  void paint(Canvas canvas, Size size) {
    if (show <= 0) return;
    final path = facePath(recipe, face, baseW, baseH, size, grow: 1.12);
    // 밝은 사진·어두운 사진 모두에서 보이게 어두운 선 위에 흰 선 (카메라처럼 사진 위라 테마 색을 안 쓴다).
    canvas
      ..clipRect(Offset.zero & size)
      ..drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..color = Color.fromRGBO(0, 0, 0, 0.35 * show),
      )
      ..drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = Color.fromRGBO(255, 255, 255, show),
      );
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.show != show || old.face != face;
}
