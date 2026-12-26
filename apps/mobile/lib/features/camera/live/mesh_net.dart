import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:beautychange/features/camera/live/camera_frame.dart';
import 'package:beautychange/features/editor/live/face_patch.dart';
import 'package:flutter_litert/flutter_litert.dart' show Interpreter, InterpreterOptions, Tensor;

/// 얼굴 표면 점 478개 찾기 (ADR 0062). MediaPipe Face Landmarker 의 두 모델(Apache-2.0, `assets/models/`)을 앱이 이미 쓰는
/// LiteRT 로 돌린다. 계산 차례는 MediaPipe 그래프와 같다: 얼굴 네모 찾기 → 바로 세워 자르기 → 점 → 다음 장면은 그 점으로
/// 네모를 정해 따라가기 (네모 찾기는 새 사람이 있나 볼 때만).
class MeshNet {
  new(Uint8List finder, Uint8List mesh) : _finder = _open(finder), _mesh = _open(mesh);

  final Interpreter _finder;
  final Interpreter _mesh;

  /// 따라가는 얼굴들의 네모.
  List<_Box> _boxes = const [];
  int _since = 0;

  /// 한 화면에서 볼 사람 수.
  static const maxFaces = 3;

  /// 따라가는 중에도 이만큼마다 새 사람을 찾아본다 (장).
  static const _lookEvery = 15;

  /// 네모 점수. [_sure] 위는 그대로 믿고, [_maybe] 까지는 점 모델로 확인하고([_settles]), [_doubt] 까지는 얼굴이 하나도
  /// 없을 때만 확인한다. 반쯤 잘린 셀카는 0.12~0.4, 수박·밤하늘에서 나온 헛것은 0.6 안팎이었다 (견본 97장).
  static const _sure = 0.8;
  static const _maybe = 0.5;
  static const _doubt = 0.12;
  static const _checkMost = 3;

  /// 얼굴이 하나도 없을 때 애매한 자리를 확인하는 간격 (네모 찾기 몇 번에 한 번).
  static const _doubtEvery = 4;
  int _doubts = 0;

  static const _finderSide = 128;
  static const _meshSide = 256;
  static const count = 478;

  static Interpreter _open(Uint8List model) {
    // 두 가닥만 (발열). 이 정도 모델은 네 가닥으로 돌려도 크게 안 빨라진다.
    final options = InterpreterOptions()..threads = 2;
    try {
      return Interpreter.fromBuffer(model, options: options)..allocateTensors();
    } finally {
      options.delete();
    }
  }

  void close() {
    _finder.close();
    _mesh.close();
  }

  /// 바로 선 그림 0~1 자리의 (x, y, z) × 478, 얼굴마다. z 는 가로를 1 로 본 깊이. [fresh] = 앞 장면과 상관없는 사진.
  List<Float32List> find(CameraFrame frame, {bool fresh = false}) {
    final px = _Pixels(frame);
    var boxes = fresh ? const <_Box>[] : _boxes;
    if (boxes.isEmpty || (boxes.length < maxFaces && ++_since >= _lookEvery)) {
      _since = 0;
      boxes = [...boxes];
      // 하나도 없으면 아주 애매한 자리(화면 밖으로 잘린 얼굴)까지 본다. 쉬지 않고 하면 뜨거우니 가끔만.
      final dig = boxes.isEmpty && (fresh || _doubts++ % _doubtEvery == 0);
      var checks = 0;
      for (final (score, b) in _look(px)) {
        if (boxes.length >= maxFaces) break;
        if (boxes.any(b.covers)) continue;
        if (score >= _sure) {
          boxes.add(b);
        } else if (score >= _maybe || (dig && boxes.isEmpty && checks < _checkMost)) {
          checks++;
          if (_settles(px, b) case final found? when !boxes.any(found.covers)) boxes.add(found);
        }
      }
      if (boxes.isNotEmpty) _doubts = 0;
    }
    final out = <Float32List>[];
    final next = <_Box>[];
    for (final box in boxes) {
      final points = _trace(px, box);
      if (points == null) continue;
      final follow = _Box.around(points, px.w, px.h);
      // 두 네모가 한 얼굴로 모이면 하나만.
      if (next.any(follow.covers)) continue;
      next.add(follow);
      out.add(points);
    }
    if (!fresh) _boxes = next;
    return out;
  }

  // ───── 얼굴 네모 (BlazeFace short range, 128×128, 앵커 896개) ─────

  static final Float32List _anchors = () {
    final a = <double>[];
    for (final (cells, each) in const [(16, 2), (8, 6)]) {
      for (var y = 0; y < cells; y++) {
        for (var x = 0; x < cells; x++) {
          for (var k = 0; k < each; k++) {
            a
              ..add((x + 0.5) / cells)
              ..add((y + 0.5) / cells);
          }
        }
      }
    }
    return Float32List.fromList(a);
  }();

  /// 애매한 네모가 진짜 얼굴이면 자리 잡은 네모. 진짜 얼굴은 찾은 점으로 네모를 다시 잡아도 점이 제자리에 머물고,
  /// 얼굴처럼 보인 무늬(음식·손)는 볼 때마다 미끄러진다 — 견본 97장에서 잰 값.
  _Box? _settles(_Pixels px, _Box from) {
    var box = from;
    Float32List? last;
    for (var k = 0; k < 3; k++) {
      final p = _trace(px, box);
      if (p == null) return null;
      final next = _Box.around(p, px.w, px.h);
      if (last != null) {
        var sum = 0.0;
        for (var i = 0; i < p.length; i += 3) {
          sum += (p[i] - last[i]).abs() * px.w + (p[i + 1] - last[i + 1]).abs() * px.h;
        }
        if (sum / (2 * count) / (next.side / _Box.room) > 0.025) return null;
      }
      last = p;
      box = next;
    }
    return box;
  }

  /// (점수, 네모) — 점수가 높은 차례.
  List<(double, _Box)> _look(_Pixels px) {
    const n = _finderSide;
    // 비율을 지키며 가운데 담고 남는 데는 검정.
    final side = math.max(px.w, px.h).toDouble();
    final left = (side - px.w) / 2;
    final top = (side - px.h) / 2;
    final input = Float32List(n * n * 3);
    final cell = side / n;
    var i = 0;
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        var (r, g, b) = (0, 0, 0);
        // 크게 줄이는 것이라 칸 안 네 곳을 고르게 본다 (한 점만 보면 자글거린다).
        for (final (dx, dy) in const [(0.25, 0.25), (0.75, 0.25), (0.25, 0.75), (0.75, 0.75)]) {
          final c = px.at(((x + dx) * cell - left).floor(), ((y + dy) * cell - top).floor());
          r += (c >> 16) & 255;
          g += (c >> 8) & 255;
          b += c & 255;
        }
        input[i++] = r / 510 - 1;
        input[i++] = g / 510 - 1;
        input[i++] = b / 510 - 1;
      }
    }
    _finder.getInputTensor(0).data = input.buffer.asUint8List();
    _finder.invoke();
    final raw = _floats(_finder.getOutputTensor(0), 896 * 16);
    final scores = _floats(_finder.getOutputTensor(1), 896);
    final found = <(double, List<double>)>[];
    for (var k = 0; k < 896; k++) {
      final s = 1 / (1 + math.exp(-scores[k].clamp(-100, 100)));
      if (s < _doubt) continue;
      final (ax, ay) = (_anchors[k * 2], _anchors[k * 2 + 1]);
      double v(int j) => raw[k * 16 + j] / n;
      found.add((
        s,
        // 가운데, 크기, 두 눈 (네모 찾기 그림 0~1).
        [v(0) + ax, v(1) + ay, v(2), v(3), v(4) + ax, v(5) + ay, v(6) + ax, v(7) + ay],
      ));
    }
    found.sort((a, b) => b.$1.compareTo(a.$1));
    // 겹친 것끼리 점수로 섞어 하나로 (MediaPipe 의 weighted NMS).
    final out = <(double, _Box)>[];
    while (found.isNotEmpty) {
      final (best, first) = found.first;
      final near = [
        for (final f in found)
          if (_overlap(first, f.$2) > 0.3 && (best < _maybe || f.$1 >= _maybe)) f,
      ];
      found.removeWhere((f) => _overlap(first, f.$2) > 0.3);
      final sum = near.fold<double>(0, (a, f) => a + f.$1);
      final m = [
        for (var j = 0; j < 8; j++)
          near.fold<double>(0, (a, f) => a + f.$1 * f.$2[j]) / math.max(sum, 1e-6),
      ];
      final turn = math.atan2((m[7] - m[5]) * side, (m[6] - m[4]) * side);
      out.add((
        best,
        _Box(m[0] * side - left, m[1] * side - top, math.max(m[2], m[3]) * side * _Box.room, turn),
      ));
    }
    return out;
  }

  static double _overlap(List<double> a, List<double> b) {
    double cut(int c, int s) =>
        math.min(a[c] + a[s] / 2, b[c] + b[s] / 2) - math.max(a[c] - a[s] / 2, b[c] - b[s] / 2);
    final w = cut(0, 2);
    final h = cut(1, 3);
    if (w <= 0 || h <= 0) return 0;
    return w * h / (a[2] * a[3] + b[2] * b[3] - w * h);
  }

  // ───── 점 478개 (256×256) ─────

  Float32List? _trace(_Pixels px, _Box box) {
    const n = _meshSide;
    final input = Float32List(n * n * 3);
    final cell = box.side / n;
    final (c, s) = (math.cos(box.turn) * cell, math.sin(box.turn) * cell);
    var i = 0;
    for (var y = 0; y < n; y++) {
      final v = y + 0.5 - n / 2;
      var sx = box.cx + (0.5 - n / 2) * c - v * s - 0.5;
      var sy = box.cy + (0.5 - n / 2) * s + v * c - 0.5;
      for (var x = 0; x < n; x++, sx += c, sy += s) {
        final x0 = sx.floor();
        final y0 = sy.floor();
        final fx = sx - x0;
        final fy = sy - y0;
        final a = px.near(x0, y0);
        final b = px.near(x0 + 1, y0);
        final d = px.near(x0, y0 + 1);
        final e = px.near(x0 + 1, y0 + 1);
        final (wa, wb, wd, we) = (
          (1 - fx) * (1 - fy) / 255,
          fx * (1 - fy) / 255,
          (1 - fx) * fy / 255,
          fx * fy / 255,
        );
        for (var k = 16; k >= 0; k -= 8) {
          input[i++] =
              ((a >> k) & 255) * wa +
              ((b >> k) & 255) * wb +
              ((d >> k) & 255) * wd +
              ((e >> k) & 255) * we;
        }
      }
    }
    _mesh.getInputTensor(0).data = input.buffer.asUint8List();
    _mesh.invoke();
    if (_floats(_mesh.getOutputTensor(1), 1)[0] < 0.5) return null;
    final raw = _floats(_mesh.getOutputTensor(0), count * 3);
    final out = Float32List(count * 3);
    for (var k = 0; k < count * 3; k += 3) {
      final u = raw[k] - n / 2;
      final v = raw[k + 1] - n / 2;
      out[k] = (box.cx + u * c - v * s) / px.w;
      out[k + 1] = (box.cy + u * s + v * c) / px.h;
      out[k + 2] = raw[k + 2] * cell / px.w;
    }
    return out;
  }

  static Float32List _floats(Tensor t, int n) {
    final d = t.data;
    return Float32List.fromList(d.buffer.asFloat32List(d.offsetInBytes, n));
  }
}

/// 얼굴을 담는 기운 정사각형 (픽셀).
class _Box {
  const new(this.cx, this.cy, this.side, this.turn);

  /// 앞 장면의 점으로: 점을 다 담는 네모의 1.5배, 두 눈꼬리의 기울기대로.
  factory around(Float32List p, int w, int h) {
    var (l, t, r, b) = (1e9, 1e9, -1e9, -1e9);
    for (var i = 0; i < p.length; i += 3) {
      l = math.min(l, p[i]);
      r = math.max(r, p[i]);
      t = math.min(t, p[i + 1]);
      b = math.max(b, p[i + 1]);
    }
    return _Box(
      (l + r) / 2 * w,
      (t + b) / 2 * h,
      math.max((r - l) * w, (b - t) * h) * room,
      math.atan2((p[263 * 3 + 1] - p[33 * 3 + 1]) * h, (p[263 * 3] - p[33 * 3]) * w),
    );
  }

  static const room = 1.5;

  final double cx;
  final double cy;
  final double side;
  final double turn;

  /// [o] 와 같은 얼굴인가 (가운데가 서로의 안쪽).
  bool covers(_Box o) {
    final d = math.sqrt((cx - o.cx) * (cx - o.cx) + (cy - o.cy) * (cy - o.cy));
    return d < math.max(side, o.side) * 0.3;
  }
}

/// 바로 선 그림의 한 점을 색 하나(0xRRGGBB)로. 점마다 갈림길을 줄이려고 프레임 모양을 미리 풀어 둔다.
class _Pixels {
  new(CameraFrame f) : w = f.uprightWidth, h = f.uprightHeight, _frame = f {
    final (x0, y0) = f.sensorAt(0, 0);
    final (xr, yr) = f.sensorAt(1, 0);
    final (xd, yd) = f.sensorAt(0, 1);
    _x0 = x0;
    _y0 = y0;
    _ax = xr - x0;
    _ay = yr - y0;
    _bx = xd - x0;
    _by = yd - y0;
  }

  final int w;
  final int h;
  final CameraFrame _frame;
  late final int _x0;
  late final int _y0;
  late final int _ax;
  late final int _ay;
  late final int _bx;
  late final int _by;

  /// 밖은 검정.
  int at(int x, int y) => x < 0 || y < 0 || x >= w || y >= h ? 0 : _read(x, y);

  /// 밖은 가장 가까운 가장자리.
  int near(int x, int y) =>
      _read(x < 0 ? 0 : (x >= w ? w - 1 : x), y < 0 ? 0 : (y >= h ? h - 1 : y));

  int _read(int x, int y) {
    final (r, g, b) = _frame.rgbAt(_x0 + _ax * x + _bx * y, _y0 + _ay * x + _by * y);
    return r << 16 | g << 8 | b;
  }
}

/// 딴 일꾼에서 도는 [MeshNet] — 화면이 안 끊긴다. 부탁은 온 차례대로 하나씩.
class MeshWorker {
  new _(this._to, this._from);

  final SendPort _to;
  final ReceivePort _from;
  final _waiting = <int, Completer<List<(Float32List, FacePatch)>>>{};
  int _next = 0;
  bool closed = false;

  /// 모델을 못 열면 오류.
  static Future<MeshWorker> start(Uint8List finder, Uint8List mesh) async {
    final from = ReceivePort();
    final ready = Completer<SendPort>();
    late final MeshWorker worker;
    from.listen((m) {
      switch (m) {
        case final SendPort p:
          ready.complete(p);
        case (final int id, final List<(Float32List, FacePatch)> faces):
          worker._waiting.remove(id)?.complete(faces);
        case (final int id, final String error):
          worker._waiting.remove(id)?.completeError(StateError(error));
        // 시작하다 죽음 (onError 는 글자 두 개짜리 목록).
        case final Object error:
          if (!ready.isCompleted) ready.completeError(StateError('$error'));
      }
    });
    final isolate = await Isolate.spawn(_work, (
      from.sendPort,
      finder,
      mesh,
    ), onError: from.sendPort);
    try {
      return worker = MeshWorker._(await ready.future, from);
    } on Object {
      from.close();
      isolate.kill();
      rethrow;
    }
  }

  Future<List<(Float32List, FacePatch)>> find(CameraFrame frame, {bool fresh = false}) {
    if (closed) return Future.error(StateError('closed'));
    final id = _next++;
    final done = _waiting[id] = Completer();
    _to.send((id, frame, fresh));
    return done.future;
  }

  void close() {
    if (closed) return;
    closed = true;
    // 끊지 않고 스스로 끝내게 둔다 — 하던 장면을 마치고 모델 메모리를 돌려준 뒤 저절로 사라진다.
    _to.send(null);
    for (final w in _waiting.values) {
      w.completeError(StateError('closed'));
    }
    _waiting.clear();
    _from.close();
  }

  static void _work((SendPort, Uint8List, Uint8List) start) {
    final (to, finder, mesh) = start;
    final net = MeshNet(finder, mesh);
    final from = ReceivePort();
    to.send(from.sendPort);
    from.listen((m) {
      if (m case (final int id, final CameraFrame frame, final bool fresh)) {
        try {
          final (w, h) = (frame.uprightWidth, frame.uprightHeight);
          to.send((
            id,
            [
              for (final p in net.find(frame, fresh: fresh))
                (
                  p,
                  FacePatch.of(p, (x, y) {
                    final (sx, sy) = frame.sensorAt((x * w).floor(), (y * h).floor());
                    return frame.rgbAt(sx, sy);
                  }),
                ),
            ],
          ));
        } on Object catch (e) {
          to.send((id, '$e'));
        }
        return;
      }
      net.close();
      from.close();
    });
  }
}
