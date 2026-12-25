import 'dart:async';
import 'dart:math' as math;

import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/features/collage/collage_paint.dart';
import 'package:beautychange/features/collage/collage_pictures.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// 콜라주 종이. 손짓은 칸마다 같다:
/// 누르기 = 그 사진 고르기(빈 칸이면 사진 넣기), 밀기·벌리기 = 자리 맞추기, 두 번 누르기 = 처음 자리,
/// 길게 눌러 끌기 = 다른 칸과 맞바꾸기, 가운데 손잡이 = 칸 크기.
class CollageStage extends StatefulWidget {
  const new({
    super.key,
    required this.collage,
    required this.pictures,
    required this.selected,
    required this.showDividers,
    required this.onSelect,
    required this.onFill,
    required this.onChanged,
  });

  final Collage collage;
  final CollagePictures pictures;
  final int? selected;
  final bool showDividers;
  final ValueChanged<int?> onSelect;
  final ValueChanged<int> onFill;
  final ValueChanged<Collage> onChanged;

  @override
  State<CollageStage> createState() => _CollageStageState();
}

class _CollageStageState extends State<CollageStage> {
  /// 손을 댔을 때의 콜라주 (움직인 만큼은 늘 여기서부터 잰다 — 조금씩 더하면 오차가 쌓인다).
  Collage? _from;
  Offset _start = Offset.zero;

  /// 길게 눌러 옮기는 중인 칸과 지금 손가락이 놓인 칸.
  int? _carry;
  int? _over;

  /// 두 번 누르기 (첫 번 누르기에 바로 골라지게 직접 잰다).
  int? _lastTap;
  final _sinceTap = Stopwatch();

  static const double _pad = BcSpace.lg;

  Collage get _c => widget.collage;

  void _tap(int i) {
    final p = _c.photos[i];
    if (p == null) {
      widget.onFill(i);
      return;
    }
    if (_lastTap == i && _sinceTap.isRunning && _sinceTap.elapsed < kDoubleTapTimeout) {
      _lastTap = null;
      widget.onSelect(i);
      widget.onChanged(_c.withPhoto(i, p.copyWith(zoom: 1, cx: 0.5, cy: 0.5)));
      return;
    }
    _lastTap = i;
    _sinceTap
      ..reset()
      ..start();
    widget.onSelect(widget.selected == i ? null : i);
  }

  void _move(int i, CollageBox box, ScaleUpdateDetails d) {
    final from = _from;
    final p = from == null || i >= from.photos.length ? null : from.photos[i];
    final image = p == null ? null : widget.pictures.of(p);
    if (p == null || image == null) return;
    final by = d.localFocalPoint - _start;
    widget.onChanged(
      _c.withPhoto(
        i,
        p.dragged(
          cellW: box.width,
          cellH: box.height,
          aspect: image.width / image.height,
          dx: by.dx,
          dy: by.dy,
          scale: d.scale,
          fx: _start.dx,
          fy: _start.dy,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    return GestureDetector(
      // 종이 밖을 누르면 고른 것을 놓는다.
      behavior: HitTestBehavior.opaque,
      onTap: widget.selected == null ? null : () => widget.onSelect(null),
      child: LayoutBuilder(
        builder: (context, limits) {
          final a = _c.paperAspect;
          final w = math.max(
            1,
            math.min(limits.maxWidth - _pad * 2, (limits.maxHeight - _pad * 2) * a),
          );
          final size = Size(w.toDouble(), w / a);
          final boxes = _c.boxes(size.width, size.height);
          return Center(
            child: SizedBox.fromSize(
              size: size,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        boxShadow: [
                          BoxShadow(
                            color: p.scrim.withValues(alpha: 0.14),
                            blurRadius: BcSpace.lg,
                            offset: const Offset(0, BcSpace.xs),
                          ),
                        ],
                      ),
                      child: RepaintBoundary(
                        child: CustomPaint(
                          key: const ValueKey('collage.paper'),
                          painter: _Paper(
                            _c,
                            widget.pictures,
                            empty: p.border,
                            plus: p.textSecondary,
                            carry: _carry,
                          ),
                        ),
                      ),
                    ),
                  ),
                  for (final (i, b) in boxes.indexed)
                    Positioned.fromRect(
                      key: ValueKey('collage.cell.$i'),
                      rect: collageRect(b),
                      child: _cell(l, p, i, b, boxes),
                    ),
                  if (widget.showDividers && _carry == null)
                    for (final d in _c.dividers(size.width, size.height)) _handle(d, size),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _cell(AppLocalizations l, BcPalette p, int i, CollageBox b, List<CollageBox> boxes) {
    final filled = _c.photos[i] != null;
    final mark = i == widget.selected || (_carry != null && i == _over);
    return Semantics(
      button: true,
      selected: i == widget.selected,
      label: filled ? l.collageCellItem(i + 1) : l.collageAddPhoto,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _tap(i),
        onScaleStart: !filled
            ? null
            : (d) {
                _from = _c;
                _start = d.localFocalPoint;
              },
        onScaleUpdate: !filled ? null : (d) => _move(i, b, d),
        onScaleEnd: !filled ? null : (_) => _from = null,
        onLongPressStart: !filled
            ? null
            : (_) {
                unawaited(HapticFeedback.selectionClick());
                setState(() {
                  _carry = i;
                  _over = i;
                });
              },
        onLongPressMoveUpdate: !filled
            ? null
            : (d) {
                final at = d.localPosition + Offset(b.left, b.top);
                final to = boxes.indexWhere((x) => x.contains(at.dx, at.dy));
                if (to != _over) setState(() => _over = to < 0 ? null : to);
              },
        onLongPressEnd: !filled
            ? null
            : (_) {
                final to = _over;
                setState(() {
                  _carry = null;
                  _over = null;
                });
                if (to != null && to != i) widget.onChanged(_c.swapped(i, to));
              },
        onLongPressCancel: () {
          if (_carry != null) {
            setState(() {
              _carry = null;
              _over = null;
            });
          }
        },
        child: mark
            ? DecoratedBox(
                key: ValueKey('collage.mark.$i'),
                decoration: BoxDecoration(
                  border: Border.all(color: p.accent, width: 2.5),
                  borderRadius: BorderRadius.circular(_c.cornerOf(b)),
                ),
              )
            : null,
      ),
    );
  }

  Widget _handle(CollageDivider d, Size size) {
    const touch = BcSize.touchTarget;
    return Positioned(
      key: ValueKey('collage.divider.${[...d.path, d.index].join('-')}'),
      left: d.x - touch / 2,
      top: d.y - touch / 2,
      width: touch,
      height: touch,
      child: ExcludeSemantics(
        child: _HandleDrag(
          sideBySide: d.sideBySide,
          onStart: () => _from = _c,
          onMove: (by) {
            final from = _from;
            if (from == null || d.span <= 0) return;
            widget.onChanged(_c.copyWith(node: from.node.moved(d.path, d.index, by / d.span)));
          },
          onEnd: () => _from = null,
        ),
      ),
    );
  }
}

/// 칸 사이 손잡이. 보이는 것은 짧은 막대, 잡히는 곳은 48dp.
class _HandleDrag extends StatefulWidget {
  const new({
    required this.sideBySide,
    required this.onStart,
    required this.onMove,
    required this.onEnd,
  });

  final bool sideBySide;
  final VoidCallback onStart;

  /// 처음 잡은 자리에서 움직인 거리.
  final ValueChanged<double> onMove;
  final VoidCallback onEnd;

  @override
  State<_HandleDrag> createState() => _HandleDragState();
}

class _HandleDragState extends State<_HandleDrag> {
  Offset _down = Offset.zero;
  bool _held = false;

  void _start(DragStartDetails d) {
    _down = d.globalPosition;
    setState(() => _held = true);
    widget.onStart();
  }

  void _move(DragUpdateDetails d) {
    // 손잡이 자신이 같이 움직이므로 화면 기준으로 잰다.
    final by = d.globalPosition - _down;
    widget.onMove(widget.sideBySide ? by.dx : by.dy);
  }

  void _end() {
    if (!_held) return;
    setState(() => _held = false);
    widget.onEnd();
  }

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    const long = 26.0;
    const thin = 6.0;
    final h = widget.sideBySide;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragStart: h ? _start : null,
      onHorizontalDragUpdate: h ? _move : null,
      onHorizontalDragEnd: h ? (_) => _end() : null,
      onHorizontalDragCancel: h ? _end : null,
      onVerticalDragStart: h ? null : _start,
      onVerticalDragUpdate: h ? null : _move,
      onVerticalDragEnd: h ? null : (_) => _end(),
      onVerticalDragCancel: h ? null : _end,
      child: Center(
        child: AnimatedContainer(
          duration: BcMotion.fast,
          width: h ? thin : long,
          height: h ? long : thin,
          decoration: BoxDecoration(
            color: _held ? p.accent : const Color(0xFFFFFFFF),
            borderRadius: BorderRadius.circular(BcRadius.pill),
            border: Border.all(color: const Color(0x33000000)),
            boxShadow: const [BoxShadow(blurRadius: 4, color: Color(0x40000000))],
          ),
        ),
      ),
    );
  }
}

class _Paper extends CustomPainter {
  const new(this.c, this.pictures, {required this.empty, required this.plus, required this.carry});

  final Collage c;
  final CollagePictures pictures;
  final Color empty;
  final Color plus;
  final int? carry;

  @override
  void paint(Canvas canvas, Size size) {
    paintCollage(canvas, size, c, (canvas, box, i) {
      final photo = c.photos[i];
      final image = photo == null ? null : pictures.of(photo);
      if (photo != null && image != null) {
        paintCollagePhoto(canvas, box, photo, image);
        // 들어 올린 사진은 흐리게 (어디서 왔는지 보이게).
        if (i == carry) canvas.drawRect(box, Paint()..color = const Color(0x80FFFFFF));
        return;
      }
      canvas.drawRect(box, Paint()..color = empty);
      if (photo != null) return;
      // 빈 칸: 더하기 표시.
      final r = math.min<double>(box.shortestSide * 0.16, 14);
      final line = Paint()
        ..color = plus
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round;
      canvas
        ..drawLine(box.center - Offset(r, 0), box.center + Offset(r, 0), line)
        ..drawLine(box.center - Offset(0, r), box.center + Offset(0, r), line);
    });
  }

  /// 그림은 그때그때 [CollagePictures] 에서 꺼내므로 다시 만들 때마다 그린다.
  @override
  bool shouldRepaint(_Paper old) => true;
}
