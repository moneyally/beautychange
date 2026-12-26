import 'dart:async';
import 'dart:math' as math;

import 'package:beautychange/features/camera/guide/view_net.dart';
import 'package:beautychange/features/camera/live/camera_frame.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

enum GuideStep {
  /// 아직 볼 만큼 멈추지 않았거나 보는 중.
  look,

  /// [GuideView.dot] 을 가운데로 옮기면 된다.
  move,

  /// 지금 찍으면 된다.
  good,
}

/// 구도 도우미가 화면에 보여 줄 것.
@immutable
class GuideView {
  const new({this.step = GuideStep.look, this.dot});

  final GuideStep step;

  /// 가운데로 옮길 점 (보이는 미리보기 0~1).
  final Offset? dot;

  @override
  bool operator ==(Object other) => other is GuideView && other.step == step && other.dot == dot;

  @override
  int get hashCode => Object.hash(step, dot);
}

/// 구도 도우미의 머리 (ADR 0067): 폰이 멈추면 한 번 보고 → 점을 띄우고, 폰을 움직이는 동안은 보지 않고 화면이 흐른 만큼만
/// 점을 옮긴다. 맞으면 장면이 바뀔 때까지 쉰다. 그래서 켜 두어도 모델은 가끔만 돈다.
class ViewGuide {
  new(this.finder);

  final ViewFinder finder;
  final ValueNotifier<GuideView> view = ValueNotifier(const GuideView());

  /// 화면 흐름을 재는 간격.
  static const watchEvery = Duration(milliseconds: 66);

  /// 이만큼 가만히 있으면 본다.
  static const _calm = 4;

  /// 가운데서 이만큼 안이면 맞은 것 (화면 너비·높이 기준).
  static const near = 0.035;

  /// 이보다 조금 어긋난 것은 그대로가 좋은 것이다 (괜히 움직이게 하지 않는다).
  /// 안 배운 사진 934장으로 재서 골랐다: 잘 찍은 사진의 5~6%에만 옮기라 하고, 옮기라 할 때 91%(사람 사진은 94%)가 맞는 쪽이다.
  static const worth = 0.08;

  Uint8List? _prev;
  double _aspect = 0;
  int _still = 0;
  bool _busy = false;

  /// 이 장면에서 몇 번 봤나. 끝없이 옮기라고 하지 않는다.
  int _rounds = 0;
  static const _most = 5;

  /// 봐 달라고 맡긴 뒤 화면이 흐른 만큼 (답이 왔을 때 그만큼 옮겨 놓는다).
  Offset _drift = Offset.zero;
  int _scene = 0;
  bool _closed = false;

  void push(CameraFrame frame, double aspect) {
    if (_closed) return;
    final now = motionGrid(frame, aspect);
    final prev = _aspect == aspect ? _prev : null;
    _prev = now;
    _aspect = aspect;
    final flow = prev == null ? null : flowOf(prev, now);
    if (flow == null) {
      // 처음이거나 장면이 통째로 바뀌었다.
      _restart();
      return;
    }
    _drift += flow;
    _still = flow.distance < 0.006 ? _still + 1 : 0;
    switch (view.value.step) {
      case GuideStep.look:
        if (_still >= _calm && !_busy) unawaited(_look(frame, aspect));
      case GuideStep.move:
        final dot = view.value.dot! + flow;
        final off = dot - const Offset(0.5, 0.5);
        if (dot.dx < 0 || dot.dx > 1 || dot.dy < 0 || dot.dy > 1) {
          _restart();
        } else {
          view.value = GuideView(step: GuideStep.move, dot: dot);
          // 다 왔다. 옮기니 안 보이던 것이 보였을 수 있어 한 번 더 보고 말한다 (얼굴이 아직 잘렸는데 좋다고 하지 않게).
          if (off.distance < near && !_busy) unawaited(_look(frame, aspect));
        }
      case GuideStep.good:
        // 손이 조금 떨리는 것은 봐준다.
        if (_drift.distance > 0.12) _restart();
    }
  }

  /// 당겼다 → 지금 장면이 새 장면이다.
  void zoomed() {
    if (!_closed) _restart();
  }

  void _restart() {
    _scene++;
    _still = 0;
    _rounds = 0;
    _drift = Offset.zero;
    if (view.value != const GuideView()) view.value = const GuideView();
  }

  Future<void> _look(CameraFrame frame, double aspect) async {
    _busy = true;
    _rounds++;
    final scene = _scene;
    _drift = Offset.zero;
    final got = await finder.look(frame, aspect);
    _busy = false;
    if (_closed || got == null || scene != _scene) return;
    // 이미 옮기는 중이면 더 꼼꼼하게: 조금 남았다고 멈추면 얼굴이 한쪽에 붙은 채로 좋다고 하게 된다.
    final fine = got.distance < (_rounds > 1 ? near : worth) || _rounds >= _most;
    final to = const Offset(0.5, 0.5) + got + _drift;
    _drift = Offset.zero;
    view.value = fine || to.dx < 0 || to.dx > 1 || to.dy < 0 || to.dy > 1
        ? const GuideView(step: GuideStep.good)
        : GuideView(step: GuideStep.move, dot: to);
  }

  Future<void> close() async {
    _closed = true;
    await finder.close();
    view.dispose();
  }
}

const _gw = 48;
const _gh = 48;

/// 화면 흐름을 재는 작은 밝기 판 (보이는 부분을 48×48 로, 칸마다 네 점).
Uint8List motionGrid(CameraFrame f, double aspect) {
  final c = centerCrop(f.uprightWidth, f.uprightHeight, aspect);
  final out = Uint8List(_gw * _gh);
  for (var y = 0; y < _gh; y++) {
    for (var x = 0; x < _gw; x++) {
      var sum = 0;
      for (final oy in const [0.25, 0.75]) {
        for (final ox in const [0.25, 0.75]) {
          final (sx, sy) = f.sensorAt(
            c.x + ((x + ox) * c.w / _gw).floor(),
            c.y + ((y + oy) * c.h / _gh).floor(),
          );
          sum += f.lumaAt(sx, sy);
        }
      }
      out[y * _gw + x] = sum >> 2;
    }
  }
  return out;
}

/// 두 판 사이에 화면이 흐른 만큼 (0~1). 어떻게 밀어도 안 맞으면 다른 장면이다 → null.
Offset? flowOf(Uint8List a, Uint8List b) {
  double miss(int dx, int dy) {
    final x0 = math.max(0, dx);
    final x1 = math.min(_gw, _gw + dx);
    final y0 = math.max(0, dy);
    final y1 = math.min(_gh, _gh + dy);
    var sum = 0;
    for (var y = y0; y < y1; y++) {
      var i = y * _gw + x0;
      var j = (y - dy) * _gw + x0 - dx;
      for (var x = x0; x < x1; x++) {
        sum += (b[i++] - a[j++]).abs();
      }
    }
    return sum / ((x1 - x0) * (y1 - y0));
  }

  // 가운데서 시작해 덜 어긋나는 쪽으로 내려간다 (전부 재면 폰이 할 일이 여섯 배다).
  var (bx, by) = (0, 0);
  var best = miss(0, 0);
  for (var step = 4; step >= 1; step ~/= 2) {
    var moved = true;
    while (moved) {
      moved = false;
      for (final (sx, sy) in [(step, 0), (-step, 0), (0, step), (0, -step)]) {
        final (x, y) = (bx + sx, by + sy);
        if (x.abs() > 16 || y.abs() > 16) continue;
        final m = miss(x, y);
        if (m < best) {
          best = m;
          (bx, by) = (x, y);
          moved = true;
          break;
        }
      }
    }
  }
  if (best > 28) return null;
  // 칸보다 잘게: 양옆과 견주어 꼭짓점을 잡는다.
  double fine(double l, double m, double r) {
    final k = l - 2 * m + r;
    return k <= 0 ? 0 : ((l - r) / (2 * k)).clamp(-0.5, 0.5);
  }

  return Offset(
    (bx + fine(miss(bx - 1, by), best, miss(bx + 1, by))) / _gw,
    (by + fine(miss(bx, by - 1), best, miss(bx, by + 1))) / _gh,
  );
}
