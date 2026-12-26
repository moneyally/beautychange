import 'dart:async';
import 'dart:math' as math;

import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/features/editor/live/live_decor.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// 사진 위 글자·스티커를 만지는 방법 (편집기가 넘겨준다).
@immutable
class DecorEdit {
  const new({
    required this.tool,
    required this.picked,
    required this.zoom,
    required this.hold,
    required this.onSpace,
    required this.onPick,
    required this.onChange,
    required this.onDelete,
    required this.onDuplicate,
    required this.onCorner,
    this.onBlank,
  });

  /// 지금 연 도구. null 이면 보기만 하는 중 — 누르면 그것을 고치는 도구가 열린다.
  final String? tool;

  /// 고른 것의 번호.
  final int? picked;

  /// 지금 확대 배율 (손잡이는 확대해도 같은 크기).
  final ValueListenable<double> zoom;

  /// true 인 동안 두 손가락은 사진 확대가 아니라 고른 것의 크기.
  final ValueNotifier<bool> hold;

  /// 지금 화면의 자리 계산. 새로 넣는 것의 자리·크기를 정할 때 쓴다.
  final ValueChanged<DecorSpace> onSpace;
  final void Function(String tool, int? n) onPick;
  final ValueChanged<DecorLayer> onChange;
  final VoidCallback onDelete;
  final VoidCallback onDuplicate;

  /// 오른쪽 위 손잡이: 글자는 다시 쓰기, 스티커는 뒤집기.
  final VoidCallback onCorner;

  /// 고른 것이 없을 때 빈 곳을 눌렀다 (영상은 재생·멈춤).
  final VoidCallback? onBlank;
}

/// 고른 것 둘레의 상자·손잡이와 손가락 동작.
/// 한 손가락 = 옮기기, 두 손가락 = 크기·기울기, 오른쪽 아래 손잡이 = 한 손으로 크기·기울기.
class DecorStage extends StatefulWidget {
  const new({super.key, required this.space, required this.layers, required this.edit});

  final DecorSpace space;
  final List<Placed> layers;
  final DecorEdit edit;

  @override
  State<DecorStage> createState() => _DecorStageState();
}

class _DecorStageState extends State<DecorStage> {
  /// 이만큼 움직이기 전까지는 누른 것으로 본다.
  static const double _slop = 8;

  /// 가운데 줄·반듯한 각도에 달라붙는 거리.
  static const double _snap = 6;
  static const double _snapTurn = 4 * math.pi / 180;

  final _at = <int, Offset>{};
  Offset? _first;
  Offset _start = Offset.zero;
  bool _moved = false;

  /// 손가락이 닿았을 때의 고른 것과 두 손가락 모양.
  DecorLayer? _from;
  Offset _center0 = Offset.zero;
  Offset _focal0 = Offset.zero;
  double _span0 = 1;
  double _turn0 = 0;

  /// 손가락이 닿은 것 (떼면 고른다).
  Placed? _touched;
  bool _wasPicked = false;

  bool _guideX = false;
  bool _guideY = false;
  bool _level = false;

  DecorLayer? get _picked {
    for (final p in widget.layers) {
      if (p.tool == widget.edit.tool && p.layer.n == widget.edit.picked) return p.layer;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _tellSpace();
    widget.edit.hold.value = _picked != null;
  }

  @override
  void didUpdateWidget(DecorStage old) {
    super.didUpdateWidget(old);
    if (old.space != widget.space) _tellSpace();
    widget.edit.hold.value = _picked != null;
  }

  @override
  void dispose() {
    widget.edit.hold.value = false;
    super.dispose();
  }

  void _tellSpace() => widget.edit.onSpace(widget.space);

  Placed? _hit(Offset p) {
    final mine = _picked;
    // 고른 것이 아래에 깔려 있어도 먼저 잡힌다 (겹친 스티커를 옮기다 다른 것이 딸려 오지 않게).
    if (mine != null && widget.space.boxOf(mine).hit(p)) {
      return (tool: widget.edit.tool!, layer: mine);
    }
    for (final l in widget.layers.reversed) {
      if (widget.space.boxOf(l.layer).hit(p)) return l;
    }
    return null;
  }

  void _down(PointerDownEvent e) {
    _at[e.pointer] = e.localPosition;
    if (_at.length == 1) {
      _first = _start = e.localPosition;
      _moved = false;
      _touched = _hit(e.localPosition);
      _wasPicked = _touched != null && _touched!.layer.n == widget.edit.picked && _same(_touched!);
      if (widget.edit.tool != null && _touched != null && !_wasPicked && _same(_touched!)) {
        widget.edit.onPick(_touched!.tool, _touched!.layer.n);
      }
      _from = widget.edit.tool == null || _touched == null || !_same(_touched!)
          ? null
          : _touched!.layer;
    } else {
      // 두 번째 손가락: 고른 것이 있으면 어디를 짚든 그것의 크기·기울기.
      _from = _picked;
      _moved = true;
    }
    _grab();
  }

  bool _same(Placed p) => p.tool == widget.edit.tool;

  void _grab() {
    final from = _from;
    if (from == null || _at.isEmpty) return;
    _center0 = widget.space.boxOf(from).center;
    final (f, s, a) = _hand();
    _focal0 = f;
    _span0 = s;
    _turn0 = a;
  }

  /// 손가락 가운데 · 벌린 거리 · 기울기.
  (Offset, double, double) _hand() {
    final p = _at.values.take(2).toList();
    if (p.length == 1) return (p[0], 1, 0);
    final d = p[1] - p[0];
    return ((p[0] + p[1]) / 2, math.max(d.distance, 1), d.direction);
  }

  void _move(PointerMoveEvent e) {
    if (!_at.containsKey(e.pointer) || !mounted) return;
    _at[e.pointer] = e.localPosition;
    if (!_moved && (e.localPosition - _start).distance > _slop / widget.edit.zoom.value) {
      _moved = true;
    }
    final from = _from;
    if (!_moved || from == null) return;
    final (f, s, a) = _hand();
    _put(from, _center0 + (f - _focal0), scale: s / _span0, turn: a - _turn0);
  }

  /// [from] 을 [center] 로 옮기고 키우고 기울인다. 가운데·반듯한 각도에 가까우면 달라붙는다.
  void _put(DecorLayer from, Offset center, {double scale = 1, double turn = 0}) {
    final inner = widget.space.inner;
    final snap = _snap / widget.edit.zoom.value;
    final gx = (center.dx - inner.center.dx).abs() < snap;
    final gy = (center.dy - inner.center.dy).abs() < snap;
    final outer = Offset.zero & widget.space.outer;
    final to = Offset(
      (gx ? inner.center.dx : center.dx).clamp(outer.left, outer.right),
      (gy ? inner.center.dy : center.dy).clamp(outer.top, outer.bottom),
    );
    var angle = widget.space.angleOut(from.turn) + turn;
    var level = false;
    if (turn != 0) {
      final near = (angle / (math.pi / 2)).round() * math.pi / 2;
      level = (angle - near).abs() < _snapTurn;
      if (level) angle = near;
    }
    if ((gx && !_guideX) || (gy && !_guideY) || (level && !_level)) {
      unawaited(HapticFeedback.selectionClick());
    }
    setState(() {
      _guideX = gx;
      _guideY = gy;
      _level = level;
    });
    final b = widget.space.toBase(to);
    widget.edit.onChange(
      from.copyWith(
        x: b.dx,
        y: b.dy,
        size: (from.size * scale).clamp(DecorLayer.minSize, DecorLayer.maxSize),
        turn: widget.space.angleBase(angle),
      ),
    );
  }

  void _up(PointerEvent e, {bool cancel = false}) {
    // 길게 눌러 원본을 보는 동안 이 무대는 화면에서 빠진다 — 손가락 소식은 뗄 때까지 온다.
    if (_at.remove(e.pointer) == null || !mounted) return;
    if (_at.isNotEmpty) {
      // 두 손가락 중 하나를 떼면 남은 손가락으로 이어서 옮긴다.
      _from = _picked;
      _grab();
      return;
    }
    setState(() => _guideX = _guideY = _level = false);
    final touched = _touched;
    _from = null;
    _touched = null;
    if (_moved || cancel || _first == null) return;
    _first = null;
    if (touched == null) {
      if (widget.edit.tool != null && widget.edit.picked != null) {
        widget.edit.onPick(widget.edit.tool!, null);
      } else {
        widget.edit.onBlank?.call();
      }
    } else if (!_same(touched)) {
      widget.edit.onPick(touched.tool, touched.layer.n);
    } else if (_wasPicked && touched.layer.text != null) {
      widget.edit.onCorner(); // 고른 글자를 한 번 더 누르면 다시 쓴다.
    }
  }

  // 손잡이로 크기·기울기.
  DecorLayer? _knobFrom;
  Offset _knobCenter = Offset.zero;
  Offset _knobArm = Offset.zero;

  Offset _local(Offset global) => (context.findRenderObject()! as RenderBox).globalToLocal(global);

  void _knobStart(DragStartDetails d) {
    final l = _picked;
    if (l == null) return;
    _knobFrom = l;
    _knobCenter = widget.space.boxOf(l).center;
    _knobArm = _local(d.globalPosition) - _knobCenter;
  }

  void _knobMove(DragUpdateDetails d) {
    final from = _knobFrom;
    if (from == null || _knobArm.distance < 1) return;
    final arm = _local(d.globalPosition) - _knobCenter;
    final turn = arm.direction - _knobArm.direction;
    _put(
      from,
      _knobCenter,
      scale: math.max(arm.distance, 4) / _knobArm.distance,
      turn: turn == 0 ? 1e-9 : turn,
    );
  }

  void _knobEnd() {
    _knobFrom = null;
    setState(() => _guideX = _guideY = _level = false);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final picked = _picked;
    return Stack(
      fit: StackFit.expand,
      children: [
        Listener(
          key: const ValueKey('decor.stage'),
          // 보기만 할 때는 손가락을 가로채지 않는다 (길게 눌러 원본 비교·두 손가락 확대가 그대로).
          behavior: widget.edit.tool == null ? HitTestBehavior.translucent : HitTestBehavior.opaque,
          onPointerDown: _down,
          onPointerMove: _move,
          onPointerUp: _up,
          onPointerCancel: (e) => _up(e, cancel: true),
          child: ValueListenableBuilder(
            valueListenable: widget.edit.zoom,
            builder: (context, zoom, _) => CustomPaint(
              painter: _BoxPainter(
                box: picked == null ? null : _around(widget.space.boxOf(picked), zoom),
                inner: widget.space.inner,
                guideX: _guideX,
                guideY: _guideY,
                thin: 1 / zoom,
              ),
            ),
          ),
        ),
        if (picked != null)
          ValueListenableBuilder(
            valueListenable: widget.edit.zoom,
            builder: (context, zoom, _) {
              final box = _around(widget.space.boxOf(picked), zoom);
              final (hw, hh) = (box.size.width / 2, box.size.height / 2);
              Widget knob(
                String id,
                Offset corner,
                IconData icon,
                String label, {
                VoidCallback? onTap,
                bool drag = false,
              }) {
                // 사진 밖으로 나간 손잡이는 가장자리에 붙인다 (못 누르는 자리에 두지 않는다).
                final at = box.global(corner);
                final edge = 14 / zoom;
                final outer = widget.space.outer;
                return Positioned(
                  left:
                      at.dx.clamp(edge, math.max(edge, outer.width - edge)) -
                      BcSize.touchTarget / 2,
                  top:
                      at.dy.clamp(edge, math.max(edge, outer.height - edge)) -
                      BcSize.touchTarget / 2,
                  child: Transform.scale(
                    scale: 1 / zoom,
                    child: Tooltip(
                      message: label,
                      triggerMode: TooltipTriggerMode.manual,
                      child: Semantics(
                        button: true,
                        label: label,
                        excludeSemantics: true,
                        onTap: onTap,
                        child: GestureDetector(
                          key: ValueKey('decor.$id'),
                          behavior: HitTestBehavior.opaque,
                          onTap: onTap,
                          onPanStart: drag ? _knobStart : null,
                          onPanUpdate: drag ? _knobMove : null,
                          onPanEnd: drag ? (_) => _knobEnd() : null,
                          onPanCancel: drag ? _knobEnd : null,
                          child: SizedBox.square(
                            dimension: BcSize.touchTarget,
                            child: Center(child: _Knob(icon)),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }

              return Stack(
                clipBehavior: Clip.none,
                children: [
                  knob(
                    'delete',
                    Offset(-hw, -hh),
                    Icons.close,
                    l.decorDelete,
                    onTap: widget.edit.onDelete,
                  ),
                  knob(
                    'corner',
                    Offset(hw, -hh),
                    picked.text != null ? Icons.edit_outlined : Icons.flip,
                    picked.text != null ? l.decorEditText : l.decorFlip,
                    onTap: widget.edit.onCorner,
                  ),
                  knob(
                    'duplicate',
                    Offset(-hw, hh),
                    Icons.copy_outlined,
                    l.decorDuplicate,
                    onTap: widget.edit.onDuplicate,
                  ),
                  knob('resize', Offset(hw, hh), Icons.open_in_full, l.decorResize, drag: true),
                ],
              );
            },
          ),
      ],
    );
  }

  /// 손잡이 네 개가 서로 겹치지 않을 만큼은 크게.
  static LayerBox _around(LayerBox b, double zoom) {
    const least = BcSize.touchTarget * 1.45;
    const room = BcSpace.lg;
    return LayerBox(
      center: b.center,
      angle: b.angle,
      size: Size(
        math.max(b.size.width + room / zoom, least / zoom),
        math.max(b.size.height + room / zoom, least / zoom),
      ),
    );
  }
}

/// 사진 위 손잡이. 어떤 사진 위에서도 보이게 흰 동그라미에 그림자 (사진 위라 테마 색을 안 쓴다).
class _Knob extends StatelessWidget {
  const new(this.icon);

  final IconData icon;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      color: Color(0xFFFFFFFF),
      shape: BoxShape.circle,
      boxShadow: [BoxShadow(color: Color(0x40000000), blurRadius: 4)],
    ),
    child: Padding(
      padding: const EdgeInsets.all(5),
      child: Icon(icon, size: 16, color: const Color(0xFF1B1B1F)),
    ),
  );
}

class _BoxPainter extends CustomPainter {
  const new({
    required this.box,
    required this.inner,
    required this.guideX,
    required this.guideY,
    required this.thin,
  });

  final LayerBox? box;
  final Rect inner;
  final bool guideX;
  final bool guideY;
  final double thin;

  @override
  void paint(Canvas canvas, Size size) {
    final guide = Paint()
      ..color = const Color(0xFFFF4D8D)
      ..strokeWidth = thin;
    if (guideX) {
      canvas.drawLine(
        Offset(inner.center.dx, inner.top),
        Offset(inner.center.dx, inner.bottom),
        guide,
      );
    }
    if (guideY) {
      canvas.drawLine(
        Offset(inner.left, inner.center.dy),
        Offset(inner.right, inner.center.dy),
        guide,
      );
    }
    final b = box;
    if (b == null) return;
    canvas
      ..save()
      ..translate(b.center.dx, b.center.dy)
      ..rotate(b.angle);
    final r = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: b.size.width, height: b.size.height),
      Radius.circular(6 * thin),
    );
    for (final (w, c) in [(2.6, const Color(0x4D000000)), (1.2, const Color(0xFFFFFFFF))]) {
      canvas.drawRRect(
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * thin
          ..color = c,
      );
    }
    canvas.restore();
  }

  /// 그림은 손가락을 받지 않는다 (받는 것은 바깥 Listener).
  @override
  bool? hitTest(Offset position) => false;

  @override
  bool shouldRepaint(_BoxPainter old) =>
      old.box?.center != box?.center ||
      old.box?.size != box?.size ||
      old.box?.angle != box?.angle ||
      old.inner != inner ||
      old.guideX != guideX ||
      old.guideY != guideY ||
      old.thin != thin;
}
