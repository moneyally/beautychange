import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/storage/app_dirs.dart';
import 'package:beautychange/features/collage/collage_paint.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/face_locator.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:beautychange/features/editor/live/open_photo.dart';
import 'package:beautychange/features/editor/live/per_face.dart';
import 'package:beautychange/features/editor/live/photo_exif.dart';
import 'package:beautychange/features/editor/live/solid_render.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;

/// 콜라주 만들기: 사진 풀기·얼굴 자리 찾기·한 장으로 저장 (ADR 0049). 전부 기기 안에서.
class CollageMaker {
  new({required this.exporter, required this.faces, required this.dirs});

  /// 필터는 편집기 저장과 같은 그림으로 (그레인·빛 번짐까지).
  final DartExporter exporter;
  final FaceStore faces;
  final Future<AppDirs> Function() dirs;

  /// 화면에 놓을 사진 한 장의 긴 변. 아홉 장이어도 가볍게.
  static const previewLongEdge = 1080;

  /// 필터 하나만 건 계획. 필터가 없으면 null.
  static RenderPlan? planOf(CollagePhoto p) => p.filter == null
      ? null
      : RenderPlan.build(
          EditStack.empty.apply(
            EditOp(
              id: 'collage',
              type: 'filter.lut',
              params: {'filter': p.filter, 'amount': p.amount},
              createdAt: DateTime.fromMillisecondsSinceEpoch(0),
            ),
          ),
        );

  /// 필터까지 입힌 사진 (받은 쪽이 놓는다).
  Future<ui.Image> picture(CollagePhoto p, {int longEdge = previewLongEdge}) async {
    final plan = planOf(p);
    if (plan == null) return await decodePhoto(p.path, maxLongEdge: longEdge);
    return await exporter.image(
      ExportRequest(sourcePath: p.path, plan: plan, outPath: '', maxLongEdge: longEdge),
    );
  }

  /// 사진에서 칸 가운데에 둘 자리 = 얼굴들 가운데. 얼굴이 없으면 null (사진 가운데 그대로).
  Future<({double x, double y})?> focus(String path) async {
    final boxes = [
      for (final f in await faces.facesFor(path))
        if (f.usable) faceBox(f),
    ];
    if (boxes.isEmpty) return null;
    final all = boxes.reduce((a, b) => a.expandToInclude(b));
    return (x: all.center.dx.clamp(0.0, 1.0), y: all.center.dy.clamp(0.0, 1.0));
  }

  /// 저장할 긴 변. [limit] = 무료 저장 상한 (null = 끝까지). 네컷처럼 길쭉한 종이는 짧은 변이 [minShort] 은 되게 — 상한대로면 폭이 700픽셀도 안 된다.
  static int saveEdge(Collage c, int? limit) {
    if (limit == null) return DartExporter.maxLongEdge;
    final a = c.paperAspect;
    final long = (minShort / math.min(a, 1 / a)).ceil();
    return math.min(math.max(limit, long), DartExporter.maxLongEdge);
  }

  static const minShort = 1080;

  /// 결과 크기: 긴 변이 [longEdge] 인 종이.
  static ({int w, int h}) sizeOf(Collage c, int longEdge) {
    final a = c.paperAspect;
    return a >= 1
        ? (w: longEdge, h: math.max(1, (longEdge / a).round()))
        : (w: math.max(1, (longEdge * a).round()), h: longEdge);
  }

  /// 한 장으로 그려 앱 폴더에 파일로. 칸마다 필요한 크기로만 풀고 바로 놓는다 (큰 사진 아홉 장이 한꺼번에 메모리에 안 오르게).
  Future<String> render(
    Collage c, {
    required int longEdge,
    bool watermark = false,
    bool retouchedLabel = false,
  }) async {
    final px = sizeOf(c, math.min(longEdge, DartExporter.maxLongEdge));
    final size = ui.Size(px.w.toDouble(), px.h.toDouble());
    final boxes = [for (final b in c.boxes(size.width, size.height)) collageRect(b)];
    final cells = <ui.Image>[];
    try {
      for (final (i, b) in boxes.indexed) {
        cells.add(await _solidCell(c.photos[i]!, b));
      }
      final rgba = await solidPixels(source: c.photos.first!.path, () async {
        final rec = ui.PictureRecorder();
        final canvas = ui.Canvas(rec);
        paintCollage(canvas, size, c, (canvas, box, i) {
          canvas.drawImage(cells[i], _whole(box).topLeft, ui.Paint());
        });
        if (watermark) DartExporter.paintWatermark(canvas, size);
        final picture = rec.endRecording();
        final image = await picture.toImage(px.w, px.h);
        picture.dispose();
        final data = await image.toByteData();
        image.dispose();
        if (data == null) throw const EngineException(EngineErrorCode.unknown, 'no pixels');
        return data.buffer.asUint8List();
      });
      var bytes = await _jpeg(rgba, px.w, px.h);
      if (retouchedLabel) bytes = PhotoExif.stamp(bytes, retouched: true);
      final dir = await (await dirs()).exports;
      final out = '${dir.path}/collage_${DateTime.now().microsecondsSinceEpoch}.jpg';
      await File(out).writeAsBytes(bytes, flush: true);
      return out;
    } finally {
      for (final i in cells) {
        i.dispose();
      }
    }
  }

  /// 칸을 다 덮는 정수 자리 네모 (작은 그림을 다시 늘리거나 줄이지 않게).
  static ui.Rect _whole(ui.Rect b) => ui.Rect.fromLTRB(
    b.left.floorToDouble(),
    b.top.floorToDouble(),
    b.right.ceilToDouble(),
    b.bottom.ceilToDouble(),
  );

  /// [_cell] 이 덜 그려졌으면 다시 (종이 바탕에 묻히면 마지막 그림에서는 못 알아본다).
  Future<ui.Image> _solidCell(CollagePhoto p, ui.Rect box) async {
    for (var i = 1; ; i++) {
      final cell = await _cell(p, box);
      final data = await cell.toByteData();
      if (data == null || !hasHoles(data.buffer.asUint8List()) || await isSeeThrough(p.path)) {
        return cell;
      }
      cell.dispose();
      if (i == solidTries) throw const EngineException(EngineErrorCode.gpuLost, 'holes');
      await untilOnScreen();
      await Future<void>.delayed(Duration(milliseconds: 150 * i));
    }
  }

  /// 칸 하나 크기로 자른 사진.
  Future<ui.Image> _cell(CollagePhoto p, ui.Rect box) async {
    final full = await photoSize(p.path);
    if (full == null) throw const EngineException(EngineErrorCode.decode, 'photo');
    final b = p.within(box.width, box.height, full.width / full.height);
    // 칸에 놓일 크기만큼만 푼다 (원본보다 크게는 안 푼다).
    final need = math.max(b.width, b.height).ceil().clamp(1, DartExporter.maxLongEdge);
    final source = await picture(p, longEdge: need);
    final whole = _whole(box);
    try {
      final rec = ui.PictureRecorder();
      // 정수 칸을 꽉 채운다 (소수 자리 끝줄이 반투명해지면 '덜 그려진 그림'으로 보인다). 어긋남은 1픽셀 안.
      paintCollagePhoto(ui.Canvas(rec), ui.Offset.zero & whole.size, p, source);
      final pic = rec.endRecording();
      final out = await pic.toImage(whole.width.round(), whole.height.round());
      pic.dispose();
      return out;
    } finally {
      source.dispose();
    }
  }

  /// 보낼 수 있는 값만 받는 함수에서 Isolate 를 연다 (live_photo.dart 참고).
  static Future<Uint8List> _jpeg(Uint8List rgba, int w, int h) => Isolate.run(
    () => img.encodeJpg(
      img.Image.fromBytes(width: w, height: h, bytes: rgba.buffer, numChannels: 4),
      quality: 95,
    ),
  );
}

final collageMakerProvider = Provider<CollageMaker>(
  (ref) => CollageMaker(
    exporter: ref.watch(dartExporterProvider),
    faces: ref.watch(faceStoreProvider),
    dirs: () => ref.read(appDirsProvider.future),
  ),
);
