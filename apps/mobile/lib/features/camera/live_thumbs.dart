import 'dart:async';
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/features/camera/fx/face_model.dart';
import 'package:beautychange/features/camera/live/live_camera_engine.dart';
import 'package:beautychange/features/camera/live/live_shader.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_effects.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/foundation.dart';

/// 필터 띠 동그라미 = 지금 카메라에 비친 모습(작은 정사각형 프레임)에 그 필터를 입힌 그림.
///
/// 기기 기본 카메라의 필터 고르기처럼 내 얼굴로 바로 비교된다. 프레임은 엔진이 몇 초마다 넘겨 주고(렌즈를 바꾸면 바로),
/// 그때 화면에 보이는 칸만 다시 그린다. 그리기는 미리보기와 같은 셰이더로 그 자리에서 끝난다 ([paintLiveLook]).
class LiveThumbs extends ChangeNotifier {
  new(this.source) {
    source.addListener(_onFrame);
    _onFrame();
    unawaited(_load());
  }

  final ValueListenable<LiveThumbFrame?> source;

  ui.FragmentProgram? _program;
  ui.Image? _blank;
  GrainTiles _grain = noGrain;
  ui.Image? _frame;
  CameraLens _lens = CameraLens.rear;
  int _gen = -1;
  int _decoding = -1;
  bool _disposed = false;
  final _done = <String, (int, ui.Image)>{};
  final _waiting = <String>{};

  /// 지금 프레임 번호 (아직 없으면 -1).
  int get gen => _gen;

  /// 띠를 손으로 미는 동안은 새 프레임을 받지 않는다 (보이는 칸을 한꺼번에 다시 그리면 손을 못 따라간다).
  bool get hold => _hold;
  bool _hold = false;
  set hold(bool on) {
    if (_hold == on) return;
    _hold = on;
    if (!on) _onFrame();
  }

  Future<void> _load() async {
    final (program, blank, grain) = await (
      liveCameraProgram(),
      livePixel(),
      grainFor(allGrain),
    ).wait;
    if (_disposed) return;
    _program = program;
    _blank = blank;
    _grain = grain;
    notifyListeners();
  }

  /// 칸 [slot] 의 모양([layer] = 지금 렌즈·세기)을 입힌 그림. 색표를 푸는 중이면 앞 프레임 그림, 그것도 없으면 null.
  /// 필터는 색만, 카메라 묶음은 빛·흐림까지 입힌다 (그게 그 카메라의 얼굴이라).
  ui.Image? imageFor(FilterSlot slot, FilterLayer layer) {
    final f = slot.filter;
    if (f == null) return null;
    // 렌즈마다 색표가 달라도 열쇠엔 안 넣는다: 렌즈를 바꾸면 새 프레임이 와서 다시 그린다.
    final key = _keyOf(slot, layer);
    final hit = _done[key];
    if (hit != null && hit.$1 == _gen) return hit.$2;
    final (frame, program, blank) = (_frame, _program, _blank);
    if (frame == null || program == null || blank == null) return hit?.$2;
    final asset = f.lutAsset(_lens);
    if (lutStripReady(asset) == null) {
      if (_waiting.add(asset)) {
        unawaited(
          lutStripImage(asset).then((strip) {
            // 못 읽는 색표는 다시 안 부른다 (그 칸은 이름 글자 그대로).
            if (strip == null || _disposed) return;
            _waiting.remove(asset);
            notifyListeners();
          }),
        );
      }
      return hit?.$2;
    }
    final out = paintLiveLook(
      frame,
      program: program,
      blank: blank,
      lut: liveLutOf(layer, asset: asset),
      fx: slot.camera == null ? noEffects : effectsOfLayer(layer),
      grain: _grain,
    );
    _done[key] = (_gen, out);
    return out;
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
    if (t == null || _hold || t.gen == _decoding) return;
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
