import 'dart:math';
import 'dart:ui' show Offset, Rect;

import 'package:beautychange/features/editor/live/live_decor.dart';
import 'package:beautychange/features/editor/live/sticker_name.dart';
import 'package:edit_core/edit_core.dart';

/// 글자·스티커를 넣고 고치는 규칙 한 벌. 사진 편집기와 영상 보정이 같이 쓴다 (ADR 0042·0061).
mixin DecorDesk {
  /// 아래에서 위 순서.
  List<DecorLayer> get layers;
  void putLayers(List<DecorLayer> next);

  /// 고른 것의 번호.
  int? get pickedNumber;
  void pickNumber(int? n);

  /// 화면에 놓이는 자리 계산. 아직 모르면 null (가운데에 놓는다).
  DecorSpace? get decorSpace;

  /// 새로 넣는 것이 놓일 순서.
  int get topZ;

  /// 느낌 고르는 칸 뒤에 깔 사진.
  String? get sourcePath;

  /// 새 글자의 크기를 느낌보다 얼마나 키울지.
  double get textGrow => 1;

  /// 새로 넣는 것을 놓을 곳. 가장자리에서 조금 뗀다.
  Rect placeIn(Rect inner) => inner.deflate(inner.shortestSide * 0.05);

  DecorLayer? get pickedLayer => layers.where((l) => l.n == pickedNumber).firstOrNull;

  bool get canAddLayer => layers.length < DecorLayer.maxLayers;

  void changeLayer(DecorLayer layer) => putLayers([
    for (final l in layers)
      if (l.n == layer.n) layer else l,
  ]);

  /// 새 글자. [look] 을 고르지 않았으면 앞에 쓰던 글자의 모습을 이어 쓴다 (한 사진 안에서 어울리게).
  void addText(String text, {TextLook? look}) {
    if (text.trim().isEmpty) return;
    final like = look == null ? pickedLayer ?? layers.lastOrNull : null;
    final use = look ?? TextLook.of(like) ?? builtInTextLooks.first;
    final proto = DecorLayer(n: 0, x: 0.5, y: 0.5, size: 0.07, text: text.trim());
    _add(
      like == null
          ? use.dress(proto)
          : proto.copyWith(
              font: like.font,
              style: like.style,
              color: like.color,
              align: like.align,
            ),
      share: use.size * textGrow,
      place: Offset(use.x, use.y),
      turn: use.turn * pi / 180,
    );
  }

  /// 고른 글자를 다른 느낌으로. 자리는 그대로 두고(옮겨 놓았을 수 있다) 크기·기울기는 느낌대로.
  void dressText(TextLook look) {
    final l = pickedLayer;
    if (l == null || l.text == null) return;
    var next = look.dress(l);
    if (decorSpace case final s?) {
      next = fitDecor(
        next.copyWith(turn: s.angleBase(look.turn * pi / 180)),
        s,
        look.size * textGrow,
      );
    }
    changeLayer(next);
  }

  void addSticker(String id) {
    final own = MySticker.isMine(id);
    if (StickerDef.byId(id) == null && !own) return;
    final color = (pickedLayer ?? layers.lastOrNull)?.color ?? decorColors.first;
    _add(
      DecorLayer(n: 0, x: 0.5, y: 0.5, size: 0.2, sticker: id, color: color),
      share: own ? 0.55 : 0.3,
    );
  }

  /// [share] = 사진 짧은 변에 견준 처음 크기, [place] = 보이는 사진에서 놓을 자리 (0~1, 넘치지 않게 안으로 들인다).
  void _add(
    DecorLayer proto, {
    required double share,
    Offset place = const Offset(0.5, 0.5),
    double turn = 0,
  }) {
    final all = layers;
    if (!canAddLayer) return;
    final n = all.fold(0, (m, l) => max(m, l.n)) + 1;
    var layer = proto.copyWith(n: n, z: topZ);
    if (decorSpace case final s?) {
      final inner = s.inner;
      layer = fitDecor(layer.copyWith(turn: s.angleBase(turn)), s, share);
      // 가장자리에 붙이는 자리라도 여백을 두고, 상자가 밖으로 나가지 않게.
      final half = s.boxOf(layer).size / 2;
      final free = placeIn(inner);
      double keep(double v, double from, double to, double h) {
        final (lo, hi) = (from + h, to - h);
        return lo > hi ? (from + to) / 2 : v.clamp(lo, hi);
      }

      // 여러 개를 넣어도 똑같이 겹쳐 하나처럼 보이지 않게 조금씩 비켜 놓는다 (아래에 놓는 것은 위로).
      final step = 0.05 * (all.length % 5) * (place.dy > 0.5 ? -1 : 1);
      final at = Offset(
        keep(inner.left + inner.width * place.dx, free.left, free.right, half.width),
        keep(
              inner.top + inner.height * (place.dy.clamp(0, 1)),
              free.top,
              free.bottom,
              half.height,
            ) +
            inner.height * step,
      );
      final base = s.toBase(at);
      layer = layer.copyWith(x: base.dx, y: base.dy);
    }
    putLayers([...all, layer]);
    pickNumber(n);
  }

  /// 고른 글자를 다시 쓴다. 다 지웠으면 글자도 없앤다.
  void rewriteText(String text, {TextLook? look}) {
    if (look != null) dressText(look);
    final l = pickedLayer;
    if (l == null) return;
    text.trim().isEmpty ? deleteLayer() : changeLayer(l.copyWith(text: text.trim()));
  }

  void deleteLayer() {
    final n = pickedNumber;
    if (n == null) return;
    putLayers([
      for (final l in layers)
        if (l.n != n) l,
    ]);
    pickNumber(null);
  }

  void duplicateLayer() {
    final l = pickedLayer;
    if (l == null || !canAddLayer) return;
    final n = layers.fold(0, (m, e) => max(m, e.n)) + 1;
    putLayers([...layers, l.copyWith(n: n, z: topZ, x: min(l.x + 0.05, 1), y: min(l.y + 0.05, 1))]);
    pickNumber(n);
  }

  void bringToFront() {
    if (pickedLayer case final l?) changeLayer(l.copyWith(z: topZ));
  }

  void flipLayer() {
    if (pickedLayer case final l?) changeLayer(l.copyWith(flip: !l.flip));
  }
}

/// 짧은 변의 [share] 만 한 크기로, 사진을 넘으면 줄인다.
DecorLayer fitDecor(DecorLayer l, DecorSpace s, double share) {
  final inner = s.inner;
  final next = l.copyWith(size: share * inner.shortestSide / s.unit);
  final box = s.boxOf(next).size;
  final over = max(box.width / inner.width, box.height / inner.height) / 0.86;
  return over > 1 ? next.copyWith(size: next.size / over) : next;
}
