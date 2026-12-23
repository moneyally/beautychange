import 'dart:math' as math;
import 'dart:ui';

import 'package:beautychange/features/editor/live/face_warp.dart';

/// 얼굴 효과를 붙일 자리 (그림 픽셀 좌표). ML Kit 윤곽(0~1, 바로 선 그림)에서 계산한다.
///
/// 기준 길이 [s] = 두 눈 사이(눈 가운데끼리). 부품은 [u](화면에서 얼굴의 오른쪽)·[v](아래) 축으로 놓는다 —
/// 고개를 기울이면 부품도 같이 기운다. 눈·볼 '왼쪽/오른쪽'은 화면에서의 왼쪽/오른쪽이다(ML Kit 의 사람 기준 이름과 달리).
class FacePose {
  const new({
    required this.eyeL,
    required this.eyeR,
    required this.s,
    required this.roll,
    required this.headTop,
    required this.forehead,
    required this.noseTip,
    required this.mouth,
    required this.cheekL,
    required this.cheekR,
    required this.sideL,
    required this.sideR,
    required this.faceWidth,
  });

  final Offset eyeL;
  final Offset eyeR;

  /// 두 눈 사이 길이 (픽셀).
  final double s;

  /// 기울기 (라디안, 화면 기준 시계 방향 +).
  final double roll;

  /// 머리 위 (얼굴 테두리에서 가장 위 점).
  final Offset headTop;
  final Offset forehead;
  final Offset noseTip;
  final Offset mouth;
  final Offset cheekL;
  final Offset cheekR;

  /// 고개를 돌린 정도: 정면이면 둘 다 1, 왼쪽(화면)으로 돌리면 왼쪽이 작아진다 (0.35~1.25).
  final double sideL;
  final double sideR;
  final double faceWidth;

  Offset get mid => (eyeL + eyeR) / 2;
  Offset get u => Offset(math.cos(roll), math.sin(roll));
  Offset get v => Offset(-math.sin(roll), math.cos(roll));

  /// 정수리 짐작 (얼굴 테두리 맨 위는 이마 선이라 머리는 그보다 위) — 귀·머리띠 자리.
  Offset get crown => headTop - v * (0.55 * s);

  /// 눈 밑 (애교살 자리).
  Offset underEye(bool left) => (left ? eyeL : eyeR) + v * (0.36 * s);

  /// [geometry](0~1) 를 [size] 그림 위 자세로. 눈이 없으면 null.
  static FacePose? of(FaceGeometry g, Size size) {
    if (g.leftEye.length < 3 || g.rightEye.length < 3) return null;
    Offset px(Offset p) => Offset(p.dx * size.width, p.dy * size.height);
    List<Offset> all(List<Offset> ps) => [for (final p in ps) px(p)];
    var a = px(FaceGeometry.meanOf(g.leftEye));
    var b = px(FaceGeometry.meanOf(g.rightEye));
    if (a.dx > b.dx) (a, b) = (b, a);
    final d = b - a;
    final s = d.distance;
    if (s < 2) return null;
    final roll = math.atan2(d.dy, d.dx);
    final u = Offset(math.cos(roll), math.sin(roll));
    final v = Offset(-math.sin(roll), math.cos(roll));
    final mid = (a + b) / 2;
    double along(Offset p, Offset axis) => (p - mid).dx * axis.dx + (p - mid).dy * axis.dy;

    final oval = all(g.oval);
    // 얼굴 테두리: 가장 위(−v 방향) 점이 머리 위, u 로 가장 먼 두 점이 얼굴 폭.
    var headTop = mid - v * (1.25 * s);
    var minU = -1.0 * s;
    var maxU = 1.0 * s;
    if (oval.length >= 8) {
      headTop = oval.reduce((p, q) => along(p, v) <= along(q, v) ? p : q);
      minU = oval.map((p) => along(p, u)).reduce(math.min);
      maxU = oval.map((p) => along(p, u)).reduce(math.max);
    }
    final faceWidth = maxU - minU;
    final half = faceWidth / 2;
    final sideL = (-minU / half).clamp(0.35, 1.25);
    final sideR = (maxU / half).clamp(0.35, 1.25);

    final brows = [...all(g.leftBrow), ...all(g.rightBrow)];
    final browMid = brows.isEmpty ? mid - v * (0.35 * s) : FaceGeometry.meanOf(brows);
    final forehead = browMid - v * (0.45 * s);

    final noseBottom = all(g.noseBottom);
    final noseTip = noseBottom.isEmpty
        ? mid + v * (0.8 * s)
        : FaceGeometry.meanOf(noseBottom) - v * (0.12 * s);

    final lips = [...all(g.upperLip), ...all(g.mouth)];
    final mouth = lips.isEmpty ? mid + v * (1.35 * s) : FaceGeometry.meanOf(lips);

    // 볼 점(ML Kit 볼 윤곽은 점 하나)이 있으면 그것, 없으면 눈 아래 바깥쪽으로 짐작.
    final cheeks = [...all(g.leftCheek), ...all(g.rightCheek)];
    Offset guess(Offset eye, double dir) => eye + v * (0.75 * s) + u * (dir * 0.12 * s);
    var cl = guess(a, -1);
    var cr = guess(b, 1);
    if (cheeks.length >= 2) {
      final sorted = [...cheeks]..sort((p, q) => along(p, u).compareTo(along(q, u)));
      cl = sorted.first;
      cr = sorted.last;
    }
    return FacePose(
      eyeL: a,
      eyeR: b,
      s: s,
      roll: roll,
      headTop: headTop,
      forehead: forehead,
      noseTip: noseTip,
      mouth: mouth,
      cheekL: cl,
      cheekR: cr,
      sideL: sideL,
      sideR: sideR,
      faceWidth: faceWidth,
    );
  }
}

/// 미리보기 얼굴 점 흔들림 줄이기: 같은 얼굴(가운데가 가까운 것)의 점을 [keep] 만큼 앞 값 쪽으로 섞는다.
/// 얼굴이 잠깐 안 보이면 [hold] 동안 앞 얼굴을 그대로 둔다 (효과가 깜빡이지 않게).
class FaceSmoother {
  new({this.keep = 0.45, this.hold = const Duration(milliseconds: 450)});

  final double keep;
  final Duration hold;
  List<FaceGeometry> _last = const [];
  Duration? _seenAt;

  List<FaceGeometry> push(List<FaceGeometry> faces, Duration now) {
    if (faces.isEmpty) {
      if (_seenAt != null && now - _seenAt! <= hold) return _last;
      return _last = const [];
    }
    _seenAt = now;
    return _last = [for (final f in faces) _blend(_match(f), f)];
  }

  FaceGeometry? _match(FaceGeometry f) {
    if (_last.isEmpty || f.oval.isEmpty) return null;
    final c = FaceGeometry.meanOf(f.oval);
    FaceGeometry? best;
    var bestD = double.infinity;
    for (final p in _last) {
      if (p.oval.isEmpty) continue;
      final d = (FaceGeometry.meanOf(p.oval) - c).distance;
      if (d < bestD) {
        bestD = d;
        best = p;
      }
    }
    // 얼굴 폭의 절반 넘게 움직였으면 다른 얼굴로 본다 (섞지 않는다).
    return bestD < 0.15 ? best : null;
  }

  FaceGeometry _blend(FaceGeometry? old, FaceGeometry f) {
    if (old == null) return f;
    List<Offset> mix(List<Offset> o, List<Offset> n) => o.length != n.length
        ? n
        : [for (var i = 0; i < n.length; i++) Offset.lerp(n[i], o[i], keep)!];
    return FaceGeometry(
      oval: mix(old.oval, f.oval),
      leftEye: mix(old.leftEye, f.leftEye),
      rightEye: mix(old.rightEye, f.rightEye),
      mouth: mix(old.mouth, f.mouth),
      upperLip: mix(old.upperLip, f.upperLip),
      leftBrow: mix(old.leftBrow, f.leftBrow),
      rightBrow: mix(old.rightBrow, f.rightBrow),
      noseBottom: mix(old.noseBottom, f.noseBottom),
      leftCheek: mix(old.leftCheek, f.leftCheek),
      rightCheek: mix(old.rightCheek, f.rightCheek),
    );
  }
}

/// 얼굴 점을 모두 [f] 로 옮긴 것 (찍은 사진의 자르기·거울에 맞출 때).
FaceGeometry mapFace(FaceGeometry g, Offset Function(Offset p) f) {
  List<Offset> m(List<Offset> ps) => [for (final p in ps) f(p)];
  return FaceGeometry(
    oval: m(g.oval),
    leftEye: m(g.leftEye),
    rightEye: m(g.rightEye),
    mouth: m(g.mouth),
    upperLip: m(g.upperLip),
    leftBrow: m(g.leftBrow),
    rightBrow: m(g.rightBrow),
    noseBottom: m(g.noseBottom),
    leftCheek: m(g.leftCheek),
    rightCheek: m(g.rightCheek),
  );
}
