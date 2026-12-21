import 'dart:async';
import 'dart:math' as math;

import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// 틀에서 잡은 곳.
enum CropGrip { topLeft, topRight, bottomLeft, bottomRight, move }

/// 틀 옮기기: 크기는 그대로, 그림 밖으로 나가지 않게. [delta] 는 그림 대비(0~1).
CropRect moveCrop(CropRect r, Offset delta) => CropRect(
  (r.x + delta.dx).clamp(0.0, 1.0 - r.w),
  (r.y + delta.dy).clamp(0.0, 1.0 - r.h),
  r.w,
  r.h,
);

/// 모서리 끌기: 맞은편 모서리는 그대로. [point] 는 손가락 자리(그림 대비 0~1),
/// [size] 는 그림 칸 크기(비율 계산용), [ratio] 는 가로/세로 (자유면 null).
CropRect dragCorner(CropRect r, CropGrip grip, Offset point, Size size, {double? ratio}) {
  final right = grip == CropGrip.topRight || grip == CropGrip.bottomRight;
  final bottom = grip == CropGrip.bottomLeft || grip == CropGrip.bottomRight;
  // 맞은편 모서리(고정점)와 그쪽으로 늘릴 수 있는 최대 길이.
  final ax = right ? r.x : r.x + r.w;
  final ay = bottom ? r.y : r.y + r.h;
  final maxW = right ? 1 - ax : ax;
  final maxH = bottom ? 1 - ay : ay;
  final px = point.dx.clamp(0.0, 1.0);
  final py = point.dy.clamp(0.0, 1.0);
  var w = (right ? px - ax : ax - px).clamp(minCropSide, math.max(minCropSide, maxW)).toDouble();
  var h = (bottom ? py - ay : ay - py).clamp(minCropSide, math.max(minCropSide, maxH)).toDouble();
  if (ratio != null && size.width > 0 && size.height > 0) {
    // 픽셀로 비율을 맞춘다: 손가락이 더 멀리 간 쪽을 따라 키우고, 그림 끝에 닿으면 멈춘다.
    var wp = math.max(w * size.width, h * size.height * ratio);
    final limit = math.min(maxW * size.width, maxH * size.height * ratio);
    wp = math.min(wp, limit);
    final minWp = math.max(minCropSide * size.width, minCropSide * size.height * ratio);
    wp = math.max(wp, math.min(minWp, limit));
    w = wp / size.width;
    h = wp / ratio / size.height;
  }
  return CropRect(right ? ax : ax - w, bottom ? ay : ay - h, w, h);
}

/// 사진 칸 위에 얹는 자르기 틀: 모서리를 끌면 크기, 가운데를 끌면 자리. 비율을 고르면 그 비율로만 바뀐다.
///
/// 보이는 틀은 늘 [resolveCrop] 결과 — 저장·미리보기가 자르는 칸과 같다.
class CropFrame extends StatefulWidget {
  const new({super.key, required this.rect, required this.aspect, required this.onChanged});

  /// 저장 값 그대로 (`{x, y, w, h}` 또는 null = 전체).
  final Object? rect;
  final String? aspect;
  final ValueChanged<CropRect> onChanged;

  @override
  State<CropFrame> createState() => _CropFrameState();
}

class _CropFrameState extends State<CropFrame> {
  CropGrip? _grip;
  CropRect? _start;
  Offset _from = Offset.zero;

  CropRect _current(Size size) =>
      resolveCrop(width: size.width, height: size.height, rect: widget.rect, aspect: widget.aspect);

  /// 손가락 자리에서 잡은 곳 찾기: 모서리 둘레(누르기 칸 크기) 먼저, 그다음 틀 안.
  CropGrip? _hit(Offset p, Size size, CropRect r) {
    const reach = BcSize.touchTarget / 2;
    final left = r.x * size.width;
    final top = r.y * size.height;
    final rightX = (r.x + r.w) * size.width;
    final bottomY = (r.y + r.h) * size.height;
    final corners = {
      CropGrip.topLeft: Offset(left, top),
      CropGrip.topRight: Offset(rightX, top),
      CropGrip.bottomLeft: Offset(left, bottomY),
      CropGrip.bottomRight: Offset(rightX, bottomY),
    };
    CropGrip? best;
    var bestD = reach;
    for (final e in corners.entries) {
      final d = (e.value - p).distance;
      if (d <= bestD) {
        best = e.key;
        bestD = d;
      }
    }
    if (best != null) return best;
    if (Rect.fromLTRB(left, top, rightX, bottomY).contains(p)) return CropGrip.move;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final palette = BcTheme.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        final size = box.biggest;
        final current = _current(size);
        return Semantics(
          label: l.paramRect,
          child: GestureDetector(
            key: const ValueKey('crop.frame'),
            behavior: HitTestBehavior.opaque,
            onPanStart: (d) {
              final grip = _hit(d.localPosition, size, current);
              if (grip == null) return;
              unawaited(HapticFeedback.selectionClick());
              setState(() {
                _grip = grip;
                _start = current;
                _from = d.localPosition;
              });
            },
            onPanUpdate: (d) {
              final grip = _grip;
              final start = _start;
              if (grip == null || start == null || size.isEmpty) return;
              final next = grip == CropGrip.move
                  ? moveCrop(
                      start,
                      Offset(
                        (d.localPosition.dx - _from.dx) / size.width,
                        (d.localPosition.dy - _from.dy) / size.height,
                      ),
                    )
                  : dragCorner(
                      start,
                      grip,
                      Offset(d.localPosition.dx / size.width, d.localPosition.dy / size.height),
                      size,
                      ratio: cropAspectRatio(widget.aspect),
                    );
              widget.onChanged(next);
            },
            onPanEnd: (_) => setState(() => _grip = null),
            onPanCancel: () => setState(() => _grip = null),
            child: CustomPaint(
              size: size,
              painter: _FramePainter(
                rect: current,
                dragging: _grip != null,
                scrim: palette.scrim,
                line: palette.onCamera,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _FramePainter extends CustomPainter {
  new({required this.rect, required this.dragging, required this.scrim, required this.line});

  final CropRect rect;
  final bool dragging;
  final Color scrim;
  final Color line;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTWH(
      rect.x * size.width,
      rect.y * size.height,
      rect.w * size.width,
      rect.h * size.height,
    );
    // 잘려 나갈 곳은 어둡게.
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(Offset.zero & size)
        ..addRect(r),
      Paint()..color = scrim,
    );
    final thin = Paint()
      ..color = line
      ..style = PaintingStyle.stroke
      ..strokeWidth = BcSize.cropLine;
    canvas.drawRect(r, thin);
    // 끄는 동안만 3등분 선 (구도 맞추기).
    if (dragging) {
      final grid = Paint()
        ..color = line.withValues(alpha: 0.5)
        ..strokeWidth = BcSize.cropLine;
      for (var i = 1; i < 3; i++) {
        final x = r.left + r.width * i / 3;
        final y = r.top + r.height * i / 3;
        canvas
          ..drawLine(Offset(x, r.top), Offset(x, r.bottom), grid)
          ..drawLine(Offset(r.left, y), Offset(r.right, y), grid);
      }
    }
    // 모서리 손잡이 (ㄱ자).
    final handle = Paint()
      ..color = line
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.square
      ..strokeWidth = BcSize.cropHandleStroke;
    final arm = math.min(BcSize.cropHandle, math.min(r.width, r.height) / 2);
    for (final (c, dx, dy) in [
      (r.topLeft, 1.0, 1.0),
      (r.topRight, -1.0, 1.0),
      (r.bottomLeft, 1.0, -1.0),
      (r.bottomRight, -1.0, -1.0),
    ]) {
      canvas.drawPath(
        Path()
          ..moveTo(c.dx + dx * arm, c.dy)
          ..lineTo(c.dx, c.dy)
          ..lineTo(c.dx, c.dy + dy * arm),
        handle,
      );
    }
  }

  @override
  bool shouldRepaint(_FramePainter old) =>
      old.rect != rect || old.dragging != dragging || old.scrim != scrim || old.line != line;
}
