import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

/// 필터 LUT 표를 앱 자산에서 읽는다 (한 번 읽은 건 기억). 편집 사진은 뒤 카메라 사진으로 보고 뒤 LUT 를 쓴다.
class LutCache {
  final _tables = <String, Future<LutTable>>{};

  Future<LutTable> table(String filterId, {AssetBundle? bundle}) {
    final f = builtInFilters.where((d) => d.id == filterId).firstOrNull;
    if (f == null) return Future.error(ArgumentError('모르는 필터: $filterId'));
    final asset = f.lutAsset(CameraLens.rear);
    return _tables.putIfAbsent(asset, () async {
      final data = await (bundle ?? rootBundle).load(asset);
      return await Isolate.run(() => decodeLutPng(data.buffer.asUint8List()));
    });
  }
}

/// 앱 LUT PNG(16비트 띠) → 표. 띠 모양이 아니면 FormatException.
LutTable decodeLutPng(Uint8List bytes) {
  final image = img.decodePng(bytes);
  if (image == null) throw const FormatException('LUT PNG 를 읽을 수 없어요');
  final size = image.height;
  if (image.width != size * size) throw const FormatException('LUT 띠 크기가 맞지 않아요');
  final px = <int>[];
  for (final p in image) {
    px
      ..add(p.r.toInt())
      ..add(p.g.toInt())
      ..add(p.b.toInt());
  }
  return LutTable.fromStrip(size, px, channels: 3, maxValue: image.maxChannelValue.toInt());
}

/// 사진 파일을 긴 변 [maxLongEdge] 이하로 풀어 ui.Image 로.
Future<ui.Image> decodePhoto(String path, {required int maxLongEdge}) async {
  final bytes = await File(path).readAsBytes();
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  final desc = await ui.ImageDescriptor.encoded(buffer);
  final long = math.max(desc.width, desc.height);
  final scale = maxLongEdge > 0 && long > maxLongEdge ? maxLongEdge / long : 1.0;
  final codec = await desc.instantiateCodec(
    targetWidth: (desc.width * scale).round(),
    targetHeight: (desc.height * scale).round(),
  );
  final frame = await codec.getNextFrame();
  codec.dispose();
  desc.dispose();
  buffer.dispose();
  return frame.image;
}

/// ui.Image 에 LUT 를 끝까지(강도 1) 씌운 새 그림. 무거운 일은 Isolate 에서.
Future<ui.Image> bakeLut(ui.Image source, LutTable lut, {double amount = 1}) async {
  final data = await source.toByteData();
  if (data == null) throw StateError('픽셀을 읽지 못했어요');
  final rgba = data.buffer.asUint8List();
  final out = await Isolate.run(() => applyLutRgba(rgba, lut, amount));
  final buffer = await ui.ImmutableBuffer.fromUint8List(out);
  final desc = ui.ImageDescriptor.raw(
    buffer,
    width: source.width,
    height: source.height,
    pixelFormat: ui.PixelFormat.rgba8888,
  );
  final codec = await desc.instantiateCodec();
  final frame = await codec.getNextFrame();
  codec.dispose();
  desc.dispose();
  buffer.dispose();
  return frame.image;
}

/// 같은 레시피를 캔버스에 그린다 (미리보기·저장 공통): 원본 → 필터(섞기) → 색 행렬 → 돌리기·뒤집기.
void paintRecipe(Canvas canvas, Size size, ui.Image base, ui.Image? filtered, LiveRecipe r) {
  final src = Rect.fromLTWH(0, 0, base.width.toDouble(), base.height.toDouble());
  canvas
    ..save()
    ..translate(size.width / 2, size.height / 2)
    ..rotate(r.angle * math.pi / 180)
    ..scale(r.flipH ? -1 : 1, r.flipV ? -1 : 1);
  // 돌린 뒤 가로세로가 바뀌면 원본 그리는 칸도 바꾼다. 90° 단위가 아니면 빈 모서리가 안 보이게 키운다.
  final w = r.swapsSides ? size.height : size.width;
  final h = r.swapsSides ? size.width : size.height;
  final rad = (r.angle % 90) * math.pi / 180;
  final cover = r.angle % 90 == 0 ? 1.0 : math.cos(rad) + math.sin(rad) * math.max(w / h, h / w);
  final dst = Rect.fromCenter(center: Offset.zero, width: w * cover, height: h * cover);
  final paint = Paint()..filterQuality = FilterQuality.medium;
  canvas
    ..saveLayer(dst, Paint()..colorFilter = ColorFilter.matrix(r.matrix))
    ..drawImageRect(base, src, dst, paint);
  if (filtered != null && r.filterAmount > 0) {
    canvas.drawImageRect(
      filtered,
      src,
      dst,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..color = Color.fromRGBO(0, 0, 0, r.filterAmount),
    );
  }
  canvas
    ..restore()
    ..restore();
}

/// 편집기 미리보기 (네이티브 엔진이 없을 때). 계획이 바뀌면 바로 다시 그린다 — 필터를 바꿀 때만 한 번 굽는다.
class LivePhoto extends StatefulWidget {
  const new({super.key, required this.sourcePath, required this.plan, required this.luts});

  final String sourcePath;
  final RenderPlan plan;
  final LutCache luts;

  /// 미리보기 긴 변 상한 (화면보다 크게 풀 필요 없다).
  static const previewLongEdge = 1600;

  @override
  State<LivePhoto> createState() => _LivePhotoState();
}

class _LivePhotoState extends State<LivePhoto> {
  ui.Image? _base;
  ui.Image? _filtered;
  String? _filteredFor;
  bool _failed = false;
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(LivePhoto old) {
    super.didUpdateWidget(old);
    if (old.sourcePath != widget.sourcePath) {
      unawaited(_load());
    } else {
      unawaited(_ensureFilter());
    }
  }

  Future<void> _load() async {
    final gen = ++_gen;
    try {
      final image = await decodePhoto(widget.sourcePath, maxLongEdge: LivePhoto.previewLongEdge);
      if (!mounted || gen != _gen) return;
      setState(() {
        _base = image;
        _filtered = null;
        _filteredFor = null;
      });
      await _ensureFilter();
    } on Object {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _ensureFilter() async {
    final base = _base;
    final id = LiveRecipe.from(widget.plan).filterId;
    if (base == null || id == null || id == _filteredFor) return;
    _filteredFor = id;
    try {
      final lut = await widget.luts.table(id);
      final baked = await bakeLut(base, lut);
      if (!mounted || _filteredFor != id) return;
      setState(() => _filtered = baked);
    } on Object {
      // 필터를 못 구우면 원본을 그대로 보여 준다 (오류 화면 없이).
      if (mounted && _filteredFor == id) setState(() => _filtered = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final base = _base;
    // 사진을 푸는 동안·못 풀었을 때는 빈 자리 (빙글 도는 표시 없이 — 큰 사진도 보통 한순간이다).
    if (base == null) return SizedBox.expand(key: ValueKey(_failed ? 'live.failed' : 'live.loading'));
    final r = LiveRecipe.from(widget.plan);
    final aspect = r.swapsSides ? base.height / base.width : base.width / base.height;
    return Center(
      child: AspectRatio(
        aspectRatio: aspect,
        child: CustomPaint(
          key: const ValueKey('editor.live'),
          painter: _RecipePainter(base, r.filterId == _filteredFor ? _filtered : null, r),
        ),
      ),
    );
  }
}

class _RecipePainter extends CustomPainter {
  new(this.base, this.filtered, this.recipe);

  final ui.Image base;
  final ui.Image? filtered;
  final LiveRecipe recipe;

  @override
  void paint(Canvas canvas, Size size) => paintRecipe(canvas, size, base, filtered, recipe);

  @override
  bool shouldRepaint(_RecipePainter old) =>
      old.base != base || old.filtered != filtered || !_same(old.recipe, recipe);

  static bool _same(LiveRecipe a, LiveRecipe b) =>
      a.filterId == b.filterId &&
      a.filterAmount == b.filterAmount &&
      a.angle == b.angle &&
      a.flipH == b.flipH &&
      a.flipV == b.flipV &&
      _listEq(a.matrix, b.matrix);

  static bool _listEq(List<double> a, List<double> b) {
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
