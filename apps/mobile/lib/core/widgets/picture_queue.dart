import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

/// 화면에 보일 그림들을 뒤에서 만든다 (콜라주 칸·여러 장 보정 줄).
/// 한 번에 하나씩 만들고(폰이 뜨거워지지 않게), 새 그림이 다 될 때까지 같은 사진의 앞 그림을 보여 준다.
class PictureQueue<T> {
  new({
    required this.make,
    required this.keyOf,
    required this.pathOf,
    required this.onChanged,
    required this.onFailed,
  });

  final Future<ui.Image> Function(T item) make;

  /// 같으면 같은 그림.
  final Object Function(T item) keyOf;
  final String Function(T item) pathOf;
  final VoidCallback onChanged;
  final ValueChanged<String> onFailed;

  final _done = <Object, ({String path, ui.Image image})>{};
  List<T> _wanted = const [];
  bool _working = false;
  bool _closed = false;

  /// 보여 줄 그림. 아직이면 같은 사진의 가장 최근 그림, 그것도 없으면 null.
  ui.Image? of(T item) {
    final exact = _done[keyOf(item)];
    if (exact != null) return exact.image;
    final path = pathOf(item);
    return _done.values.where((d) => d.path == path).lastOrNull?.image;
  }

  void want(Iterable<T> items) {
    _wanted = [...items];
    unawaited(_run());
  }

  Future<void> _run() async {
    if (_working) return;
    _working = true;
    try {
      while (!_closed) {
        final next = _wanted.where((p) => !_done.containsKey(keyOf(p))).firstOrNull;
        if (next == null) {
          _sweep();
          return;
        }
        final path = pathOf(next);
        ui.Image image;
        try {
          image = await make(next);
        } on Object {
          if (_closed) return;
          _wanted = [
            for (final p in _wanted)
              if (pathOf(p) != path) p,
          ];
          onFailed(path);
          continue;
        }
        if (_closed) {
          image.dispose();
          return;
        }
        _done[keyOf(next)] = (path: path, image: image);
        _sweep();
        onChanged();
      }
    } finally {
      _working = false;
    }
  }

  /// 이제 안 쓰는 그림을 놓는다. 아직 만들 것이 남은 사진은 그동안 보여 줄 가장 최근 것 하나를 남긴다.
  void _sweep() {
    final keep = {for (final p in _wanted) keyOf(p)};
    final waiting = {
      for (final p in _wanted)
        if (!_done.containsKey(keyOf(p))) pathOf(p),
    };
    final latest = {
      for (final MapEntry(:key, :value) in _done.entries)
        if (waiting.contains(value.path)) value.path: key,
    };
    keep.addAll(latest.values);
    _done.removeWhere((k, d) {
      if (keep.contains(k)) return false;
      d.image.dispose();
      return true;
    });
  }

  void dispose() {
    _closed = true;
    for (final d in _done.values) {
      d.image.dispose();
    }
    _done.clear();
  }
}
