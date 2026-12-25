import 'dart:math' as math;

import 'package:meta/meta.dart';

/// 콜라주 계산 (ADR 0049). 틀의 원본은 `ssot/collages.yaml`. 미리보기와 저장이 이 계산 하나를 같이 쓴다.

/// 네모 (왼쪽 위에서). 단위는 부르는 쪽이 정한다.
@immutable
class CollageBox {
  const new(this.left, this.top, this.width, this.height);

  final double left;
  final double top;
  final double width;
  final double height;

  double get right => left + width;
  double get bottom => top + height;

  bool contains(double x, double y) => x >= left && x < right && y >= top && y < bottom;

  @override
  bool operator ==(Object other) =>
      other is CollageBox &&
      other.left == left &&
      other.top == top &&
      other.width == width &&
      other.height == height;

  @override
  int get hashCode => Object.hash(left, top, width, height);

  @override
  String toString() => 'CollageBox($left, $top, $width, $height)';
}

/// 두 칸 사이 끌 수 있는 금.
@immutable
class CollageDivider {
  const new({
    required this.path,
    required this.index,
    required this.sideBySide,
    required this.x,
    required this.y,
    required this.length,
    required this.span,
  });

  /// 이 금이 든 나눔까지 가는 길 (자식 번호들).
  final List<int> path;

  /// [index] 번째와 다음 칸 사이.
  final int index;

  /// true = 옆으로 나란히 → 금은 세로줄, 좌우로 끈다.
  final bool sideBySide;

  /// 금 가운데.
  final double x;
  final double y;

  /// 금 길이.
  final double length;

  /// 칸들이 나눠 갖는 전체 길이 (끈 거리를 몫으로 바꿀 때).
  final double span;
}

/// 사진 칸 나누기.
@immutable
sealed class CollageNode {
  const new();

  /// ssot 의 tree 글. 틀리면 [FormatException].
  factory parse(String text) => _TreeReader(text).read();

  /// 사진 칸 수.
  int get cells;

  void _place(CollageBox box, double gap, List<CollageBox> out);
  void _dividers(CollageBox box, double gap, List<int> path, List<CollageDivider> out);

  /// 사진 칸들 (적힌 순서).
  List<CollageBox> place(CollageBox box, double gap) {
    final out = <CollageBox>[];
    _place(box, gap, out);
    return out;
  }

  List<CollageDivider> dividers(CollageBox box, double gap) {
    final out = <CollageDivider>[];
    _dividers(box, gap, const [], out);
    return out;
  }

  /// 금을 [delta] (전체 길이 대비) 만큼 옮긴 새 나눔. 두 칸 다 [minCollageShare] 밑으로는 안 줄어든다.
  CollageNode moved(List<int> path, int index, double delta);
}

/// 금을 끌어도 칸이 이보다 작아지지 않는다 (그 나눔 전체 대비).
const minCollageShare = 0.12;

/// 사진 한 칸.
class CollageCell extends CollageNode {
  const new();

  @override
  int get cells => 1;

  @override
  void _place(CollageBox box, double gap, List<CollageBox> out) => out.add(box);

  @override
  void _dividers(CollageBox box, double gap, List<int> path, List<CollageDivider> out) {}

  @override
  CollageNode moved(List<int> path, int index, double delta) => this;

  @override
  bool operator ==(Object other) => other is CollageCell;

  @override
  int get hashCode => 1;
}

/// 옆으로 또는 위아래로 나눔.
class CollageSplit extends CollageNode {
  const new({required this.sideBySide, required this.children, required this.weights});

  final bool sideBySide;
  final List<CollageNode> children;
  final List<double> weights;

  @override
  int get cells => children.fold(0, (n, c) => n + c.cells);

  double get _sum => weights.fold(0, (a, b) => a + b);

  double _span(CollageBox b, double gap) =>
      math.max(0, (sideBySide ? b.width : b.height) - gap * (children.length - 1));

  List<CollageBox> _boxes(CollageBox b, double gap) {
    final span = _span(b, gap);
    final sum = _sum;
    final out = <CollageBox>[];
    var at = sideBySide ? b.left : b.top;
    for (final w in weights) {
      final size = span * w / sum;
      out.add(
        sideBySide ? CollageBox(at, b.top, size, b.height) : CollageBox(b.left, at, b.width, size),
      );
      at += size + gap;
    }
    return out;
  }

  @override
  void _place(CollageBox box, double gap, List<CollageBox> out) {
    for (final (i, b) in _boxes(box, gap).indexed) {
      children[i]._place(b, gap, out);
    }
  }

  @override
  void _dividers(CollageBox box, double gap, List<int> path, List<CollageDivider> out) {
    final boxes = _boxes(box, gap);
    for (final (i, b) in boxes.indexed) {
      if (i < boxes.length - 1) {
        out.add(
          CollageDivider(
            path: path,
            index: i,
            sideBySide: sideBySide,
            x: sideBySide ? b.right + gap / 2 : b.left + b.width / 2,
            y: sideBySide ? b.top + b.height / 2 : b.bottom + gap / 2,
            length: sideBySide ? b.height : b.width,
            span: _span(box, gap),
          ),
        );
      }
      children[i]._dividers(b, gap, [...path, i], out);
    }
  }

  @override
  CollageNode moved(List<int> path, int index, double delta) {
    if (path.isNotEmpty) {
      final at = path.first;
      if (at < 0 || at >= children.length) return this;
      return CollageSplit(
        sideBySide: sideBySide,
        children: [
          for (final (i, c) in children.indexed)
            if (i == at) c.moved(path.sublist(1), index, delta) else c,
        ],
        weights: weights,
      );
    }
    if (index < 0 || index >= children.length - 1 || !delta.isFinite) return this;
    final sum = _sum;
    final a = weights[index] / sum;
    final b = weights[index + 1] / sum;
    // 이미 최소보다 좁은 칸(칸이 많은 틀)은 더 줄이지만 않는다.
    final low = math.min(minCollageShare, math.min(a, b));
    final to = (a + delta).clamp(low, a + b - low);
    return CollageSplit(
      sideBySide: sideBySide,
      children: children,
      weights: [
        for (final (i, w) in weights.indexed)
          if (i == index) to else if (i == index + 1) a + b - to else w / sum,
      ],
    );
  }

  @override
  bool operator ==(Object other) =>
      other is CollageSplit &&
      other.sideBySide == sideBySide &&
      _same(other.children, children) &&
      _same(other.weights, weights);

  static bool _same(List<Object> a, List<Object> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(sideBySide, Object.hashAll(children), Object.hashAll(weights));
}

class _TreeReader {
  new(String text) : _s = text.replaceAll(' ', '');

  final String _s;
  int _i = 0;

  CollageNode read() {
    final (node, _) = _node();
    if (_i != _s.length) throw _bad();
    return node;
  }

  FormatException _bad() => FormatException('콜라주 틀을 읽을 수 없어요', _s, _i);

  (CollageNode, double) _node() {
    final m = RegExp(r'\d+(\.\d+)?').matchAsPrefix(_s, _i);
    var weight = 1.0;
    if (m != null) {
      weight = double.parse(m.group(0)!);
      _i = m.end;
      if (weight <= 0) throw _bad();
    }
    final c = _i < _s.length ? _s[_i] : '';
    if (c == 'o') {
      _i++;
      return (const CollageCell(), weight);
    }
    if ((c != 'h' && c != 'v') || _i + 1 >= _s.length || _s[_i + 1] != '(') throw _bad();
    _i += 2;
    final children = <CollageNode>[];
    final weights = <double>[];
    while (true) {
      final (node, w) = _node();
      children.add(node);
      weights.add(w);
      if (_i >= _s.length) throw _bad();
      final next = _s[_i++];
      if (next == ')') break;
      if (next != ',') {
        _i--;
        throw _bad();
      }
    }
    if (children.length < 2) throw _bad();
    return (
      CollageSplit(
        sideBySide: c == 'h',
        children: List.unmodifiable(children),
        weights: List.unmodifiable(weights),
      ),
      weight,
    );
  }
}

/// 네컷처럼 종이가 정해진 틀의 값.
@immutable
class CollageStrip {
  const new({required this.aspect, required this.footer, required this.margin, required this.gap});

  /// 가로 ÷ 세로.
  final double aspect;

  /// 아래 글자 자리 (종이 높이 대비).
  final double footer;

  /// 종이 여백·칸 사이 (짧은 변 대비).
  final double margin;
  final double gap;
}

/// 틀 하나.
@immutable
class CollageLayout {
  const new({required this.id, required this.photos, required this.tree, this.strip});

  final String id;
  final int photos;
  final String tree;

  /// 네컷 틀이면 그 값.
  final CollageStrip? strip;

  CollageNode get node => CollageNode.parse(tree);
}

/// 칸에 넣은 사진 한 장과 그 자리.
@immutable
class CollagePhoto {
  const new({
    required this.path,
    this.turns = 0,
    this.flip = false,
    this.zoom = 1,
    this.cx = 0.5,
    this.cy = 0.5,
    this.filter,
    this.amount = 100,
  });

  final String path;

  /// 시계 방향 90° 몇 번.
  final int turns;

  /// 돌린 다음 좌우 뒤집기.
  final bool flip;

  /// 칸을 꽉 채운 크기의 몇 배 (1 이상).
  final double zoom;

  /// 칸 가운데에 올 자리. 돌리고 뒤집은 뒤 보이는 사진 기준 0~1.
  /// 칸 모양이 바뀌어도 이 자리(얼굴)를 가운데에 두려고 한다 — 빈 데가 안 보이게 밀리는 만큼만 밀린다.
  final double cx;
  final double cy;

  final String? filter;
  final int amount;

  static const maxZoom = 4.0;

  CollagePhoto copyWith({
    int? turns,
    bool? flip,
    double? zoom,
    double? cx,
    double? cy,
    int? amount,
  }) => CollagePhoto(
    path: path,
    turns: turns ?? this.turns,
    flip: flip ?? this.flip,
    zoom: zoom ?? this.zoom,
    cx: cx ?? this.cx,
    cy: cy ?? this.cy,
    filter: filter,
    amount: amount ?? this.amount,
  );

  CollagePhoto withFilter(String? id, int amount) => CollagePhoto(
    path: path,
    turns: turns,
    flip: flip,
    zoom: zoom,
    cx: cx,
    cy: cy,
    filter: id,
    amount: amount,
  );

  /// 보이는 대로 시계 방향 90°. 보던 자리는 그대로 따라간다.
  CollagePhoto turned() => copyWith(turns: (turns + (flip ? 3 : 1)) % 4, cx: 1 - cy, cy: cx);

  /// 보이는 대로 좌우 뒤집기.
  CollagePhoto flipped() => copyWith(flip: !flip, cx: 1 - cx);

  /// 칸 안에서 사진이 놓이는 네모 (돌리고 뒤집은 뒤 모습, 칸 왼쪽 위 기준). 늘 칸을 꽉 채운다.
  /// [aspect] = 원본의 가로 ÷ 세로.
  CollageBox within(double cellW, double cellH, double aspect) {
    final a = turns.isOdd ? 1 / aspect : aspect;
    final z = zoom.clamp(1.0, maxZoom);
    final w = math.max(cellW, cellH * a) * z;
    final h = w / a;
    return CollageBox(
      (cellW / 2 - cx * w).clamp(math.min(cellW - w, 0), 0.0),
      (cellH / 2 - cy * h).clamp(math.min(cellH - h, 0), 0.0),
      w,
      h,
    );
  }

  /// 손가락으로 [dx]·[dy] 만큼 밀고 [scale] 배 벌린 뒤. ([fx], [fy]) = 손가락 가운데 (칸 기준) — 그 자리가 손가락을 따라온다.
  CollagePhoto dragged({
    required double cellW,
    required double cellH,
    required double aspect,
    double dx = 0,
    double dy = 0,
    double scale = 1,
    double? fx,
    double? fy,
  }) {
    final from = within(cellW, cellH, aspect);
    final z = (zoom * scale).clamp(1.0, maxZoom);
    final k = z / zoom.clamp(1.0, maxZoom);
    final x = fx ?? cellW / 2;
    final y = fy ?? cellH / 2;
    final w = from.width * k;
    final h = from.height * k;
    // 잡은 자리가 손가락 밑에 남게 놓고, 빈 데가 보이면 안쪽으로 민다.
    final left = (x + dx - (x - from.left) * k).clamp(math.min(cellW - w, 0), 0.0);
    final top = (y + dy - (y - from.top) * k).clamp(math.min(cellH - h, 0), 0.0);
    return copyWith(zoom: z, cx: (cellW / 2 - left) / w, cy: (cellH / 2 - top) / h);
  }

  @override
  bool operator ==(Object other) =>
      other is CollagePhoto &&
      other.path == path &&
      other.turns == turns &&
      other.flip == flip &&
      other.zoom == zoom &&
      other.cx == cx &&
      other.cy == cy &&
      other.filter == filter &&
      other.amount == amount;

  @override
  int get hashCode => Object.hash(path, turns, flip, zoom, cx, cy, filter, amount);
}

/// 콜라주 한 장의 모든 값.
@immutable
class Collage {
  const new({
    required this.layout,
    required this.node,
    required this.photos,
    required this.aspect,
    required this.paper,
    this.margin = 24,
    this.gap = 24,
    this.radius = 0,
    this.footer = '',
  });

  /// 틀 [layout] 로 처음 값. [photos] 가 모자라면 빈 칸.
  factory start(
    CollageLayout layout, {
    required List<CollagePhoto> photos,
    required double aspect,
    required String paper,
    String footer = '',
  }) => Collage(
    layout: layout,
    node: layout.node,
    photos: _fill(photos, layout.photos),
    aspect: aspect,
    paper: paper,
    footer: footer,
  );

  static List<CollagePhoto?> _fill(List<CollagePhoto?> photos, int n) =>
      List.unmodifiable([...photos.take(n), for (var i = photos.length; i < n; i++) null]);

  final CollageLayout layout;

  /// 금을 옮긴 지금 나눔 (처음엔 틀 그대로).
  final CollageNode node;
  final List<CollagePhoto?> photos;

  /// 고른 종이 비율 (가로 ÷ 세로). 네컷 틀은 [paperAspect] 가 틀 값을 쓴다.
  final double aspect;

  /// "#RRGGBB".
  final String paper;

  /// 바깥 여백·칸 사이·모서리 둥글기 (0~100).
  final int margin;
  final int gap;
  final int radius;

  /// 네컷 아래 글자. 비면 안 그린다.
  final String footer;

  double get paperAspect => layout.strip?.aspect ?? aspect;

  bool get full => photos.every((p) => p != null);
  int get empty => photos.where((p) => p == null).length;

  /// 슬라이더 100 일 때 종이 짧은 변 대비.
  static const spaceMax = 0.12;

  /// 슬라이더 100 = 칸 짧은 변의 절반 (동그라미).
  static const radiusMax = 0.5;

  Collage copyWith({
    CollageNode? node,
    List<CollagePhoto?>? photos,
    double? aspect,
    String? paper,
    int? margin,
    int? gap,
    int? radius,
    String? footer,
  }) => Collage(
    layout: layout,
    node: node ?? this.node,
    photos: photos == null ? this.photos : List.unmodifiable(photos),
    aspect: aspect ?? this.aspect,
    paper: paper ?? this.paper,
    margin: margin ?? this.margin,
    gap: gap ?? this.gap,
    radius: radius ?? this.radius,
    footer: footer ?? this.footer,
  );

  /// 틀 바꾸기. 넣은 사진은 앞에서부터 채우고, 남는 사진은 [spare] 로 돌려준다 (다시 큰 틀로 가면 되살린다).
  ({Collage collage, List<CollagePhoto> spare}) withLayout(
    CollageLayout to, {
    List<CollagePhoto> spare = const [],
  }) {
    final all = [...photos.nonNulls, ...spare];
    return (
      collage: Collage(
        layout: to,
        node: to.node,
        photos: _fill(all, to.photos),
        aspect: aspect,
        paper: paper,
        margin: margin,
        gap: gap,
        radius: radius,
        footer: footer,
      ),
      spare: all.length > to.photos ? all.sublist(to.photos) : const [],
    );
  }

  Collage withPhoto(int i, CollagePhoto? p) => copyWith(
    photos: [
      for (final (j, q) in photos.indexed)
        if (j == i) p else q,
    ],
  );

  /// 두 칸 사진 맞바꾸기.
  Collage swapped(int a, int b) => copyWith(
    photos: [
      for (final (i, p) in photos.indexed)
        if (i == a) photos[b] else if (i == b) photos[a] else p,
    ],
  );

  /// 빈 칸을 앞에서부터 채운다. 못 넣은 사진은 버린다.
  Collage filled(List<CollagePhoto> more) {
    final left = [...more];
    return copyWith(
      photos: [for (final p in photos) p ?? (left.isEmpty ? null : left.removeAt(0))],
    );
  }

  /// 종이 [w]×[h] 에서 사진이 놓일 큰 네모와 칸 사이.
  ({CollageBox box, double gap}) _inner(double w, double h) {
    final short = math.min(w, h);
    final s = layout.strip;
    if (s == null) {
      final m = short * spaceMax * margin / 100;
      return (box: CollageBox(m, m, w - m * 2, h - m * 2), gap: short * spaceMax * gap / 100);
    }
    final m = short * s.margin;
    return (box: CollageBox(m, m, w - m * 2, h * (1 - s.footer) - m), gap: short * s.gap);
  }

  List<CollageBox> boxes(double w, double h) {
    final i = _inner(w, h);
    return node.place(i.box, i.gap);
  }

  List<CollageDivider> dividers(double w, double h) {
    final i = _inner(w, h);
    return node.dividers(i.box, i.gap);
  }

  /// 네컷 아래 글자 자리. 아니면 null.
  CollageBox? footerBox(double w, double h) {
    final s = layout.strip;
    if (s == null) return null;
    final m = math.min(w, h) * s.margin;
    final top = h * (1 - s.footer);
    return CollageBox(m, top, w - m * 2, h - top);
  }

  /// 칸 [b] 의 모서리 반지름.
  double cornerOf(CollageBox b) => math.min(b.width, b.height) * radiusMax * radius / 100;
}
