import 'dart:async';
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/features/camera/face_fx/face_model.dart';
import 'package:beautychange/features/camera/live/live_camera_engine.dart';
import 'package:beautychange/features/camera/look_bake.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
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

  /// 칸 [slot] 의 모양([layer] = 지금 렌즈·세기)을 입힌 그림. 아직이면 앞 프레임 그림, 그것도 없으면 null.
  /// 지금 프레임으로 굽기를 건다. 필터는 색만, 카메라 묶음은 빛·흐림까지 입힌다 (그게 그 카메라의 얼굴이라).
  ui.Image? imageFor(FilterSlot slot, FilterLayer layer) {
    final f = slot.filter;
    if (f == null) return null;
    final amount = layer.intensity / 100;
    // 렌즈마다 색표가 달라도 열쇠엔 안 넣는다: 렌즈를 바꾸면 새 프레임이 와서 다시 굽는다.
    final key = _keyOf(slot, layer);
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
          final out = slot.camera == null
              ? await bakeLut(frame, await luts.table(f.id, lens: lens), amount: amount)
              : await bakeLook(frame, layer, luts, lens: lens, paper: false);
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

  /// 저장한 효과를 씌워 볼 내 얼굴: 칸 [slot] 의 색을 입힌 그림과 그 그림의 얼굴.
  /// 얼굴이 잠깐 안 잡히면 마지막으로 잡힌 것을 그대로 쓴다 (깜빡이지 않게). 한 번도 없으면 null.
  FacePhoto? faceFor(FilterSlot slot, FilterLayer layer) {
    final image = slot.filter == null ? _frame : imageFor(slot, layer);
    final gen = slot.filter == null ? _gen : _genOf(slot, layer);
    if (image != null && _faces[gen] != null) {
      return _met[slot.id!] = (image: image, face: _faces[gen]!);
    }
    return _met[slot.id!];
  }

  int _genOf(FilterSlot slot, FilterLayer layer) => _done[_keyOf(slot, layer)]?.$1 ?? -1;

  static String _keyOf(FilterSlot slot, FilterLayer layer) =>
      '${slot.id}@${layer.intensity}@${layer.effectsJson}@${layer.ops}';

  final _faces = <int, FaceGeometry?>{};
  final _met = <String, FacePhoto>{};

  void _onFrame() {
    final t = source.value;
    if (t == null || t.gen == _decoding) return;
    _decoding = t.gen;
    ui.decodeImageFromPixels(t.rgba, t.side, t.side, ui.PixelFormat.rgba8888, (image) {
      if (_disposed || t.gen != _decoding) return;
      _frame = image;
      _lens = t.lens;
      _gen = t.gen;
      _faces[t.gen] = t.face;
      while (_faces.length > 8) {
        _faces.remove(_faces.keys.first);
      }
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
