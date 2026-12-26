import 'dart:math' as math;

import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:flutter/painting.dart';

/// 얼굴 찾기가 늦는 만큼 앞질러 그리기 (ADR 0062 보탬).
///
/// 점 찾기는 프레임 한 장에 수십 ms 가 걸리고 1초에 열몇 번뿐인데, 카메라 화면은 그동안에도 흐른다. 찾은 자리에 그대로 그리면
/// 고개를 돌릴 때 안경·글리터가 얼굴 뒤를 뚝뚝 끊기며 쫓아왔다. 얼굴마다 움직이던 빠르기를 재서 그 프레임 뒤로 지난 시간만큼
/// 옮긴다. 미리보기만 쓴다 — 찍은 사진은 그 사진에서 다시 찾고, 동영상은 찍힌 때를 알고 있어 늦지 않는다.
class FaceDrift {
  /// 이보다 오래된 얼굴은 더 앞지르지 않는다 (엉뚱한 데로 날아가지 않게).
  static const most = Duration(milliseconds: 130);

  /// 이보다 띄엄띄엄 보이면(발열 단계) 빠르기를 믿지 않는다.
  static const _far = Duration(milliseconds: 260);

  var _faces = const <({Offset at, double wide, Offset speed})>[];
  DateTime? _shot;

  /// [shot] = 이 얼굴들이 찍힌 때. 얼굴 차례는 [shiftOf] 의 차례와 같다.
  void push(List<FaceGeometry> faces, DateTime shot) {
    final before = _shot;
    final gap = before == null ? Duration.zero : shot.difference(before);
    final dt = gap.inMicroseconds / 1e6;
    _faces = [
      for (final f in faces)
        () {
          final at = f.oval.isEmpty ? Offset.zero : FaceGeometry.meanOf(f.oval);
          final wide = _wideOf(f);
          var speed = Offset.zero;
          if (dt > 0 && gap <= _far) {
            for (final old in _faces) {
              if ((old.at - at).distance < 0.5 * wide) {
                // 한 번 튄 값에 끌려가지 않게 앞 빠르기와 섞는다.
                speed = Offset.lerp(old.speed, (at - old.at) / dt, 0.8)!;
                break;
              }
            }
          }
          return (at: at, wide: wide, speed: speed);
        }(),
    ];
    _shot = shot;
  }

  /// [i] 번째 얼굴을 [now] 에 그릴 때 더 옮길 만큼 (바로 선 프레임 0~1).
  Offset shiftOf(int i, DateTime now) {
    final shot = _shot;
    if (shot == null || i >= _faces.length) return Offset.zero;
    final (at: _, :wide, :speed) = _faces[i];
    final s = math.min(now.difference(shot).inMicroseconds, most.inMicroseconds) / 1e6;
    if (s <= 0) return Offset.zero;
    // 가만히 있을 때의 떨림은 키우지 않는다: 1초에 얼굴 폭의 15% 아래로 움직이면 거의 그대로 둔다.
    final sure = ((speed.distance / wide - 0.15) / 0.35).clamp(0.0, 1.0);
    return speed * (s * sure * sure * (3 - 2 * sure));
  }

  static double _wideOf(FaceGeometry f) {
    if (f.oval.isEmpty) return 1;
    var (l, r) = (1e9, -1e9);
    for (final p in f.oval) {
      l = math.min(l, p.dx);
      r = math.max(r, p.dx);
    }
    return math.max(r - l, 1e-3);
  }
}
