import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/features/editor/live/face_locator.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_decor.dart';
import 'package:beautychange/features/editor/live/live_draw.dart';
import 'package:beautychange/features/editor/live/live_effects.dart';
import 'package:beautychange/features/editor/live/live_heal.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:beautychange/features/editor/live/live_mosaic.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:beautychange/features/editor/live/live_stamp.dart';
import 'package:beautychange/features/editor/live/live_tint.dart';
import 'package:beautychange/features/editor/live/photo_exif.dart';
import 'package:beautychange/features/editor/live/push_field.dart';
import 'package:beautychange/features/editor/live/region_mask.dart';
import 'package:beautychange/features/editor/live/solid_render.dart';
import 'package:beautychange/features/editor/live/warp_render.dart';
import 'package:edit_core/edit_core.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

/// 저장을 Flutter 안에서 (ADR 0016): 미리보기와 같은 레시피를 원본 크기로 그려 JPEG 로.
class DartExporter {
  new({LutCache? luts, FaceStore? faces, this.person, this.parts, this.jpeg, this.heat})
    : luts = luts ?? LutCache(),
      faces = faces ?? FaceStore(const NoFaceLocator());

  final LutCache luts;

  /// 얼굴형 휘기에 쓸 얼굴 (미리보기와 같은 기억 — 같은 얼굴로 휜다).
  final FaceStore faces;

  /// 사람 지도 만들기 (미리보기와 같은 기억, person_store.dart). 없으면 인물·배경 단계는 그리지 않는다.
  final Future<ui.Image?> Function(String path)? person;

  /// 머리카락·목 재기 (미리보기와 같은 기억, face_parts.dart). 없으면 염색·목 톤은 그리지 않는다.
  final Future<FaceParts?> Function(String path)? parts;

  /// JPEG 를 폰 기본 압축기로 (없거나 실패하면 Dart 로). Dart 로 2400만 화소를 굽으면 CPU 한 줄이 몇 초씩 꽉 찬다 (ADR 0073).
  final JpegEncoder? jpeg;

  /// 지금 기기 발열 단계 0~3. [hotLevel] 이면 큰 크기([bigLongEdge]) 대신 [safeLongEdge] 로 저장한다.
  final Future<int> Function()? heat;

  /// 이 단계에서만 작게 저장 (Android THERMAL_STATUS_CRITICAL 이상 · iOS critical → DeviceHost 가 3 으로 준다).
  /// 심함(2)에선 그대로 크게: 한 장 굽는 열은 작고(폰 압축기 0.7초), 손님은 화질을 본다 (ADR 0073, 오너 2026-12-27).
  /// 열은 미리보기에서 줄인다 (deviceTier·live_camera_engine).
  static const hotLevel = 3;

  /// 뜨거워서 작게 저장한 횟수 (앱 전체). 저장 전후로 비교해 '작게 저장했어요'를 알린다 ([cooledSince]).
  static int cooledSaves = 0;

  /// [before] 뒤로 뜨거워서 작게 저장한 적이 있나.
  static bool cooledSince(int before) => cooledSaves != before;

  /// 긴 변 상한 (메모리·GPU 텍스처 한계). 요청이 더 작으면 그것.
  /// 기본은 [safeLongEdge](약 1200만 화소). 넉넉한 폰(보정 등급 q3)은 앱이 켤 때 [bigLongEdge](2400만 화소)로 올린다 (ADR 0073).
  static int maxLongEdge = safeLongEdge;

  /// 어느 폰이든 그래픽 칩이 받는 크기 (Vulkan 이 꼭 받아 주는 최소 텍스처 크기 4096).
  static const safeLongEdge = 4096;

  /// 2400만 화소 4:3 (5712×4284, 아이폰 기본 사진과 같은 크기).
  static const bigLongEdge = 5712;

  /// [lens] 는 카메라 찍기에서만 — 전면 전용 LUT 를 쓰는 필터가 미리보기와 같은 색이 되게.
  /// [overlay] 는 카메라 얼굴 효과처럼 결과 그림 위(효과 다음, 날짜·워터마크 아래)에 그릴 것 (ADR 0034).
  /// [known] 은 이 사진에서 이미 찾은 얼굴 — 얼굴형은 다시 찾지 않고 그 얼굴로 (카메라에서 보던 것과 똑같이).
  Future<ExportResult> export(
    ExportRequest request, {
    CameraLens lens = CameraLens.rear,
    void Function(Canvas canvas, Size size)? overlay,
    List<FaceGeometry>? known,
  }) async {
    var (w, h) = (0, 0);
    Future<Uint8List> draw(ExportRequest r) =>
        // 그래픽이 덜 그린 채 돌려준 그림은 저장하지 않고 다시 그린다 (solid_render.dart).
        solidPixels(source: r.sourcePath, () async {
          final Uint8List px;
          (px, w, h) = await render(r, lens: lens, overlay: overlay, known: known);
          return px;
        });
    Uint8List rgba;
    try {
      rgba = await draw(request);
    } on Object {
      // 큰 사진을 그래픽 칩이 못 받았다 → 어느 폰이든 되는 크기로 한 번 더.
      if (maxLongEdge <= safeLongEdge ||
          (request.maxLongEdge > 0 && request.maxLongEdge <= safeLongEdge)) {
        rethrow;
      }
      rgba = await draw(
        ExportRequest(
          sourcePath: request.sourcePath,
          plan: request.plan,
          outPath: request.outPath,
          maxLongEdge: safeLongEdge,
          watermark: request.watermark,
          format: request.format,
          quality: request.quality,
          keepLocation: request.keepLocation,
          retouchedLabel: request.retouchedLabel,
        ),
      );
    }
    final png = request.format == ImageFormat.png;
    var bytes = png
        ? await _encodeInIsolate(rgba, w, h, quality: request.quality, png: true)
        : await _jpegBytes(rgba, w, h, request);
    if (!png) bytes = await _withMeta(bytes, request);
    await File(request.outPath).writeAsBytes(bytes, flush: true);
    return ExportResult(path: request.outPath, width: w, height: h, renderHash: request.plan.hash);
  }

  /// 폰 압축기로 먼저, 안 되면 Dart 로. 원시 픽셀·임시 JPEG 는 저장 파일 옆에 잠깐 두고 지운다.
  Future<Uint8List> _jpegBytes(Uint8List rgba, int w, int h, ExportRequest request) async {
    if (jpeg case final native?) {
      final raw = File('${request.outPath}.rgba');
      final out = File('${request.outPath}.native.jpg');
      try {
        await raw.writeAsBytes(rgba);
        await native.encode(
          raw.path,
          width: w,
          height: h,
          quality: request.quality,
          outPath: out.path,
        );
        final bytes = await out.readAsBytes();
        if (bytes.length > 2 && bytes[0] == 0xFF && bytes[1] == 0xD8) return bytes;
      } on Object {
        // 폰 압축기가 못 했다 → 아래 Dart 로.
      } finally {
        for (final f in [raw, out]) {
          try {
            if (f.existsSync()) f.deleteSync();
          } on Object {
            // 캐시 폴더라 남아도 나중에 지워진다.
          }
        }
      }
    }
    return await _encodeInIsolate(rgba, w, h, quality: request.quality, png: false);
  }

  /// 지금 뜨거운가 (못 읽으면 아니라고 본다).
  Future<bool> _hot() async {
    final read = heat;
    if (read == null) return false;
    try {
      return await read() >= hotLevel;
    } on Object {
      return false;
    }
  }

  /// 결과 픽셀 (rgba) 과 크기.
  @visibleForTesting
  Future<(Uint8List, int, int)> render(
    ExportRequest request, {
    required CameraLens lens,
    void Function(Canvas canvas, Size size)? overlay,
    List<FaceGeometry>? known,
  }) async {
    final out = await image(request, lens: lens, overlay: overlay, known: known);
    final (w, h) = (out.width, out.height);
    final data = await out.toByteData();
    out.dispose();
    if (data == null) throw const EngineException(EngineErrorCode.unknown, 'no pixels');
    return (data.buffer.asUint8List(), w, h);
  }

  /// 염색·목 톤을 얹은 원본 ([base] 는 여기서 놓는다).
  static Future<ui.Image> _tinted(ui.Image base, List<Tint> tints, FaceParts? parts) async {
    if (parts == null) return base;
    final layers = <(ui.Image, double)>[];
    for (final t in tints) {
      if (await tintLayer(base, parts, t.key) case final layer?) layers.add((layer, t.amount));
    }
    if (layers.isEmpty) return base;
    final out = await mixTints(base, layers);
    base.dispose();
    for (final (layer, _) in layers) {
      layer.dispose();
    }
    return out;
  }

  /// 저장과 같은 그림을 파일로 쓰지 않고 돌려준다 (콜라주 칸). 받은 쪽이 놓는다(dispose).
  Future<ui.Image> image(
    ExportRequest request, {
    CameraLens lens = CameraLens.rear,
    void Function(Canvas canvas, Size size)? overlay,
    List<FaceGeometry>? known,
  }) async {
    // 위험하게 뜨거운 폰만 큰 크기 대신 어느 폰이든 되는 크기로 (OS 가 카메라를 끄기 직전 — 일이 절반 남짓).
    final cool = maxLongEdge > safeLongEdge && await _hot();
    if (cool) cooledSaves++;
    final cap = cool ? safeLongEdge : maxLongEdge;
    final limit = request.maxLongEdge > 0 ? math.min(request.maxLongEdge, cap) : cap;
    final r = LiveRecipe.from(request.plan);
    var base = await decodePhoto(
      request.sourcePath,
      maxLongEdge: await _photoLimit(request.sourcePath, r, limit),
    );
    if (r.tints.isNotEmpty) {
      base = await _tinted(base, r.tints, await parts?.call(request.sourcePath));
    }
    if (!r.heal.isEmpty) {
      // 잡티·주름은 원본에서 먼저 고친다 (미리보기와 같은 자리 — 얼굴은 같은 기억). 필터는 지운 그림에 굽는다.
      final job = r.heal.jobFor(await faces.facesFor(request.sourcePath));
      final healed = await healImage(base, job);
      if (!identical(healed, base)) base.dispose();
      base = healed;
    }
    ui.Image? filtered;
    if (r.filterId case final id?) {
      filtered = await bakeLut(base, await luts.table(id, lens: lens, photo: request.sourcePath));
    }
    // 창고 그림이라 우리가 놓지 않게 복사해 쓴다.
    var mask = r.depth.isNone ? null : (await person?.call(request.sourcePath))?.clone();
    // 머리·옷을 고쳤으면 그 지도를 사람 지도 그림의 초록·파랑 칸에 (미리보기와 같은 그림, ADR 0079).
    if (mask != null && !(r.depth.hair.isNone && r.depth.clothes.isNone)) {
      if (await parts?.call(request.sourcePath) case final found?) {
        final both = await regionMaskOf(mask, found);
        mask.dispose();
        mask = both;
      }
    }
    // 얼굴형: 미리보기와 같은 순서 — 원본·필터 그림을 같은 휘기로 (필터는 픽셀마다라 순서가 달라도 같은 색).
    if (r.reshape != noReshape || !r.reshapeOwn.isEmpty) {
      final found = known ?? await faces.facesFor(request.sourcePath);
      final program = hasWarp(found, r.reshape, own: r.reshapeOwn) ? await liveWarpProgram() : null;
      if (program != null) {
        final warped = await warpImage(program, base, found, r.reshape, own: r.reshapeOwn);
        if (!identical(warped, base)) base.dispose();
        base = warped;
        if (filtered != null) {
          final wf = await warpImage(program, filtered, found, r.reshape, own: r.reshapeOwn);
          if (!identical(wf, filtered)) filtered.dispose();
          filtered = wf;
        }
        if (mask != null) {
          final wm = await warpImage(program, mask, found, r.reshape, own: r.reshapeOwn);
          if (!identical(wm, mask)) mask.dispose();
          mask = wm;
        }
      }
    }
    // 손으로 다듬기: 얼굴형 다음, 톤 앞 (미리보기와 같은 그물).
    final field = PushFieldCache().of(r.push, base.width, base.height);
    if (field != null) {
      final pushed = await pushImage(base, field);
      if (!identical(pushed, base)) base.dispose();
      base = pushed;
      if (filtered != null) {
        final pf = await pushImage(filtered, field);
        if (!identical(pf, filtered)) filtered.dispose();
        filtered = pf;
      }
      if (mask != null) {
        final pm = await pushImage(mask, field);
        if (!identical(pm, mask)) mask.dispose();
        mask = pm;
      }
    }
    final (:w, :h) = r.outputSize(base.width, base.height);
    final photo = Size(w.toDouble(), h.toDouble());
    final paper = framedSize(r.frame, photo);
    final outer = Size(paper.width.roundToDouble(), paper.height.roundToDouble());
    final inner = photoIn(r.frame, photo, outer);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    if (r.frame case final frame?) {
      paintFrameBack(canvas, outer, inner, frame);
      canvas
        ..save()
        ..translate(inner.left, inner.top)
        ..clipRect(Offset.zero & photo);
    }
    final program = r.hasTone ? await liveToneProgram() : null;
    (ui.Image, ui.Image)? tone;
    ui.Image? curve;
    if (program != null) {
      // 미리보기와 같은 톤 단계 (하이라이트·그림자·생동감·선명도).
      tone = await toneInputs(base, filtered, r, w, h);
      final table = r.finish.curve;
      curve = table == null ? null : curveImage(table);
    }
    final toneFaces = program == null || r.skinOwn.isEmpty
        ? const <FaceGeometry>[]
        : await faces.facesFor(request.sourcePath);
    // 미리보기와 같은 화장 단계 (ADR 0035): 톤·필터 다음, 효과 앞. 얼굴은 미리보기와 같은 기억.
    final makeupFaces = r.hasMakeup
        ? await faces.facesFor(request.sourcePath)
        : const <FaceGeometry>[];
    // 색·톤·화장까지 끝난 사진. 배경 흐림·'살짝 흐리게'가 이걸 한 번 더 그린다 (미리보기와 같은 순서).
    void finished(Canvas c) {
      if ((program, tone) case (final p?, final t?)) {
        paintRecipeTone(
          c,
          p,
          t.$1,
          t.$2,
          r,
          w,
          h,
          curve: curve,
          faces: toneFaces,
          baseW: base.width,
          baseH: base.height,
          push: field,
        );
      } else {
        paintRecipe(c, photo, base, filtered, r);
      }
      if (makeupFaces.isEmpty) return;
      paintRecipeMakeup(c, photo, base.width, base.height, r, makeupFaces, push: field);
    }

    void result(Canvas c) {
      finished(c);
      paintRecipeDepth(c, photo, base.width, base.height, r, mask, finished);
    }

    result(canvas);
    if (hasEffects(r.effects)) {
      // 미리보기와 같은 효과 단계. 반짝이 자리는 미리보기와 같은 크기(480)로 풀어 같은 자리를 고른다.
      var sparkles = const <SparklePoint>[];
      if (r.effects.sparkle > 0) {
        final small = await decodePhoto(request.sourcePath, maxLongEdge: sparkleSearchLongEdge);
        final px = await sparkleSearchPixels(small);
        small.dispose();
        if (px != null) {
          final src = r.effects.sparkleSource;
          final found = src == 'face' || src == 'glasses'
              ? await faces.facesFor(request.sourcePath)
              : const <FaceGeometry>[];
          sparkles = findSparkles(px.$1, px.$2, px.$3, source: src, faces: found);
        }
      }
      paintRecipeEffects(
        canvas,
        Size(w.toDouble(), h.toDouble()),
        base,
        r,
        sparkles: sparkles,
        grain: await grainFor(r.effects),
        result: result,
      );
    }
    overlay?.call(canvas, Size(w.toDouble(), h.toDouble()));
    var tiles = const <(int, bool), ui.Image>{};
    if (r.mosaic.isNotEmpty) {
      // 효과까지 끝난 색으로 칸을 만든다 (미리보기와 같은 칸 수·같은 순서).
      final small = await smallResult(
        base,
        filtered,
        r,
        program: program,
        curve: curve,
        faces: await faces.facesFor(request.sourcePath),
        push: field,
        person: mask,
      );
      final space = DecorSpace(recipe: r, baseW: base.width, baseH: base.height, outer: photo);
      tiles = await mosaicTiles(small, r.mosaic, photo, space.unit);
      small.dispose();
      paintMosaic(canvas, photo, r.mosaic, tiles, toOut: space.toOut, unit: space.unit);
    }
    if (r.stamp case final stamp?) {
      paintStamp(
        canvas,
        Size(w.toDouble(), h.toDouble()),
        stamp,
        await photoDate(request.sourcePath),
      );
    }
    if (r.draw.isNotEmpty) {
      final space = DecorSpace(recipe: r, baseW: base.width, baseH: base.height, outer: photo);
      paintDraw(canvas, photo, r.draw, toOut: space.toOut, unit: space.unit);
    }
    if (request.watermark) paintWatermark(canvas, Size(w.toDouble(), h.toDouble()));
    if (r.frame case final frame?) {
      canvas.restore();
      paintFrameFront(canvas, outer, inner, frame);
    }
    if (r.decor.isNotEmpty) {
      await stickerImages.load(r.decor);
      paintDecor(
        canvas,
        DecorSpace(recipe: r, baseW: base.width, baseH: base.height, outer: outer, frame: r.frame),
        r.decor,
      );
    }
    final picture = recorder.endRecording();
    final out = await picture.toImage(outer.width.round(), outer.height.round());
    for (final t in tiles.values) {
      t.dispose();
    }
    picture.dispose();
    curve?.dispose();
    base.dispose();
    filtered?.dispose();
    mask?.dispose();
    if (tone != null) {
      tone.$1.dispose();
      if (!identical(tone.$1, tone.$2)) tone.$2.dispose();
    }
    return out;
  }

  /// 프레임을 두르면 그만큼 커진다 → 다 합쳐도 [limit] 을 안 넘게 사진을 조금 작게 푼다.
  static Future<int> _photoLimit(String path, LiveRecipe r, int limit) async {
    if (r.frame == null) return limit;
    final size = await photoSize(path);
    if (size == null) return limit;
    final long = math.min(size.longestSide, limit.toDouble());
    final k = long / size.longestSide;
    final o = r.outputSize((size.width * k).round(), (size.height * k).round());
    final photo = Size(o.w.toDouble(), o.h.toDouble());
    final whole = framedSize(r.frame, photo).longestSide;
    return whole <= limit ? limit : (long * limit / whole).floor();
  }

  /// 다시 구운 사진엔 원래 사진 정보가 없다 → 위치는 '위치 정보 남기기'를 켰을 때만 원본에서 옮기고,
  /// '보정한 사진 표기'를 켰으면 사진 정보에 보정 표기를 넣는다. 못 읽어도 저장은 그대로 한다.
  static Future<Uint8List> _withMeta(Uint8List jpeg, ExportRequest request) async {
    if (!request.keepLocation && !request.retouchedLabel) return jpeg;
    img.IfdDirectory? gps;
    if (request.keepLocation) {
      try {
        gps = PhotoExif.gps(await File(request.sourcePath).readAsBytes());
      } on Object {
        gps = null;
      }
    }
    return PhotoExif.stamp(jpeg, gps: gps, retouched: request.retouchedLabel);
  }

  /// 보낼 수 있는 값만 받는 동기 함수에서 Isolate 를 연다 (live_photo.dart _decodeInIsolate 참고).
  static Future<Uint8List> _encodeInIsolate(
    Uint8List rgba,
    int w,
    int h, {
    required int quality,
    required bool png,
  }) => Isolate.run(() => _encode(rgba, w, h, quality: quality, png: png));

  static Uint8List _encode(
    Uint8List rgba,
    int w,
    int h, {
    required int quality,
    required bool png,
  }) {
    final image = img.Image.fromBytes(width: w, height: h, bytes: rgba.buffer, numChannels: 4);
    return png ? img.encodePng(image) : img.encodeJpg(image, quality: quality);
  }

  /// 무료 저장 표시: 오른쪽 아래 작은 앱 이름 (PaywallGate 가 정한 경우만).
  static void paintWatermark(Canvas canvas, Size size) {
    final fontSize = math.max(12, size.shortestSide / 40).toDouble();
    final tp = TextPainter(
      text: TextSpan(
        text: 'beautychange',
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: FontWeight.w600,
          color: const Color(0xB3FFFFFF),
          shadows: const [Shadow(blurRadius: 4, color: Color(0x66000000))],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(size.width - tp.width - fontSize, size.height - tp.height - fontSize));
  }
}

/// 네이티브 엔진에 먼저 맡기고, 저장이 `unsupported` 면 Flutter 저장기로 (ADR 0016).
class LiveFallbackRenderEngine implements RenderEngine {
  new(this.native, this.exporter);

  final RenderEngine native;
  final DartExporter exporter;

  @override
  Future<RenderPreview> openPreview(String sourcePath, {int maxLongEdge = 2048}) =>
      native.openPreview(sourcePath, maxLongEdge: maxLongEdge);

  @override
  Future<void> updatePreview(int textureId, RenderPlan plan) =>
      native.updatePreview(textureId, plan);

  @override
  Future<void> closePreview(int textureId) => native.closePreview(textureId);

  @override
  Future<ExportResult> export(ExportRequest request) async {
    try {
      return await native.export(request);
    } on EngineException catch (e) {
      if (e.code != EngineErrorCode.unsupported) rethrow;
      return await exporter.export(request);
    }
  }
}
