import 'dart:async';
import 'dart:ui' as ui;

import 'package:beautychange/features/collage/collage_maker.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/foundation.dart';

/// 칸에 보일 그림들. 한 번에 하나씩 만들고(폰이 뜨거워지지 않게), 새 그림이 다 될 때까지 앞 그림을 보여 준다.
class CollagePictures {
  new(this._maker, {required this.onChanged, required this.onFailed});

  final CollageMaker _maker;
  final VoidCallback onChanged;
  final ValueChanged<String> onFailed;

  final _done = <(String, String?, int), ui.Image>{};
  List<CollagePhoto> _wanted = const [];
  bool _working = false;
  bool _closed = false;

  static (String, String?, int) _key(CollagePhoto p) =>
      (p.path, p.filter, p.filter == null ? 0 : p.amount);

  /// 이 사진에 보여 줄 그림. 아직이면 같은 사진의 앞 그림, 그것도 없으면 null.
  ui.Image? of(CollagePhoto p) {
    final exact = _done[_key(p)];
    if (exact != null) return exact;
    for (final e in _done.entries) {
      if (e.key.$1 == p.path) return e.value;
    }
    return null;
  }

  void want(Iterable<CollagePhoto> photos) {
    _wanted = [...photos];
    unawaited(_run());
  }

  Future<void> _run() async {
    if (_working) return;
    _working = true;
    try {
      while (!_closed) {
        final next = _wanted.where((p) => !_done.containsKey(_key(p))).firstOrNull;
        if (next == null) {
          _sweep();
          return;
        }
        ui.Image image;
        try {
          image = await _maker.picture(next);
        } on Object {
          if (_closed) return;
          _wanted = [
            for (final p in _wanted)
              if (p.path != next.path) p,
          ];
          onFailed(next.path);
          continue;
        }
        if (_closed) {
          image.dispose();
          return;
        }
        _done[_key(next)] = image;
        onChanged();
      }
    } finally {
      _working = false;
    }
  }

  /// 이제 안 쓰는 그림을 놓는다.
  void _sweep() {
    final keep = {for (final p in _wanted) _key(p)};
    _done.removeWhere((k, image) {
      if (keep.contains(k)) return false;
      image.dispose();
      return true;
    });
  }

  void dispose() {
    _closed = true;
    for (final i in _done.values) {
      i.dispose();
    }
    _done.clear();
  }
}
