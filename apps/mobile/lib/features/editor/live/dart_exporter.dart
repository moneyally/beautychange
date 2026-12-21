import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:edit_core/edit_core.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

/// 저장을 Flutter 안에서 (ADR 0016): 미리보기와 같은 레시피를 원본 크기로 그려 JPEG 로.
class DartExporter {
  new({LutCache? luts}) : luts = luts ?? LutCache();

  final LutCache luts;

  /// 긴 변 상한 (메모리·GPU 텍스처 한계). 요청이 더 작으면 그것.
  static const maxLongEdge = 4096;

  Future<ExportResult> export(ExportRequest request) async {
    final limit = request.maxLongEdge > 0
        ? math.min(request.maxLongEdge, maxLongEdge)
        : maxLongEdge;
    final base = await decodePhoto(request.sourcePath, maxLongEdge: limit);
    final r = LiveRecipe.from(request.plan);
    ui.Image? filtered;
    if (r.filterId case final id?) {
      filtered = await bakeLut(base, await luts.table(id));
    }
    final w = r.swapsSides ? base.height : base.width;
    final h = r.swapsSides ? base.width : base.height;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final program = r.hasTone ? await liveToneProgram() : null;
    (ui.Image, ui.Image)? tone;
    if (program != null) {
      // 미리보기와 같은 톤 단계 (하이라이트·그림자·생동감·선명도).
      tone = await toneInputs(base, filtered, r, w, h);
      paintTone(canvas, program, tone.$1, tone.$2, r.tone, w, h);
    } else {
      paintRecipe(canvas, Size(w.toDouble(), h.toDouble()), base, filtered, r);
    }
    if (request.watermark) _watermark(canvas, Size(w.toDouble(), h.toDouble()));
    final picture = recorder.endRecording();
    final out = await picture.toImage(w, h);
    picture.dispose();
    final data = await out.toByteData();
    out.dispose();
    base.dispose();
    filtered?.dispose();
    if (tone != null) {
      tone.$1.dispose();
      if (!identical(tone.$1, tone.$2)) tone.$2.dispose();
    }
    if (data == null) throw const EngineException(EngineErrorCode.unknown, 'no pixels');
    final rgba = data.buffer.asUint8List();
    final quality = request.quality;
    final png = request.format == ImageFormat.png;
    final bytes = await Isolate.run(() => _encode(rgba, w, h, quality: quality, png: png));
    await File(request.outPath).writeAsBytes(bytes, flush: true);
    return ExportResult(path: request.outPath, width: w, height: h, renderHash: request.plan.hash);
  }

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
