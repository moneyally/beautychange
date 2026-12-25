import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// 두 손가락으로 사진 확대·이동. 한 손가락 동작(누르기·길게 누르기·붓)은 건드리지 않는다 — 손가락 수만 세고 겨루지 않는다
/// (Listener 는 제스처 다툼에 끼지 않는다). 1배보다 작게 오므리면 1배로 돌아온다.
class ZoomStage extends StatefulWidget {
  const new({super.key, required this.builder, this.hold});

  /// true 인 동안 두 손가락을 다른 일(글자·스티커 크기)에 쓴다 → 사진은 가만히.
  final ValueListenable<bool>? hold;

  /// 지금 배율을 받아 그린다 (붓 크기가 배율을 따라간다).
  final Widget Function(BuildContext context, ValueListenable<double> zoom) builder;

  static const maxZoom = 6.0;

  @override
  State<ZoomStage> createState() => _ZoomStageState();
}

class _ZoomStageState extends State<ZoomStage> {
  final _zoom = ValueNotifier<double>(1);
  final _at = <int, Offset>{};
  Offset _shift = Offset.zero;
  bool _held = false;

  // 두 손가락이 닿았을 때의 가운데·벌린 거리·배율·자리.
  Offset _focal0 = Offset.zero;
  double _span0 = 1;
  double _zoom0 = 1;
  Offset _shift0 = Offset.zero;

  @override
  void dispose() {
    _zoom.dispose();
    super.dispose();
  }

  (Offset, double) _two() {
    final p = _at.values.take(2).toList();
    return ((p[0] + p[1]) / 2, math.max((p[0] - p[1]).distance, 1));
  }

  void _grab() {
    if (_at.length < 2) return;
    _held = widget.hold?.value ?? false;
    final (f, s) = _two();
    _focal0 = f;
    _span0 = s;
    _zoom0 = _zoom.value;
    _shift0 = _shift;
  }

  void _pinch(Size box) {
    final (f, s) = _two();
    final z = (_zoom0 * s / _span0).clamp(1.0, ZoomStage.maxZoom);
    // 처음 집은 자리가 손가락 가운데를 따라온다.
    final held = (_focal0 - _shift0) / _zoom0;
    final to = f - held * z;
    setState(() {
      _zoom.value = z;
      // 사진 밖 빈 자리가 보이지 않게.
      _shift = Offset(
        to.dx.clamp(box.width * (1 - z), 0.0),
        to.dy.clamp(box.height * (1 - z), 0.0),
      );
    });
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final box = constraints.biggest;
      return Listener(
        onPointerDown: (e) {
          _at[e.pointer] = e.localPosition;
          _grab();
        },
        onPointerMove: (e) {
          if (!_at.containsKey(e.pointer)) return;
          _at[e.pointer] = e.localPosition;
          if (_at.length >= 2 && !_held) _pinch(box);
        },
        onPointerUp: (e) {
          _at.remove(e.pointer);
          _grab();
        },
        onPointerCancel: (e) {
          _at.remove(e.pointer);
          _grab();
        },
        child: ClipRect(
          child: Transform(
            transform: Matrix4.identity()
              ..translateByDouble(_shift.dx, _shift.dy, 0, 1)
              ..scaleByDouble(_zoom.value, _zoom.value, 1, 1),
            child: widget.builder(context, _zoom),
          ),
        ),
      );
    },
  );
}
