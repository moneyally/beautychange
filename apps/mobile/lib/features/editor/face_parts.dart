import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beautychange/features/editor/hair_matte.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:beautychange/features/editor/live/live_tint.dart';
import 'package:beautychange/features/editor/live/per_face.dart';
import 'package:flutter/services.dart';
import 'package:flutter_litert/flutter_litert.dart';

/// 사진에서 머리카락·얼굴 살·몸 살을 나눈다 (ADR 0056). 전부 기기 안에서.
abstract interface class FacePartsFinder {
  /// [upright] 의 [box] (0~1) 안을 [LiteRtParts.side]×side 칸으로 나눈 가능성 (칸마다 [PartsGrid.classes] 개).
  Future<PartsGrid?> find(ui.Image upright, Rect box);
}

/// 모델 답: 칸마다 배경·머리카락·몸 살·얼굴 살·옷·기타 가능성 (합 1).
class PartsGrid {
  const new(this.side, this.values);

  static const classes = 6;
  static const hair = 1;
  static const body = 2;
  static const face = 3;
  static const clothes = 4;

  final int side;
  final Float32List values;
}

/// MediaPipe SelfieMulticlass (Apache-2.0) 를 8비트로 줄인 것 (`assets/models/`, 4.4MB). 만든 법은 그 폴더 README.
class LiteRtParts implements FacePartsFinder {
  static const side = 256;
  static const asset = 'assets/models/face_parts.tflite';

  static Uint8List? _model;

  @override
  Future<PartsGrid?> find(ui.Image upright, Rect box) async {
    final model = _model ??= (await rootBundle.load(asset)).buffer.asUint8List();
    final input = await squareInput(upright, box);
    final values = await _run(model, input);
    return PartsGrid(side, values);
  }

  /// [box] 를 256×256 으로 늘려 담은 픽셀 (모델에 넣는 그대로 — 화면 확인 도구도 쓴다).
  static Future<Uint8List> squareInput(ui.Image image, Rect box) async {
    final rec = ui.PictureRecorder();
    ui.Canvas(rec).drawImageRect(
      image,
      Rect.fromLTRB(
        box.left * image.width,
        box.top * image.height,
        box.right * image.width,
        box.bottom * image.height,
      ),
      const Rect.fromLTWH(0, 0, side * 1.0, side * 1.0),
      ui.Paint()..filterQuality = ui.FilterQuality.medium,
    );
    final pic = rec.endRecording();
    final small = await pic.toImage(side, side);
    pic.dispose();
    try {
      return (await small.toByteData())!.buffer.asUint8List();
    } finally {
      small.dispose();
    }
  }

  /// 보낼 수 있는 값만 받는 함수에서 Isolate 를 연다. 두 가닥만 쓴다 (발열).
  static Future<Float32List> _run(Uint8List model, Uint8List rgba) => Isolate.run(() {
    final options = InterpreterOptions()..threads = 2;
    final net = Interpreter.fromBuffer(model, options: options);
    try {
      final input = Float32List(side * side * 3);
      for (var i = 0, k = 0; i < rgba.length; i += 4) {
        input[k++] = rgba[i] / 255;
        input[k++] = rgba[i + 1] / 255;
        input[k++] = rgba[i + 2] / 255;
      }
      net.getInputTensor(0).data = input.buffer.asUint8List();
      net.invoke();
      final raw = Float32List.fromList(
        net
            .getOutputTensor(0)
            .data
            .buffer
            .asFloat32List(
              net.getOutputTensor(0).data.offsetInBytes,
              side * side * PartsGrid.classes,
            ),
      );
      return softmax(raw);
    } finally {
      net.close();
      options.delete();
    }
  });
}

/// 칸마다 [PartsGrid.classes] 개 점수 → 가능성.
Float32List softmax(Float32List v) {
  const n = PartsGrid.classes;
  for (var i = 0; i < v.length; i += n) {
    var top = v[i];
    for (var c = 1; c < n; c++) {
      top = math.max(top, v[i + c]);
    }
    var sum = 0.0;
    for (var c = 0; c < n; c++) {
      sum += v[i + c] = math.exp(v[i + c] - top);
    }
    for (var c = 0; c < n; c++) {
      v[i + c] /= sum;
    }
  }
  return v;
}

/// 사진마다 잰 것 기억 (미리보기·저장·도구 보이기 공통).
class PartsStore {
  new(this.finder, this.faces);

  final FacePartsFinder finder;
  final Future<List<FaceGeometry>> Function(String path) faces;

  final _made = <String, Future<FaceParts?>>{};

  /// 재는 그림의 긴 변.
  static const longEdge = 960;

  /// 기억하는 사진 수.
  static const _keep = 4;

  /// 얼굴이 없거나 못 나누면 null.
  Future<FaceParts?> partsFor(String path) {
    final had = _made[path];
    if (had != null) return had;
    while (_made.length >= _keep) {
      unawaited(_made.remove(_made.keys.first));
    }
    return _made[path] = _make(path).onError((_, _) => null);
  }

  Future<FaceParts?> _make(String path) async {
    final found = (await faces(path)).where((f) => f.usable).toList();
    if (found.isEmpty) return null;
    final photo = await decodePhoto(path, maxLongEdge: longEdge);
    try {
      final box = partsBox(found.map(faceBox), photo.width, photo.height);
      final grid = await finder.find(photo, box);
      if (grid == null) return null;
      // 옷이 네모 밖으로 이어지면(허리·전신 사진) 옷만 사진 전체로 한 번 더 잰다 — 사진마다 한 번, 그때만.
      final whole = wearCut(grid, box) ? await finder.find(photo, _all) : null;
      final px = (await photo.toByteData())!.buffer.asUint8List();
      var main = Rect.zero;
      for (final f in found) {
        final b = faceBox(f);
        if (b.width * b.height > main.width * main.height) main = b;
      }
      return await _measure(px, photo.width, photo.height, grid, box, whole, [
        for (final f in found) _spotsOf(f),
      ], found.length > 1 ? main : null);
    } finally {
      photo.dispose();
    }
  }

  static Future<FaceParts> _measure(
    Uint8List rgba,
    int w,
    int h,
    PartsGrid grid,
    Rect box,
    PartsGrid? whole,
    List<FaceSpots> faces,
    Rect? main,
  ) => Isolate.run(() => partsFrom(rgba, w, h, grid, box, faces, main: main, whole: whole));

  static const _all = Rect.fromLTRB(0, 0, 1, 1);

  static FaceSpots _spotsOf(FaceGeometry f) {
    Offset mid(List<Offset> p) => p.reduce((a, b) => a + b) / p.length.toDouble();
    return (width: faceBox(f).width, leftEye: mid(f.leftEye), rightEye: mid(f.rightEye));
  }
}

/// 얼굴 둘레만 크게 잘라 넣는다: 사진 전체를 256 칸으로 줄이면 머리 끝이 뭉개진다. 머리 길이·어깨까지 넉넉히.
Rect partsBox(Iterable<Rect> faces, int w, int h) {
  var box = Rect.zero;
  for (final f in faces) {
    final s = math.max(f.width * w, f.height * h);
    final around = Rect.fromLTRB(
      f.left - s * 1.3 / w,
      f.top - s * 0.9 / h,
      f.right + s * 1.3 / w,
      f.bottom + s * 2.0 / h,
    );
    box = box == Rect.zero ? around : box.expandToInclude(around);
  }
  return box.intersect(const Rect.fromLTRB(0, 0, 1, 1));
}

/// 모델 답([box] 안) → 사진 크기 지도로 옮기고 머리카락 결에 맞춰 다듬은 뒤 잰다.
/// 여러 명이면 [main] 얼굴 둘레의 목만 — 남의 살색에 맞추지 않게.
/// [whole] = 사진 전체로 잰 모델 답 (옷이 [box] 밖으로 이어질 때만, 옷 지도에만 쓴다).
FaceParts partsFrom(
  Uint8List rgba,
  int w,
  int h,
  PartsGrid grid,
  Rect box,
  List<FaceSpots> faces, {
  Rect? main,
  PartsGrid? whole,
}) {
  final n = w * h;
  Uint8List spreadOf(PartsGrid grid, Rect box, int klass) {
    final side = grid.side;
    final out = Uint8List(n);
    for (var y = 0; y < h; y++) {
      final v = ((y + 0.5) / h - box.top) / box.height * side - 0.5;
      if (v < -0.5 || v > side - 0.5) continue;
      final y0 = v.floor().clamp(0, side - 1);
      final y1 = math.min(y0 + 1, side - 1);
      final fy = (v - y0).clamp(0.0, 1.0);
      for (var x = 0; x < w; x++) {
        final u = ((x + 0.5) / w - box.left) / box.width * side - 0.5;
        if (u < -0.5 || u > side - 0.5) continue;
        final x0 = u.floor().clamp(0, side - 1);
        final x1 = math.min(x0 + 1, side - 1);
        final fx = (u - x0).clamp(0.0, 1.0);
        double p(int px, int py) => grid.values[(py * side + px) * PartsGrid.classes + klass];
        final top = p(x0, y0) * (1 - fx) + p(x1, y0) * fx;
        final low = p(x0, y1) * (1 - fx) + p(x1, y1) * fx;
        out[y * w + x] = ((top * (1 - fy) + low * fy) * 255).round();
      }
    }
    return out;
  }

  Uint8List spread(int klass) => spreadOf(grid, box, klass);
  final skin = refineParts(spread(PartsGrid.body), rgba, w, h, from: 0.08, to: 0.6);
  final body = Uint8List.fromList([for (final v in skin) (v * 255).round()]);
  if (main != null) {
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final dx = ((x + 0.5) / w - main.center.dx).abs() / main.width;
        final dy = ((y + 0.5) / h - main.bottom) / main.height;
        // 목·가슴께까지만. 끝은 부드럽게.
        final near =
            (1.6 - dx * 1.6).clamp(0.0, 1.0) *
            (2.0 - dy).clamp(0.0, 1.0) *
            (dy * 4 + 2).clamp(0.0, 1.0);
        body[y * w + x] = (body[y * w + x] * near).round();
      }
    }
  }
  final face = spread(PartsGrid.face);
  // 옷이 잰 네모의 끝(사진 끝이 아닌 쪽)까지 닿으면 네모 밖에도 옷이 있다 → 사진 전체로 잰 답으로.
  // 그것도 없으면 옷 지도를 안 만든다 (색이 가슴께에서 끊겨 보인다).
  final wearRaw = whole != null
      ? spreadOf(whole, const Rect.fromLTRB(0, 0, 1, 1), PartsGrid.clothes)
      : wearCut(grid, box)
      ? null
      : spread(PartsGrid.clothes);
  final wear = wearRaw == null ? null : refineParts(wearRaw, rgba, w, h, from: 0.15, to: 0.6);
  return measureParts(
    rgba,
    w,
    h,
    hair: hairMatte(
      rgba,
      w,
      h,
      hair: spread(PartsGrid.hair),
      body: spread(PartsGrid.body),
      face: face,
      faces: faces,
    ),
    body: body,
    face: face,
    clothes: wear == null ? null : Uint8List.fromList([for (final v in wear) (v * 255).round()]),
  );
}

/// 옷이 [box] 의 끝 가운데 사진 끝이 아닌 쪽에 [wearEdgeShare] 넘게 닿아 있나 (ADR 0079).
bool wearCut(PartsGrid grid, Rect box) {
  final side = grid.side;
  bool worn(int x, int y) =>
      grid.values[(y * side + x) * PartsGrid.classes + PartsGrid.clothes] > 0.5;
  double share(Iterable<(int, int)> cells) {
    var (n, on) = (0, 0);
    for (final (x, y) in cells) {
      n++;
      if (worn(x, y)) on++;
    }
    return on / n;
  }

  final last = side - 1;
  final edges = [
    if (box.bottom < wearPhotoEdge) [for (var x = 0; x < side; x++) (x, last)],
    if (box.top > 1 - wearPhotoEdge) [for (var x = 0; x < side; x++) (x, 0)],
    if (box.left > 1 - wearPhotoEdge) [for (var y = 0; y < side; y++) (0, y)],
    if (box.right < wearPhotoEdge) [for (var y = 0; y < side; y++) (last, y)],
  ];
  return edges.any((e) => share(e) > wearEdgeShare);
}

/// 네모 한 변에서 옷 칸이 이만큼 넘으면 네모 밖으로 이어진다고 본다.
const wearEdgeShare = 0.05;

/// 네모 끝이 이보다 바깥이면 사진 끝으로 본다 (0~1).
const wearPhotoEdge = 0.995;
