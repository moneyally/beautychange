import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// [child] 를 바뀔 때만 한 번 그려 그림으로 굳혀 두고, 그다음부터는 그 그림 한 장만 보여준다.
///
/// 플러터의 그래픽 엔진(Impeller)은 다시 쓸 그림을 기억하지 않는다 (엔진 소스 세 표면 모두 `EnableRasterCache() → false`).
/// 그래서 사진 옆의 작은 움직임(고른 얼굴 테두리가 사라지기, 막대, 글자 누름 물결) 한 장마다 피부 셰이더와
/// 화장 번짐이 전부 다시 돌았다 — 폰이 뜨거워지고, 느린 그래픽에서는 시간 초과로 앱이 꺼졌다 (2026-12-24 아이폰 흉내 폰).
class Baked extends SingleChildRenderObjectWidget {
  const new({
    super.key,
    required this.pixelWidth,
    required super.child,
    this.epoch = 0,
    this.maxEdge = RenderBaked.maxLongEdge,
  });

  /// 안에 든 그림의 원래 가로 픽셀. 화면 칸보다 크면 그만큼 크게 굳혀 확대해도 덜 흐리다.
  final int pixelWidth;

  /// 바꾸면 다시 굳힌다 (앱이 뒤에 있는 동안엔 그래픽을 못 써 빈 그림이 남을 수 있다).
  final int epoch;

  /// 굳힌 그림의 긴 변 상한. 막대를 끄는 동안 작게 굳혀 셰이더가 칠할 점을 줄인다.
  final double maxEdge;

  @override
  RenderBaked createRenderObject(BuildContext context) =>
      RenderBaked(MediaQuery.devicePixelRatioOf(context), pixelWidth, epoch, maxEdge);

  @override
  void updateRenderObject(BuildContext context, RenderBaked renderObject) =>
      renderObject.update(MediaQuery.devicePixelRatioOf(context), pixelWidth, epoch, maxEdge);
}

class RenderBaked extends RenderProxyBox {
  new(this._ratio, this._pixelWidth, this._epoch, [this._maxEdge = maxLongEdge]);

  double _ratio;
  int _pixelWidth;
  int _epoch;
  double _maxEdge;
  ui.Image? _image;

  /// 지금까지 굳힌 횟수 (시험이 헛일을 안 하는지 센다).
  @visibleForTesting
  int bakes = 0;

  /// 지금 굳혀 둔 그림의 긴 변.
  @visibleForTesting
  int get edge => math.max(_image?.width ?? 0, _image?.height ?? 0);

  /// 지금 굳혀 둔 그림 (기기 시험이 픽셀을 읽어 빈 칸을 센다). 읽는 쪽은 clone 해서 쓰고 놓는다.
  @visibleForTesting
  ui.Image? get image => _image;

  /// 굳힌 그림의 긴 변 상한 (큰 태블릿에서 메모리를 아낀다).
  static const maxLongEdge = 2400.0;

  void update(double ratio, int pixelWidth, int epoch, double maxEdge) {
    if (ratio == _ratio && pixelWidth == _pixelWidth && epoch == _epoch && maxEdge == _maxEdge) {
      return;
    }
    _maxEdge = maxEdge;
    _ratio = ratio;
    _pixelWidth = pixelWidth;
    _epoch = epoch;
    markNeedsPaint();
  }

  // 따로 그리는 칸이라, [paint] 는 안에 든 것이 바뀌었을 때만 불린다.
  @override
  bool get isRepaintBoundary => true;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (size.isEmpty) return;
    final scale = math.min(math.max(_ratio, _pixelWidth / size.width), _maxEdge / size.longestSide);
    bakes++;
    final layer = OffsetLayer();
    final inner = PaintingContext(layer, Offset.zero & size);
    super.paint(inner, Offset.zero);
    // 안쪽을 다 그렸다고 알려야 그림으로 뜰 수 있다 (Flutter SnapshotWidget 과 같은 길).
    // ignore: invalid_use_of_protected_member
    inner.stopRecordingIfNeeded();
    final image = layer.toImageSync(Offset.zero & size, pixelRatio: scale);
    layer.dispose();
    _image?.dispose();
    _image = image;
    context.canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      offset & size,
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }
}
