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
    this.lips = const [],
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

  /// 입술 테두리 (윗입술 위 선 → 아랫입술 아래 선을 거꾸로, 한 바퀴). 점이 모자라면 비어 있다.
  final List<Offset> lips;

  Offset get mid => (eyeL + eyeR) / 2;
  Offset get u => Offset(math.cos(roll), math.sin(roll));
  Offset get v => Offset(-math.sin(roll), math.cos(roll));

  /// 정수리 짐작 (얼굴 테두리 맨 위는 이마 선이라 머리는 그보다 위) — 귀·머리띠 자리.
  Offset get crown => headTop - v * (0.55 * s);

  /// 눈 밑 (애교살 자리).
  Offset underEye(bool left) => (left ? eyeL : eyeR) + v * (0.36 * s);

  /// 눈두덩 (눈과 눈썹 사이, 섀도 자리).
  Offset eyelid(bool left) => (left ? eyeL : eyeR) - v * (0.16 * s);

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
      // 점 순서는 기기마다 달라도 되게: 윗선은 화면 왼→오, 아랫선은 오→왼으로 늘어 한 바퀴.
      lips: g.upperLip.length >= 2 && g.mouth.length >= 2
          ? [
              ...(all(g.upperLip)..sort((p, q) => along(p, u).compareTo(along(q, u)))),
              ...(all(g.mouth)..sort((p, q) => along(q, u).compareTo(along(p, u)))),
            ]
          : const [],
    );
  }
}

/// 1€ 필터 한 값 (Casiez·Roussel·Vogel 2012, 원저자 BSD 코드 · MediaPipe `one_euro_filter.cc` 와 같은 식).
/// 가만히 있으면 세게 거르고(떨림 없음), 빨리 움직이면 덜 걸러 늦지 않게 따라간다.
/// 속도는 [scale](얼굴 크기)로 나눠서 쓴다 — 멀리 있는 작은 얼굴도 같은 느낌 (MediaPipe 'value_scale = 1/object_scale').
class OneEuro {
  new({this.minCutoff = 0.05, this.beta = 80, this.dCutoff = 1});

  final double minCutoff;
  final double beta;
  final double dCutoff;
  double? _x;
  double _dx = 0;
  Duration? _t;

  static double _alpha(double cutoff, double dt) {
    final tau = 1 / (2 * math.pi * cutoff);
    return 1 / (1 + tau / dt);
  }

  double apply(double value, Duration t, {double scale = 1}) {
    final last = _x;
    final lastT = _t;
    if (last == null || lastT == null || t <= lastT) {
      _x = value;
      _t = t;
      return value;
    }
    final dt = (t - lastT).inMicroseconds / 1e6;
    final dv = (value - last) / scale / dt;
    _dx += _alpha(dCutoff, dt) * (dv - _dx);
    final cutoff = minCutoff + beta * _dx.abs();
    _x = last + _alpha(cutoff, dt) * (value - last);
    _t = t;
    return _x!;
  }
}

/// 두 시각 사이의 얼굴 (0 = [a], 1 = [b]). 얼굴 수나 점 수가 다르면 가까운 쪽을 그대로 — 동영상을 구울 때
/// 얼굴 찾기(1초에 열 번쯤)보다 촘촘한 프레임을 채운다 (ADR 0048).
List<FaceGeometry> lerpFaces(List<FaceGeometry> a, List<FaceGeometry> b, double t) {
  final near = t < 0.5 ? a : b;
  if (a.length != b.length) return near;
  final out = <FaceGeometry>[];
  for (var i = 0; i < a.length; i++) {
    final from = FaceSmoother._flatten(a[i]);
    final to = FaceSmoother._flatten(b[i]);
    // 차례가 바뀌어 다른 사람끼리 짝지어졌으면 가로질러 날아가지 않게.
    final same =
        from.length == to.length &&
        from.isNotEmpty &&
        (FaceGeometry.meanOf(from) - FaceGeometry.meanOf(to)).distance < 0.2;
    if (!same) return near;
    out.add(
      FaceSmoother._unflatten(a[i], [
        for (var k = 0; k < from.length; k++) Offset.lerp(from[k], to[k], t)!,
      ]),
    );
  }
  return out;
}

/// 미리보기 얼굴 점 흔들림 줄이기: 같은 얼굴(가운데가 가까운 것)의 점마다 1€ 필터 (MediaPipe 얼굴·몸 점과 같은 값).
/// 얼굴이 잠깐 안 보이면 [hold] 동안 앞 얼굴을 그대로 둔다 (효과가 깜빡이지 않게).
class FaceSmoother {
  new({this.hold = const Duration(milliseconds: 450)});

  final Duration hold;
  List<FaceGeometry> _last = const [];
  List<List<OneEuro>> _filters = const [];
  Duration? _seenAt;

  List<FaceGeometry> push(List<FaceGeometry> faces, Duration now) {
    if (faces.isEmpty) {
      if (_seenAt != null && now - _seenAt! <= hold) return _last;
      _filters = const [];
      return _last = const [];
    }
    _seenAt = now;
    final out = <FaceGeometry>[];
    final filters = <List<OneEuro>>[];
    for (final f in faces) {
      final i = _match(f);
      final flat = _flatten(f);
      var bank = i == null ? null : _filters[i];
      if (bank == null || bank.length != flat.length * 2) {
        bank = [for (var k = 0; k < flat.length * 2; k++) OneEuro()];
      }
      final scale = _scaleOf(f);
      final smoothed = [
        for (var k = 0; k < flat.length; k++)
          Offset(
            bank[k * 2].apply(flat[k].dx, now, scale: scale),
            bank[k * 2 + 1].apply(flat[k].dy, now, scale: scale),
          ),
      ];
      filters.add(bank);
      out.add(_unflatten(f, smoothed));
    }
    _filters = filters;
    return _last = out;
  }

  /// 앞 얼굴 중 같은 얼굴의 자리 (가운데가 얼굴 폭 절반 안). 없으면 null = 새 얼굴.
  int? _match(FaceGeometry f) {
    if (_last.isEmpty || f.oval.isEmpty) return null;
    final c = FaceGeometry.meanOf(f.oval);
    int? best;
    var bestD = double.infinity;
    for (var i = 0; i < _last.length; i++) {
      if (_last[i].oval.isEmpty) continue;
      final d = (FaceGeometry.meanOf(_last[i].oval) - c).distance;
      if (d < bestD) {
        bestD = d;
        best = i;
      }
    }
    return bestD < 0.15 ? best : null;
  }

  /// 얼굴 크기 = 테두리 상자 가로·세로 평균 (MediaPipe GetObjectScale).
  static double _scaleOf(FaceGeometry f) {
    final ps = f.oval.isEmpty ? [...f.leftEye, ...f.rightEye] : f.oval;
    if (ps.isEmpty) return 1;
    final xs = ps.map((p) => p.dx);
    final ys = ps.map((p) => p.dy);
    final w = xs.reduce(math.max) - xs.reduce(math.min);
    final h = ys.reduce(math.max) - ys.reduce(math.min);
    return math.max(1e-3, (w + h) / 2);
  }

  static List<List<Offset>> _parts(FaceGeometry f) => [
    f.oval, f.leftEye, f.rightEye, f.mouth, f.upperLip, //
    f.leftBrow, f.rightBrow, f.noseBottom, f.leftCheek, f.rightCheek, //
    f.innerUpperLip, f.innerLowerLip, f.leftBrowBottom, f.rightBrowBottom,
  ];

  static List<Offset> _flatten(FaceGeometry f) => [for (final p in _parts(f)) ...p];

  static FaceGeometry _unflatten(FaceGeometry shape, List<Offset> ps) {
    var i = 0;
    List<Offset> take(List<Offset> like) {
      final out = ps.sublist(i, i + like.length);
      i += like.length;
      return out;
    }

    return FaceGeometry(
      oval: take(shape.oval),
      leftEye: take(shape.leftEye),
      rightEye: take(shape.rightEye),
      mouth: take(shape.mouth),
      upperLip: take(shape.upperLip),
      leftBrow: take(shape.leftBrow),
      rightBrow: take(shape.rightBrow),
      noseBottom: take(shape.noseBottom),
      leftCheek: take(shape.leftCheek),
      rightCheek: take(shape.rightCheek),
      innerUpperLip: take(shape.innerUpperLip),
      innerLowerLip: take(shape.innerLowerLip),
      leftBrowBottom: take(shape.leftBrowBottom),
      rightBrowBottom: take(shape.rightBrowBottom),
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
    innerUpperLip: m(g.innerUpperLip),
    innerLowerLip: m(g.innerLowerLip),
    leftBrowBottom: m(g.leftBrowBottom),
    rightBrowBottom: m(g.rightBrowBottom),
  );
}
