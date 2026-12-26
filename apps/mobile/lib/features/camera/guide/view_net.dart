import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:beautychange/features/camera/live/camera_frame.dart';
import 'package:flutter/services.dart';
import 'package:flutter_litert/flutter_litert.dart' show Interpreter, InterpreterOptions;

/// 구도 고르기 (ADR 0067). 시험은 가짜.
abstract interface class ViewFinder {
  /// 사진 찍는 사람이 가운데로 잡았을 곳이 지금 가운데에서 얼마나 떨어져 있나 (보이는 화면 너비·높이의 몇 배).
  /// [aspect](가로÷세로) = 화면에 보이는 비율. 이 폰에서 못 켜면 null.
  Future<Offset?> look(CameraFrame frame, double aspect);

  Future<void> close();
}

/// 우리가 가르친 작은 모델에게 지금 화면을 한 번 보여 주고 묻는다. 기기 안에서만, 사진은 남기지 않는다.
/// 무엇이 찍혔는지, 어떤 구도가 옳은지 적어 둔 규칙은 없다 — 사람들이 찍은 사진을 엉뚱하게 잘라 놓고 원래 가운데를 찾게 해서 배웠다.
class LiteRtViewFinder implements ViewFinder {
  static const asset = 'assets/models/view_aim.tflite';

  Future<SendPort>? _open;
  ReceivePort? _from;
  final _waiting = <int, Completer<Offset?>>{};
  int _next = 0;
  bool _broken = false;

  Future<SendPort> _start() async {
    final d = await rootBundle.load(asset);
    final model = d.buffer.asUint8List(d.offsetInBytes, d.lengthInBytes);
    final from = _from = ReceivePort();
    final ready = Completer<SendPort>();
    from.listen((m) {
      switch (m) {
        case final SendPort p:
          ready.complete(p);
        case (final int id, final List<double>? r):
          _waiting.remove(id)?.complete(r == null ? null : Offset(r[0], r[1]));
        // 모델을 못 열었다 (onError 는 글자 두 개짜리 목록).
        case final Object e:
          if (!ready.isCompleted) ready.completeError(StateError('$e'));
      }
    });
    await Isolate.spawn(_work, (from.sendPort, model), onError: from.sendPort);
    return await ready.future;
  }

  @override
  Future<Offset?> look(CameraFrame frame, double aspect) async {
    if (_broken) return null;
    try {
      final to = await (_open ??= _start());
      final id = _next++;
      final done = _waiting[id] = Completer();
      to.send((id, frame, aspect));
      return await done.future;
    } on Object {
      _broken = true;
      return null;
    }
  }

  @override
  Future<void> close() async {
    final open = _open;
    _open = null;
    // 끊지 않고 스스로 끝내게 둔다 (하던 채점을 마치고 모델 메모리를 돌려준다).
    await open?.then((p) => p.send(null), onError: (Object _) {});
    for (final w in _waiting.values) {
      w.complete(null);
    }
    _waiting.clear();
    _from?.close();
    _from = null;
  }

  static void _work((SendPort, Uint8List) start) {
    final (to, model) = start;
    final net = Interpreter.fromBuffer(model, options: InterpreterOptions()..threads = 2)
      ..allocateTensors();
    final from = ReceivePort();
    to.send(from.sendPort);
    from.listen((m) {
      if (m case (final int id, final CameraFrame frame, final double aspect)) {
        List<double>? out;
        try {
          final (rgb, w, h) = uprightRgb(frame, aspect);
          net.getInputTensor(0).data = squareOf(rgb, w, h, side: _side).buffer.asUint8List();
          net.invoke();
          final d = ByteData.sublistView(Uint8List.fromList(net.getOutputTensor(0).data));
          out = [d.getFloat32(0, Endian.host), d.getFloat32(4, Endian.host)];
        } on Object {
          out = null;
        }
        to.send((id, out));
        return;
      }
      net.close();
      from.close();
    });
  }

  static const _side = 224;
}

/// 화면에 보이는 만큼만 바로 세운 작은 RGB (긴 변 [long]). 칸마다 네 점을 섞어 자글거림을 줄인다.
(Uint8List, int, int) uprightRgb(CameraFrame f, double aspect, {int long = 336}) {
  final c = centerCrop(f.uprightWidth, f.uprightHeight, aspect);
  final k = math.max(1, math.max(c.w, c.h) / long);
  final w = (c.w / k).floor();
  final h = (c.h / k).floor();
  final out = Uint8List(w * h * 3);
  final off = k < 2 ? const [0.5] : const [0.25, 0.75];
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var (r, g, b) = (0, 0, 0);
      for (final oy in off) {
        for (final ox in off) {
          final (sx, sy) = f.sensorAt(
            c.x + math.min(((x + ox) * k).floor(), c.w - 1),
            c.y + math.min(((y + oy) * k).floor(), c.h - 1),
          );
          final (pr, pg, pb) = f.rgbAt(sx, sy);
          r += pr;
          g += pg;
          b += pb;
        }
      }
      final n = off.length * off.length;
      final i = (y * w + x) * 3;
      out[i] = r ~/ n;
      out[i + 1] = g ~/ n;
      out[i + 2] = b ~/ n;
    }
  }
  return (out, w, h);
}

/// 비율과 상관없이 [side]×[side] 0~1 그림으로 (가르칠 때와 같은 이중 선형).
Float32List squareOf(Uint8List rgb, int w, int h, {required int side}) {
  final out = Float32List(side * side * 3);
  final kx = w / side;
  final ky = h / side;
  var o = 0;
  for (var y = 0; y < side; y++) {
    final fy = ((y + 0.5) * ky - 0.5).clamp(0.0, h - 1.0);
    final iy = math.min(fy.floor(), math.max(0, h - 2));
    final ty = fy - iy;
    for (var x = 0; x < side; x++) {
      final fx = ((x + 0.5) * kx - 0.5).clamp(0.0, w - 1.0);
      final ix = math.min(fx.floor(), math.max(0, w - 2));
      final tx = fx - ix;
      final a = (iy * w + ix) * 3;
      final b = a + (w > 1 ? 3 : 0);
      final c = a + (h > 1 ? w * 3 : 0);
      final d = c + (w > 1 ? 3 : 0);
      for (var ch = 0; ch < 3; ch++) {
        final t = rgb[a + ch] * (1 - tx) + rgb[b + ch] * tx;
        final u = rgb[c + ch] * (1 - tx) + rgb[d + ch] * tx;
        out[o++] = (t * (1 - ty) + u * ty) / 255;
      }
    }
  }
  return out;
}
