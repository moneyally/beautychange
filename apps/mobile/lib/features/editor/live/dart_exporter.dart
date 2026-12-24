import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/features/editor/live/face_locator.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_effects.dart';
import 'package:beautychange/features/editor/live/live_heal.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:beautychange/features/editor/live/live_stamp.dart';
import 'package:beautychange/features/editor/live/photo_exif.dart';
import 'package:beautychange/features/editor/live/push_field.dart';
import 'package:beautychange/features/editor/live/solid_render.dart';
import 'package:beautychange/features/editor/live/warp_render.dart';
import 'package:edit_core/edit_core.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

/// 저장을 Flutter 안에서 (ADR 0016): 미리보기와 같은 레시피를 원본 크기로 그려 JPEG 로.
class DartExporter {
  new({LutCache? luts, FaceStore? faces})
    : luts = luts ?? LutCache(),
      faces = faces ?? FaceStore(const NoFaceLocator());

  final LutCache luts;

  /// 얼굴형 휘기에 쓸 얼굴 (미리보기와 같은 기억 — 같은 얼굴로 휜다).
  final FaceStore faces;

  /// 긴 변 상한 (메모리·GPU 텍스처 한계). 요청이 더 작으면 그것.
  static const maxLongEdge = 4096;

  /// [lens] 는 카메라 찍기에서만 — 전면 전용 LUT 를 쓰는 필터가 미리보기와 같은 색이 되게.
  /// [overlay] 는 카메라 얼굴 효과처럼 결과 그림 위(효과 다음, 날짜·워터마크 아래)에 그릴 것 (ADR 0034).
  Future<ExportResult> export(
    ExportRequest request, {
    CameraLens lens = CameraLens.rear,
    void Function(Canvas canvas, Size size)? overlay,
  }) async {
    var (w, h) = (0, 0);
    // 그래픽이 덜 그린 채 돌려준 그림은 저장하지 않고 다시 그린다 (solid_render.dart).
    final rgba = await solidPixels(source: request.sourcePath, () async {
      final Uint8List px;
      (px, w, h) = await render(request, lens: lens, overlay: overlay);
      return px;
    });
    final png = request.format == ImageFormat.png;
    var bytes = await _encodeInIsolate(rgba, w, h, quality: request.quality, png: png);
    if (!png) bytes = await _withMeta(bytes, request);
    await File(request.outPath).writeAsBytes(bytes, flush: true);
    return ExportResult(path: request.outPath, width: w, height: h, renderHash: request.plan.hash);
  }

  /// 결과 픽셀 (rgba) 과 크기.
  @visibleForTesting
  Future<(Uint8List, int, int)> render(
    ExportRequest request, {
    required CameraLens lens,
    void Function(Canvas canvas, Size size)? overlay,
  }) async {
    final limit = request.maxLongEdge > 0
        ? math.min(request.maxLongEdge, maxLongEdge)
        : maxLongEdge;
    var base = await decodePhoto(request.sourcePath, maxLongEdge: limit);
    final r = LiveRecipe.from(request.plan);
    if (!r.heal.isEmpty) {
      // 잡티·주름은 원본에서 먼저 고친다 (미리보기와 같은 자리 — 얼굴은 같은 기억). 필터는 지운 그림에 굽는다.
      final job = r.heal.jobFor(await faces.facesFor(request.sourcePath));
      final healed = await healImage(base, job);
      if (!identical(healed, base)) base.dispose();
      base = healed;
    }
    ui.Image? filtered;
    if (r.filterId case final id?) {
      filtered = await bakeLut(base, await luts.table(id, lens: lens));
    }
    // 얼굴형: 미리보기와 같은 순서 — 원본·필터 그림을 같은 휘기로 (필터는 픽셀마다라 순서가 달라도 같은 색).
    if (r.reshape != noReshape || !r.reshapeOwn.isEmpty) {
      final found = await faces.facesFor(request.sourcePath);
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
    }
    final (:w, :h) = r.outputSize(base.width, base.height);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final program = r.hasTone ? await liveToneProgram() : null;
    (ui.Image, ui.Image)? tone;
    ui.Image? curve;
    if (program != null) {
      // 미리보기와 같은 톤 단계 (하이라이트·그림자·생동감·선명도).
      tone = await toneInputs(base, filtered, r, w, h);
      final table = r.finish.curve;
      curve = table == null ? null : curveImage(table);
      paintRecipeTone(
        canvas,
        program,
        tone.$1,
        tone.$2,
        r,
        w,
        h,
        curve: curve,
        faces: r.skinOwn.isEmpty ? const [] : await faces.facesFor(request.sourcePath),
        baseW: base.width,
        baseH: base.height,
        push: field,
      );
    } else {
      paintRecipe(canvas, Size(w.toDouble(), h.toDouble()), base, filtered, r);
    }
    if (r.hasMakeup) {
      // 미리보기와 같은 화장 단계 (ADR 0035): 톤·필터 다음, 효과 앞. 얼굴은 미리보기와 같은 기억.
      final found = await faces.facesFor(request.sourcePath);
      paintRecipeMakeup(
        canvas,
        Size(w.toDouble(), h.toDouble()),
        base.width,
        base.height,
        r,
        found,
        push: field,
      );
    }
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
        grain: r.effects.grain > 0 ? await grainTile() : null,
      );
    }
    overlay?.call(canvas, Size(w.toDouble(), h.toDouble()));
    if (r.stamp case final stamp?) {
      paintStamp(
        canvas,
        Size(w.toDouble(), h.toDouble()),
        stamp,
        await photoDate(request.sourcePath),
      );
    }
    if (request.watermark) _watermark(canvas, Size(w.toDouble(), h.toDouble()));
    final picture = recorder.endRecording();
    final out = await picture.toImage(w, h);
    picture.dispose();
    final data = await out.toByteData();
    out.dispose();
    curve?.dispose();
    base.dispose();
    filtered?.dispose();
    if (tone != null) {
      tone.$1.dispose();
      if (!identical(tone.$1, tone.$2)) tone.$2.dispose();
    }
    if (data == null) throw const EngineException(EngineErrorCode.unknown, 'no pixels');
    return (data.buffer.asUint8List(), w, h);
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
  static void _watermark(Canvas canvas, Size size) {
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
