import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/features/camera/fx/face_fx.dart';
import 'package:beautychange/features/camera/fx/face_smooth.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_effects.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show Offset, Rect, Size;

/// 찍는 동안 본 얼굴·반짝이 자리와 그 시각 (화면에 보인 방향 0~1). 저장할 때 같은 자리에 다시 그린다 (ADR 0048).
///
/// 시각은 **끝에서 잰다**: 안드로이드는 녹화가 실제로 몇 초에 시작됐는지 알려 주지 않지만 끝난 때는 안다.
/// 영상 길이를 알게 되면 `길이 − 끝까지 남은 시간` 이 영상 속 시각이다.
class OverlayTrack {
  final List<(DateTime, List<FaceGeometry>)> _faces = [];
  final List<(DateTime, List<SparklePoint>)> _sparkles = [];
  DateTime? _end;

  bool get isEmpty => _faces.isEmpty && _sparkles.isEmpty;

  void addFaces(DateTime at, List<FaceGeometry> faces) => _faces.add((at, faces));
  void addSparkles(DateTime at, List<SparklePoint> points) => _sparkles.add((at, points));

  /// 그만 찍은 때를 적는다.
  // ignore: use_setters_to_change_properties (한 번 하는 일이라 함수가 읽기 쉽다)
  void close(DateTime end) => _end = end;

  /// 좌우를 뒤집은 것 ('보이는 그대로 저장'을 끈 셀카).
  OverlayTrack flipped() => moved((p) => Offset(1 - p.dx, p.dy));

  /// 자리를 옮긴 것 (0~1 → 0~1).
  OverlayTrack moved(Offset Function(Offset p) to) {
    final out = OverlayTrack().._end = _end;
    for (final (t, faces) in _faces) {
      out.addFaces(t, [for (final f in faces) mapFace(f, to)]);
    }
    for (final (t, points) in _sparkles) {
      out.addSparkles(t, [
        for (final s in points)
          if (to(Offset(s.x, s.y)) case final p) (x: p.dx, y: p.dy, strength: s.strength),
      ]);
    }
    return out;
  }

  /// 이만큼 비면 얼굴이 사라진 것으로 본다 (빈 목록도 기록하니 보통은 그 전에 바뀐다).
  static const gap = Duration(milliseconds: 700);

  /// [at] = 영상 속 시각, [length] = 영상 길이.
  List<FaceGeometry> facesAt(Duration at, Duration length) {
    final when = _when(at, length);
    final i = _before(_faces, when);
    if (i < 0) {
      // 첫 얼굴을 찾기 직전 (시작하자마자 효과가 비어 보이지 않게).
      if (_faces.isEmpty || _faces.first.$1.difference(when) > gap) return const [];
      return _faces.first.$2;
    }
    final (t0, a) = _faces[i];
    if (i + 1 >= _faces.length) return when.difference(t0) > gap ? const [] : a;
    final (t1, b) = _faces[i + 1];
    final span = t1.difference(t0);
    if (span > gap) return when.difference(t0) > gap ? const [] : a;
    if (a.isEmpty || b.isEmpty || span <= Duration.zero) return a;
    return lerpFaces(a, b, when.difference(t0).inMicroseconds / span.inMicroseconds);
  }

  List<SparklePoint> sparklesAt(Duration at, Duration length) {
    if (_sparkles.isEmpty) return const [];
    final i = _before(_sparkles, _when(at, length));
    return _sparkles[i < 0 ? 0 : i].$2;
  }

  DateTime _when(Duration at, Duration length) => (_end ?? DateTime(0)).subtract(length - at);

  /// [when] 이전 마지막 기록의 자리 (없으면 −1).
  static int _before<T>(List<(DateTime, T)> list, DateTime when) {
    var lo = 0;
    var hi = list.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (list[mid].$1.isAfter(when)) {
        hi = mid;
      } else {
        lo = mid + 1;
      }
    }
    return lo - 1;
  }
}

/// 방금 찍은 동영상: 필터를 입히기 전 파일 + 찍을 때 화면에 보이던 모양.
@immutable
class VideoShot {
  const new({
    required this.path,
    required this.lens,
    required this.flip,
    required this.frame,
    required this.aspectRatio,
    required this.layer,
    required this.beauty,
    required this.track,
    required this.takenAt,
    required this.hasSound,
    this.filterId,
    this.faceEffect,
    this.faceFx,
    this.maxLongEdge,
    this.cropAt = _middle,
  });

  final String path;
  final CameraLens lens;

  /// 파일을 좌우로 뒤집어야 화면에서 보던(또는 설정에서 고른) 방향이 되나.
  final bool flip;

  /// 미리보기(= 얼굴·반짝이 자리의 기준) 크기. 바로 선 방향.
  final Size frame;

  /// 가로 ÷ 세로. 파일은 센서 비율 그대로라 가운데를 이 비율로 쓴다.
  final double aspectRatio;

  /// 찍을 때 필터 한 장(카메라 묶음이면 값까지)과 피부 보정.
  final FilterLayer layer;
  final List<RenderStep> beauty;
  final OverlayTrack track;
  final DateTime takenAt;

  /// 마이크를 허락받아 소리가 들어 있나.
  final bool hasSound;

  final String? filterId;

  /// 얼굴에 그려진 얼굴 효과 (찍는 동안 얼굴이 한 번이라도 보였을 때만).
  final FaceEffectDef? faceEffect;
  final FaceFx? faceFx;

  /// 저장할 때 긴 변의 상한 (4K 앨범 영상). null 이면 원본 크기.
  final double? maxLongEdge;

  /// 자를 때 어디를 남길지 0~1 (0 = 왼쪽·위 끝, 0.5 = 가운데).
  final Offset cropAt;

  /// 바로 선 파일 크기 [file] 에서 쓸 자리 0~1.
  Rect cropOf(Size file) {
    final have = file.width / file.height;
    final w = have > aspectRatio ? aspectRatio / have : 1.0;
    final h = have > aspectRatio ? 1.0 : have / aspectRatio;
    return Rect.fromLTWH((1 - w) * cropAt.dx, (1 - h) * cropAt.dy, w, h);
  }

  static const _middle = Offset(0.5, 0.5);

  /// 저장할 크기: 자른 자리의 픽셀 그대로, H.264 라 짝수로.
  Size outputOf(Size file) {
    final c = cropOf(file);
    final size = Size(file.width * c.width, file.height * c.height);
    final most = maxLongEdge ?? size.longestSide;
    final k = size.longestSide > most ? most / size.longestSide : 1.0;
    return Size(evenPixels(size.width * k), evenPixels(size.height * k));
  }
}

/// H.264 는 짝수 크기만 받는다.
double evenPixels(double v) => ((v / 2).round() * 2).toDouble();
