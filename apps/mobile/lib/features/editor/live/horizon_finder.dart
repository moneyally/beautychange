import 'dart:isolate';
import 'dart:typed_data';

import 'package:beautychange/features/editor/live/live_bend.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:edit_core/edit_core.dart';

/// 자동 수평 분석: 사진을 작게 풀어 곧은 선을 찾아 두고(사진마다 한 번), 펴기(다리 길이·원근)를 반영해 각도를 잰다.
///
/// [자동] 을 눌렀을 때만 돈다 — 저절로 돌리지 않고, 편집기를 열 때 할 일도 늘리지 않는다 (ADR 0053).
class HorizonFinder {
  final _lines = <String, Future<({List<Segment> lines, int w, int h})?>>{};

  /// 기억해 둘 사진 수 (편집기 하나에 한 장이면 충분하다).
  static const _keep = 4;

  /// 기운 각도(°). 기준으로 삼을 선이 없으면 null.
  Future<double?> tiltOf(String path, {Bend bend = Bend.none}) async {
    if (!_lines.containsKey(path) && _lines.length >= _keep) {
      _lines.remove(_lines.keys.first)?.ignore();
    }
    final found = await (_lines[path] ??= _find(path));
    if (found == null) {
      // 못 푼 사진은 다음에 다시 해 본다.
      _lines.remove(path)?.ignore();
      return null;
    }
    final (:lines, :w, :h) = found;
    if (bend.isNone) return Horizon.tiltOf(lines, w, h);
    final tall = (h * bend.grow).round();
    Segment bent(Segment s) {
      final a = bend.forward(s.x1 / w, s.y1 / h);
      final b = bend.forward(s.x2 / w, s.y2 / h);
      return (x1: a.dx * w, y1: a.dy * tall, x2: b.dx * w, y2: b.dy * tall);
    }

    return Horizon.tiltOf([for (final s in lines) bent(s)], w, tall);
  }

  static Future<({List<Segment> lines, int w, int h})?> _find(String path) async {
    try {
      final image = await decodePhoto(path, maxLongEdge: Horizon.longEdge);
      final Uint8List rgba;
      final (w, h) = (image.width, image.height);
      try {
        final data = await image.toByteData();
        if (data == null) return null;
        rgba = data.buffer.asUint8List();
      } finally {
        image.dispose();
      }
      return (lines: await _run(rgba, w, h), w: w, h: h);
    } on Object {
      return null;
    }
  }

  // 닫힘(closure)이 다른 것을 끌고 가지 않게 따로 둔다.
  static Future<List<Segment>> _run(Uint8List rgba, int w, int h) =>
      Isolate.run(() => Horizon.linesIn(rgba, w, h));
}
