import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:beautychange/features/id_photo/id_photo_pixels.dart';
import 'package:beautychange/features/id_photo/person_mask.dart';

/// 사진마다 만든 사람 지도 기억 (미리보기·저장·도구 보이기 공통).
class PersonStore {
  new(this.segmenter);

  final PersonSegmenter segmenter;

  final _made = <String, Future<ui.Image?>>{};
  final _done = <String, ui.Image>{};

  /// 지도 그림의 긴 변.
  static const longEdge = 1024;

  /// 이만큼은 사람이어야·배경이어야 나눌 것이 있다.
  static const minShare = 0.02;

  /// 기억하는 사진 수.
  static const _keep = 3;

  /// 이미 만든 지도 (아직이거나 사람이 없으면 null). 이 창고 것이라 오래 쓸 쪽은 clone 한다.
  ui.Image? cached(String path) => _done[path];

  /// 사람 지도 (불투명 회색 그림). 사람이 없거나 못 가르면 null.
  Future<ui.Image?> maskFor(String path) => _made.putIfAbsent(path, () async {
    ui.Image? image;
    try {
      image = await _make(path);
    } on Object {
      image = null;
    }
    if (image != null) {
      _done[path] = image;
      while (_done.length > _keep) {
        final old = _done.keys.first;
        _done.remove(old)?.dispose();
        unawaited(_made.remove(old));
      }
    }
    return image;
  });

  Future<ui.Image?> _make(String path) async {
    final photo = await decodePhoto(path, maxLongEdge: longEdge);
    try {
      final mask = await segmenter.segment(photo);
      if (mask == null) return null;
      final data = await photo.toByteData();
      if (data == null) return null;
      final (w, h) = (photo.width, photo.height);
      final gray = await _refine(mask, data.buffer.asUint8List(), w, h);
      return gray == null ? null : await _image(gray, w, h);
    } finally {
      photo.dispose();
    }
  }

  /// 보낼 수 있는 값만 받는 함수에서 Isolate 를 연다 (live_photo.dart 참고).
  static Future<Uint8List?> _refine(PersonMask mask, Uint8List rgba, int w, int h) =>
      Isolate.run(() {
        final a = refineMask(mask, rgba, w, h);
        var sum = 0.0;
        for (final v in a) {
          sum += v;
        }
        final share = sum / a.length;
        if (share < minShare || share > 1 - minShare) return null;
        final out = Uint8List(w * h * 4);
        for (var i = 0; i < a.length; i++) {
          final v = (a[i] * 255).round();
          out[i * 4] = v;
          out[i * 4 + 1] = v;
          out[i * 4 + 2] = v;
          out[i * 4 + 3] = 255;
        }
        return out;
      });

  static Future<ui.Image> _image(Uint8List rgba, int w, int h) {
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(rgba, w, h, ui.PixelFormat.rgba8888, done.complete);
    return done.future;
  }
}
