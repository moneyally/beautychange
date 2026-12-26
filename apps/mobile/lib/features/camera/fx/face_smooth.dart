import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:beautychange/features/editor/live/face_warp.dart';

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

  /// 점을 한 줄로 (표면 점이 있으면 뒤에 잇고, 깊이는 (z, 0) 으로 따로 잇는다).
  static List<Offset> _flatten(FaceGeometry f) {
    final m = f.mesh;
    return [
      for (final p in _parts(f)) ...p,
      if (m != null) ...[
        for (var i = 0; i < m.length; i += 3) Offset(m[i], m[i + 1]),
        for (var i = 2; i < m.length; i += 3) Offset(m[i], 0),
      ],
    ];
  }

  static FaceGeometry _unflatten(FaceGeometry shape, List<Offset> ps) {
    var i = 0;
    List<Offset> take(List<Offset> like) {
      final out = ps.sublist(i, i + like.length);
      i += like.length;
      return out;
    }

    Float32List? surface() {
      final n = (shape.mesh?.length ?? 0) ~/ 3;
      if (n == 0) return null;
      final out = Float32List(n * 3);
      for (var k = 0; k < n; k++) {
        out[k * 3] = ps[i + k].dx;
        out[k * 3 + 1] = ps[i + k].dy;
        out[k * 3 + 2] = ps[i + n + k].dx;
      }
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
      mesh: surface(),
      patch: shape.patch,
    );
  }
}

/// 얼굴 점을 모두 [f] 로 옮긴 것 (찍은 사진의 자르기·거울에 맞출 때).
FaceGeometry mapFace(FaceGeometry g, Offset Function(Offset p) f) {
  List<Offset> m(List<Offset> ps) => [for (final p in ps) f(p)];
  Float32List? surface() {
    final from = g.mesh;
    if (from == null) return null;
    // 깊이는 가로와 같은 자로 잰 것 → 가로가 늘어난 만큼 같이 늘린다.
    final wide = (f(const Offset(1, 0)) - f(Offset.zero)).dx.abs();
    final out = Float32List(from.length);
    for (var i = 0; i < from.length; i += 3) {
      final p = f(Offset(from[i], from[i + 1]));
      out[i] = p.dx;
      out[i + 1] = p.dy;
      out[i + 2] = from[i + 2] * wide;
    }
    return out;
  }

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
    mesh: surface(),
    patch: g.patch?.mapped(f),
  );
}
