import 'dart:convert';
import 'dart:math' as math;

import 'package:beautychange/features/editor/decor_desk.dart';
import 'package:beautychange/features/editor/live/live_decor.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';

/// 영상 위 글자·스티커 (ADR 0061). 자리와 크기는 저장될 칸(자른 뒤) 기준이라 미리보기와 저장이 같은 그림이다.
class VideoDecor extends ChangeNotifier with DecorDesk {
  final Map<String, List<DecorLayer>> _all = {for (final t in layerTools) t: []};
  String _tool = textTool;
  int? _picked;
  double _shape = 1;

  /// 지금 만지는 것이 글자인지 스티커인지. null 이면 보기만 한다.
  String? get tool => _open ? _tool : null;
  bool _open = false;

  void open(String? tool) {
    if (this.tool == tool) return;
    _open = tool != null;
    _tool = tool ?? _tool;
    _picked = null;
    notifyListeners();
  }

  List<Placed> get placed => stacked([
    for (final MapEntry(key: tool, value: list) in _all.entries)
      for (final l in list) (tool: tool, layer: l),
  ]);

  bool get isEmpty => _all.values.every((l) => l.isEmpty);

  /// 같은 꾸밈인지 견주는 글.
  String get signature => jsonEncode([
    for (final p in placed) [p.tool, p.layer.toJson()],
  ]);

  void clear() {
    for (final l in _all.values) {
      l.clear();
    }
    _picked = null;
    notifyListeners();
  }

  /// 저장될 비율(가로 ÷ 세로)이 바뀌었다. 놓은 것이 칸 밖으로 나가거나 갑자기 커지지 않게 새 칸에 맞춘다.
  void reshape(double shape) {
    if (shape == _shape) return;
    final old = decorSpace;
    _shape = shape;
    final now = decorSpace;
    for (final list in _all.values) {
      for (final (i, l) in list.indexed) {
        final next = fitDecor(l, now, l.size * old.unit / old.inner.shortestSide);
        final half = now.boxOf(next).size / 2;
        final (w, h) = (half.width / now.inner.width, half.height / now.inner.height);
        list[i] = next.copyWith(
          x: w >= 0.5 ? 0.5 : next.x.clamp(w, 1 - w),
          y: h >= 0.5 ? 0.5 : next.y.clamp(h, 1 - h),
        );
      }
    }
    notifyListeners();
  }

  /// 화면 크기 [outer] 에서의 자리.
  DecorSpace spaceIn(Size outer) => decorSpaceOf(_shape, outer);

  /// 크기를 정할 때 쓰는 자리. 화면 크기와 상관없이 같은 비율이면 된다.
  @override
  DecorSpace get decorSpace => spaceIn(Size(1000 * _shape, 1000));

  @override
  List<DecorLayer> get layers => _all[_tool]!;

  @override
  void putLayers(List<DecorLayer> next) {
    _all[_tool] = [...next];
    notifyListeners();
  }

  @override
  int? get pickedNumber => _open ? _picked : null;

  @override
  void pickNumber(int? n) {
    _picked = n;
    notifyListeners();
  }

  @override
  int get topZ => placed.fold(0, (z, p) => math.max(z, p.layer.z + 1));

  /// 폰에서 작게 틀어도 읽히게 사진 글자보다 크게.
  @override
  double get textGrow => 1.35;

  /// 세로 영상의 위아래는 올린 앱의 버튼·설명에 가려진다. 거기를 비우고 놓는다.
  @override
  Rect placeIn(Rect inner) {
    final free = super.placeIn(inner);
    if (_shape >= 0.9) return free;
    return Rect.fromLTRB(
      free.left,
      inner.top + inner.height * 0.1,
      free.right,
      inner.bottom - inner.height * 0.2,
    );
  }

  /// 느낌 칸 뒤에 깔 사진은 없다 (영상 파일은 그림으로 못 연다).
  @override
  String? get sourcePath => null;
}

/// 비율 [shape] 인 영상을 [outer] 에 꽉 채웠을 때의 자리 계산.
DecorSpace decorSpaceOf(double shape, Size outer) => DecorSpace(
  recipe: const LiveRecipe(),
  baseW: (1000 * shape).round(),
  baseH: 1000,
  outer: outer,
);

/// 놓은 것을 그린다. 스티커 그림은 [images] 에 풀려 있어야 보인다.
class VideoDecorPainter extends CustomPainter {
  const new(this.decor, this.images, {super.repaint});

  final VideoDecor decor;
  final StickerImages images;

  @override
  void paint(Canvas canvas, Size size) =>
      paintDecor(canvas, decor.spaceIn(size), decor.placed, images: images);

  @override
  bool shouldRepaint(VideoDecorPainter old) => true;
}
