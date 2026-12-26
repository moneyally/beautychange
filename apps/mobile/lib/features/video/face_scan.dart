import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/features/camera/fx/face_model.dart';
import 'package:beautychange/features/camera/fx/face_smooth.dart';
import 'package:beautychange/features/camera/live/camera_frame.dart';
import 'package:beautychange/features/camera/live/frame_faces.dart';
import 'package:beautychange/features/camera/video/video_shot.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:flutter/foundation.dart';

/// 앨범 영상에서 얼굴을 미리 찾아 둔다 (ADR 0065). 기기가 장면을 작게 줄여 차례로 주면 얼굴 점을 재고, 떨림을 거른다.
///
/// 2초씩 끊어 앞에서부터 — 다 안 끝나도 찾은 데까지 화면에 효과가 붙는다. 고른 구간만 보고, 늘리면 그만큼만 더 본다.
class FaceScan extends ChangeNotifier {
  new({required this.path, required this.length, required this.scanner, required this.finder});

  final String path;
  final Duration length;
  final VideoScanner scanner;
  final FrameFaceFinder finder;

  static const _block = Duration(seconds: 2);

  /// 1초에 몇 장 재나. 사이는 이어서 채운다([lerpFaces]). 아주 긴 구간(빠르게 돌릴 영상)은 성기게 — 어차피 빨리 지나간다.
  static const _fps = 15;
  static const _fpsLong = 8;
  static const _long = Duration(seconds: 60);

  /// 줄인 장면의 긴 변. 얼굴 점 모델이 얼굴을 256 칸으로 보니 이만하면 넉넉하다.
  static const _edge = 640;

  /// 칸이 이어지는 데서 튀지 않게 옆 칸을 이만큼 같이 거른다 (장).
  static const _lap = 8;

  static final DateTime _zero = DateTime.utc(2026);

  final _raw = <int, List<(Duration, List<FaceGeometry>)>>{};
  final _smooth = <int, List<(Duration, List<FaceGeometry>)>>{};
  (int, int) _want = (0, 0);
  bool _running = false;
  bool _closed = false;

  /// 장면을 못 꺼내는 영상이다.
  bool get failed => _failed;
  bool _failed = false;

  /// 얼굴이 한 번이라도 보였나.
  bool get sawFace => _sawFace;
  bool _sawFace = false;

  /// 처음 찾은 얼굴 (효과 칸을 내 얼굴로 보여 준다).
  FacePhoto? get me => _me;
  FacePhoto? _me;

  /// 고른 구간을 다 봤나.
  bool get done => _failed || _missing() == null;

  /// 고른 구간에서 본 만큼 0~1.
  double get progress {
    final (a, b) = _want;
    if (_failed || b <= a) return 1;
    var n = 0.0;
    for (var i = a; i < b; i++) {
      if (_smooth.containsKey(i)) n++;
    }
    return math.min((n + _part) / (b - a), 1);
  }

  /// 지금 보고 있는 칸에서 본 만큼 0~1 (퍼센트가 뚝뚝 뛰지 않게).
  double _part = 0;

  /// 원본 시각·바로 선 원본 0~1 자리의 얼굴들.
  OverlayTrack get track => _track ??= _build();
  OverlayTrack? _track;

  int? _missing() {
    final (a, b) = _want;
    for (var i = a; i < b; i++) {
      if (!_smooth.containsKey(i)) return i;
    }
    return null;
  }

  /// 이 구간의 얼굴이 필요하다. 이미 본 데는 다시 안 본다.
  void want(Duration from, Duration to) {
    final last = (math.min(to.inMicroseconds, length.inMicroseconds) / _block.inMicroseconds)
        .ceil();
    _want = (from.inMicroseconds ~/ _block.inMicroseconds, math.max(last, 1));
    if (!_running && !_closed && !done) unawaited(_run());
  }

  /// 장면 꺼내기가 실패했으면 못 본 데부터 한 번 더.
  void again() {
    if (!_failed || _closed) return;
    _failed = false;
    _part = 0;
    if (!_running) unawaited(_run());
  }

  /// 고른 구간을 다 볼 때까지 (그만두거나 실패해도 끝난다).
  Future<void> settled() async {
    while (!done && !_closed) {
      final next = Completer<void>();
      void go() {
        if (!next.isCompleted) next.complete();
      }

      addListener(go);
      _onClose = go;
      await next.future;
      _onClose = null;
      if (!_closed) removeListener(go);
    }
  }

  VoidCallback? _onClose;

  Future<void> _run() async {
    _running = true;
    try {
      while (!_closed) {
        final i = _missing();
        if (i == null) break;
        final got = <(Duration, List<FaceGeometry>)>[];
        final (a, b) = _want;
        final end = _block * (i + 1);
        await scanner.scan(
          path,
          start: _block * i,
          end: end < length ? end : length,
          fps: _block * (b - a) > _long ? _fpsLong : _fps,
          longEdge: _edge,
          onScene: (scene) async {
            if (_closed) return false;
            final frame = _frameOf(scene);
            final faces = await finder.find(frame);
            if (_closed) return false;
            got.add((scene.at, faces));
            if (got.length % 5 == 0) {
              final seen = (scene.at - _block * i).inMicroseconds / _block.inMicroseconds;
              _part = seen.clamp(0, 1).toDouble();
              notifyListeners();
            }
            if (faces.isNotEmpty) {
              _sawFace = true;
              if (_me == null) unawaited(_remember(frame, faces));
            }
            return true;
          },
        );
        if (_closed) return;
        _raw[i] = got;
        _part = 0;
        for (final k in [i - 1, i, i + 1]) {
          if (_raw.containsKey(k)) _smooth[k] = _filter(k);
        }
        // 옆 칸까지 다 거른 칸은 이음매만 남긴다 (긴 영상에서 기억을 아낀다).
        for (final k in [i - 1, i, i + 1]) {
          final r = _raw[k];
          if (r != null &&
              r.length > _lap * 2 &&
              (k == 0 || _raw.containsKey(k - 1)) &&
              _raw.containsKey(k + 1)) {
            _raw[k] = [...r.take(_lap), ...r.skip(r.length - _lap)];
            _trimmed.add(k);
          }
        }
        _track = null;
        notifyListeners();
      }
    } on Object {
      if (_closed) return;
      _failed = true;
      notifyListeners();
    } finally {
      _running = false;
    }
  }

  final _trimmed = <int>{};

  /// 앞에서 한 번, 뒤에서 한 번 걸러 가운데를 쓴다 → 떨림은 없고 늦지도 않는다 (다 찍힌 영상이라 뒤를 볼 수 있다).
  List<(Duration, List<FaceGeometry>)> _filter(int k) {
    if (_trimmed.contains(k)) return _smooth[k]!;
    final mine = _raw[k]!;
    final before = _raw[k - 1] ?? const [];
    final after = _raw[k + 1] ?? const [];
    final all = [...before.skip(math.max(0, before.length - _lap)), ...mine, ...after.take(_lap)];
    if (all.isEmpty) return const [];
    final go = FaceSmoother();
    final back = FaceSmoother();
    final ahead = [for (final (t, f) in all) go.push(f, t)];
    final end = all.last.$1;
    final behind = [for (final (t, f) in all.reversed) back.push(f, end - t)].reversed.toList();
    final skip = math.min(before.length, _lap);
    return [
      for (var i = 0; i < mine.length; i++)
        (mine[i].$1, lerpFaces(ahead[skip + i], behind[skip + i], 0.5)),
    ];
  }

  OverlayTrack _build() {
    final out = OverlayTrack();
    for (final k in _smooth.keys.toList()..sort()) {
      for (final (t, faces) in _smooth[k]!) {
        out.addFaces(_zero.add(t), faces);
      }
    }
    return out..close(_zero.add(length));
  }

  Future<void> _remember(CameraFrame frame, List<FaceGeometry> faces) async {
    final face = squareFaceOf(faces, frame);
    if (face == null) return;
    const side = 330;
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      uprightSquareRgba(frame, side: side),
      side,
      side,
      ui.PixelFormat.rgba8888,
      done.complete,
    );
    final image = await done.future;
    if (_closed || _me != null) return image.dispose();
    _me = (image: image, face: face);
    notifyListeners();
  }

  static CameraFrame _frameOf(VideoScene s) => CameraFrame(
    width: s.width,
    height: s.height,
    format: s.bgra ? FrameFormat.bgra8888 : FrameFormat.nv21,
    planes: [FramePlane(s.bytes, bytesPerRow: s.bytesPerRow, bytesPerPixel: s.bgra ? 4 : 1)],
    rotation: s.rotation,
  );

  @override
  void dispose() {
    _closed = true;
    _onClose?.call();
    unawaited(finder.close());
    _me?.image.dispose();
    super.dispose();
  }
}
