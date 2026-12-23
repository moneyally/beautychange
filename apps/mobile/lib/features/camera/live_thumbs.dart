import 'dart:async';
import 'dart:ui' as ui;

import 'package:beautychange/features/camera/live/live_camera_engine.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/foundation.dart';

/// 필터 띠 동그라미 = 지금 카메라에 비친 모습(작은 정사각형 프레임)에 그 필터를 입힌 그림.
///
/// 기기 기본 카메라의 필터 고르기처럼 내 얼굴로 바로 비교된다. 프레임은 엔진이 몇 초마다 넘겨 주고(렌즈를 바꾸면 바로),
/// 그때 화면에 보이는 칸만 다시 굽는다 (한 번에 하나씩, 편집기·저장과 같은 LUT 계산 bakeLut).
/// 새로 굽는 동안은 앞 그림을 그대로 보여 줘 깜빡이지 않는다.
class LiveThumbs extends ChangeNotifier {
  new(this.source, this.luts) {
    source.addListener(_onFrame);
    _onFrame();
  }

  final ValueListenable<LiveThumbFrame?> source;
  final LutCache luts;

  ui.Image? _frame;
  CameraLens _lens = CameraLens.rear;
  int _gen = -1;
  int _decoding = -1;
  bool _disposed = false;
  final _done = <String, (int, ui.Image)>{};
  final _pending = <String>{};
  Future<void>? _queue;

  /// 지금 프레임 번호 (아직 없으면 -1).
  int get gen => _gen;

  /// [f] 를 세기 [amount](0~1)로 입힌 그림. 아직이면 앞 프레임 그림, 그것도 없으면 null. 지금 프레임으로 굽기를 건다.
  ui.Image? imageFor(FilterDef f, double amount) {
    final key = '${f.id}@${amount.toStringAsFixed(2)}';
    final hit = _done[key];
    // 굽는 중 표시는 프레임마다 따로: 앞 프레임 굽기가 밀려 있어도 새 프레임 굽기를 건다 (앞 것은 건너뛴다).
    final job = '$key#$_gen';
    if (_frame != null && (hit == null || hit.$1 != _gen) && _pending.add(job)) {
      final frame = _frame!;
      final gen = _gen;
      final lens = _lens;
      final run = (_queue ?? Future<void>.value()).then((_) async {
        if (_disposed || gen != _gen) return; // 그 사이 새 프레임이 왔으면 새 걸로 다시 부른다
        try {
          final table = await luts.table(f.id, lens: lens);
          final out = await bakeLut(frame, table, amount: amount);
          if (_disposed) return;
          _done[key] = (gen, out);
          notifyListeners();
        } on Object {
          // LUT 를 못 읽으면 그 칸은 이름 글자 그대로.
        }
      });
      _queue = run.whenComplete(() => _pending.remove(job));
    }
    return hit?.$2;
  }

  void _onFrame() {
    final t = source.value;
    if (t == null || t.gen == _decoding) return;
    _decoding = t.gen;
    ui.decodeImageFromPixels(t.rgba, t.side, t.side, ui.PixelFormat.rgba8888, (image) {
      if (_disposed || t.gen != _decoding) return;
      _frame = image;
      _lens = t.lens;
      _gen = t.gen;
      notifyListeners();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    source.removeListener(_onFrame);
    super.dispose();
  }
}
