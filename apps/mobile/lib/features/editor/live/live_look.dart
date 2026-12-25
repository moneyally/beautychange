import 'dart:isolate';
import 'dart:math' as math;

import 'package:beautychange/features/editor/live/live_color.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:flutter/foundation.dart';

/// 이 사진 색감 따라하기 (ADR 0054): 사진 한 장에서 '입혀진 색감'만 재서 다른 사진에 입힌다.
///
/// 물건 색을 옮기지 않는다. 흔한 방식(평균·분산 맞추기)은 장미 사진을 따라 하면 얼굴이 시커메지고 입술이 보라색이 된다
/// (실험 docs/research/natural_five_2026-12-25.md ③). 회색에 가까운 화소가 어느 쪽으로 물들었는지와 밝기 모양만 재고,
/// 바뀌는 폭에 상한을 두고, 살은 절반만 바꾼다.
///
/// 편집 기록에는 사진이 아니라 잰 숫자만 남는다: 필터 자리(`filter.lut`)의 id 가 `look:<숫자 17개>`.
/// 입힐 사진은 그릴 때 잰다([LutCache]) — 여러 장 보정·콜라주·내 보정에 그대로 넣어도 사진마다 맞춰진다.
@immutable
class ColorLook {
  const new(this.light, this.tint, this.chroma);

  /// 밝기 분포 [_at] 자리의 값 (OkLab L).
  final List<double> light;

  /// 어두운·중간·밝은 데가 물든 방향 (OkLab a·b)과 그 값을 믿는 정도 0~1.
  final List<({double a, double b, double sure})> tint;

  /// 색 진하기의 가운데 값. 흑백 사진이면 0 ([mono]).
  final double chroma;

  /// 흑백 사진: 따라 하면 흑백이 된다.
  bool get mono => chroma == 0;

  static const _at = [0.01, 0.1, 0.25, 0.5, 0.75, 0.9, 0.99];
  static const _bands = [(0.0, 0.42), (0.30, 0.72), (0.60, 1.01)];

  /// 입힐 사진을 못 쟀을 때 쓰는 평범한 사진.
  static const plain = ColorLook(
    [0.08, 0.24, 0.42, 0.60, 0.77, 0.89, 0.97],
    [(a: 0, b: 0, sure: 1), (a: 0, b: 0, sure: 1), (a: 0, b: 0, sure: 1)],
    0.05,
  );

  /// 바로 세운 사진 픽셀에서 재기. 너무 작거나 거의 한 가지 밝기면 null (따라 할 게 없다).
  static ColorLook? measure(Uint8List rgba, int w, int h) {
    final n = w * h;
    if (n < 400 || rgba.length < n * 4) return null;
    final step = math.max(1, n ~/ 24000);
    final px = <({double l, double a, double b, double c})>[];
    for (var i = 0; i < n; i += step) {
      final k = i * 4;
      final v = srgbToOkLch((r: rgba[k] / 255, g: rgba[k + 1] / 255, b: rgba[k + 2] / 255));
      final hr = v.h * math.pi / 180;
      px.add((l: v.l, a: v.c * math.cos(hr), b: v.c * math.sin(hr), c: v.c));
    }
    final ls = [for (final p in px) p.l]..sort();
    final light = [for (final q in _at) ls[((ls.length - 1) * q).round()]];
    if (light.last - light.first < 0.08) return null;
    final cs = [for (final p in px) p.c]..sort();
    return ColorLook(light, [
      for (final (lo, hi) in _bands)
        _tintIn([
          for (final p in px)
            if (p.l >= lo && p.l < hi) p,
        ]),
    ], cs[(cs.length * 0.98).floor()] < _colorless ? 0 : math.max(0.001, cs[cs.length ~/ 2]));
  }

  /// 회색에 가장 가까운 40% 가 물든 쪽. 제각각이거나 너무 진하면(= 물건 색) 덜 믿는다.
  static ({double a, double b, double sure}) _tintIn(
    List<({double l, double a, double b, double c})> px,
  ) {
    if (px.length < 120) return (a: 0, b: 0, sure: 0);
    final near = ([...px]..sort((x, y) => x.c.compareTo(y.c))).sublist(0, (px.length * 0.4).ceil());
    double mid(Iterable<double> v) => ([...v]..sort())[v.length ~/ 2];
    final a = mid(near.map((p) => p.a));
    final b = mid(near.map((p) => p.b));
    final spread = mid(near.map((p) => _len(p.a - a, p.b - b)));
    final sure =
        ((0.06 - spread) / 0.03).clamp(0.0, 1.0) * ((0.11 - _len(a, b)) / 0.04).clamp(0.45, 1.0);
    return (a: a, b: b, sure: sure);
  }

  // ── 글자로 (편집 기록에 넣는 꼴) ──

  static const prefix = 'look:';

  static bool isLook(String? filterId) => filterId?.startsWith(prefix) ?? false;

  String get id => '$prefix$code';

  /// 필터 id → 색감. 색감이 아니거나 깨진 글자면 null.
  static ColorLook? parse(String? id) => isLook(id) ? _decode(id!.substring(prefix.length)) : null;

  /// 숫자 17개를 1/1000 단위 정수로.
  String get code => [
    ...light,
    for (final t in tint) ...[t.a, t.b, t.sure],
    chroma,
  ].map((v) => (v * 1000).round().toString()).join('.');

  static ColorLook? _decode(String s) {
    final v = [for (final x in s.split('.')) int.tryParse(x)];
    if (v.length != 17 || v.contains(null)) return null;
    double at(int i, double lo, double hi) => (v[i]! / 1000).clamp(lo, hi);
    return ColorLook(
      [for (var i = 0; i < 7; i++) at(i, 0, 1)],
      [
        for (var i = 7; i < 16; i += 3)
          (a: at(i, -0.4, 0.4), b: at(i + 1, -0.4, 0.4), sure: at(i + 2, 0, 1)),
      ],
      at(16, 0, 0.4),
    );
  }

  @override
  bool operator ==(Object other) => other is ColorLook && other.code == code;

  @override
  int get hashCode => code.hashCode;
}

/// 가장 진한 데까지 이보다 옅으면 흑백 사진 (흑백 JPEG 는 0.00x, 눈에 보이는 색은 0.02 위).
const _colorless = 0.008;

double _len(double a, double b) => math.sqrt(a * a + b * b);

/// 밝기 곡선의 기울기 폭: 너무 눕으면 뿌옇고, 너무 서면 민무늬 벽·볼에 얼룩이 진다.
const _flat = 0.72;
const _steep = 1.35;

/// 물들이는 양의 상한 (OkLab a·b).
const _tintMost = 0.055;

/// 살에 덜 물들이는 정도.
const _spare = 0.45;

/// 밝기 곡선: 검정·어두운 데·가운데·밝은 데·흰색 다섯 자리만 옮기고 매끈하게 잇는다.
///
/// 분포를 촘촘히 맞추면(히스토그램 맞추기) 밝기가 몰린 벽·피부에서 곡선이 들쭉날쭉해져 얼룩이 진다 (눈 확인 2026-12-25).
double Function(double) _toneCurve(ColorLook look, ColorLook photo) {
  double gap(int i) => look.light[i] - photo.light[i];
  final mid = (gap(3) * 0.45).clamp(-0.05, 0.08);
  // 대비 = 밝은 데와 어두운 데의 사이.
  final wide = (look.light[5] - look.light[1]) - (photo.light[5] - photo.light[1]);
  final spread = (wide * 0.3).clamp(-0.05, 0.06);
  const xs = [0.0, 0.25, 0.55, 0.82, 1.0];
  final ys = [
    // 검정이 뜬 사진(필름)은 검정을 조금 띄운다.
    (gap(0) * 0.6).clamp(0.0, 0.07),
    0.25 + mid * 0.8 - spread,
    0.55 + mid,
    0.82 + mid * 0.6 + spread * 0.7,
    1 + (gap(6) * 0.5).clamp(-0.05, 0.0),
  ];
  for (var i = 1; i < xs.length; i++) {
    final dx = xs[i] - xs[i - 1];
    ys[i] = ys[i].clamp(ys[i - 1] + dx * _flat, math.min(1, ys[i - 1] + dx * _steep));
  }
  // 꺾이지 않게 잇기 (단조 3차 곡선, Fritsch–Carlson).
  final d = [for (var i = 0; i < xs.length - 1; i++) (ys[i + 1] - ys[i]) / (xs[i + 1] - xs[i])];
  final m = [
    d.first,
    for (var i = 1; i < d.length; i++) 2 * d[i - 1] * d[i] / math.max(d[i - 1] + d[i], 1e-6),
    d.last,
  ];
  return (l) {
    var i = 0;
    while (i < d.length - 1 && l > xs[i + 1]) {
      i++;
    }
    final h = xs[i + 1] - xs[i];
    final t = ((l - xs[i]) / h).clamp(0.0, 1.0);
    final t2 = t * t;
    final t3 = t2 * t;
    return (ys[i] * (2 * t3 - 3 * t2 + 1) +
            h * m[i] * (t3 - 2 * t2 + t) +
            ys[i + 1] * (3 * t2 - 2 * t3) +
            h * m[i + 1] * (t3 - t2))
        .clamp(0.0, 1.0);
  };
}

/// 살색다움 0~1. 벽·옷과의 경계가 딱 잘리지 않게 넓게 풀어 둔다 (잘리면 그 자리에 얼룩이 진다).
double _skinLike(double l, double c, double h) {
  final hue = 1 - smoothstep(18, 55, hueDelta(48, h).abs());
  return hue *
      smoothstep(0.015, 0.07, c) *
      (1 - smoothstep(0.15, 0.24, c)) *
      smoothstep(0.25, 0.5, l);
}

/// [look] 을 [photo] 에 입히는 색 표.
LutTable lookTable(ColorLook look, ColorLook photo, {int size = 33}) {
  final toned = _toneCurve(look, photo);
  final shift = [
    for (var i = 0; i < 3; i++)
      () {
        if (look.mono) return (a: 0.0, b: 0.0); // 색을 다 뺀 자리에 물들이지 않는다
        // 이미 같은 쪽으로 물든 사진이면 그만큼 덜 물들인다.
        final a = (look.tint[i].a - photo.tint[i].a * 0.5) * look.tint[i].sure;
        final b = (look.tint[i].b - photo.tint[i].b * 0.5) * look.tint[i].sure;
        final k = math.min(1, _tintMost / math.max(_len(a, b), 1e-6));
        return (a: a * k, b: b * k);
      }(),
  ];
  final rich = look.mono
      ? 0.0
      : ((look.chroma + 0.02) / (photo.chroma + 0.02)).clamp(0.7, 1.25);
  final data = Float32List(size * size * size * 3);
  final n = size - 1;
  for (var bi = 0; bi < size; bi++) {
    for (var gi = 0; gi < size; gi++) {
      for (var ri = 0; ri < size; ri++) {
        final c = (r: ri / n, g: gi / n, b: bi / n);
        final v = srgbToOkLch(c);
        final hr = v.h * math.pi / 180;
        final a = v.c * math.cos(hr);
        final b = v.c * math.sin(hr);
        final l = v.l;
        // 어두운·중간·밝은 데의 물듦을 부드럽게 잇는다.
        final w0 = ((0.5 - l) / 0.25).clamp(0.0, 1.0);
        final w1 = (1 - (l - 0.52).abs() / 0.3).clamp(0.0, 1.0);
        final w2 = ((l - 0.55) / 0.25).clamp(0.0, 1.0);
        final sum = w0 + w1 + w2;
        // 완전한 검정·흰색은 물들지 않게 끝에서 줄인다.
        final ends = smoothstep(0, 0.12, l) * (1 - smoothstep(0.96, 1, l) * 0.7);
        final sa = (shift[0].a * w0 + shift[1].a * w1 + shift[2].a * w2) / sum * ends;
        final sb = (shift[0].b * w0 + shift[1].b * w1 + shift[2].b * w2) / sum * ends;
        // 살은 색감을 절반쯤만 받는다. 밝기는 모두 같은 곡선 (자리마다 다르면 얼룩이 진다).
        final skin = look.mono ? 0.0 : _skinLike(l, v.c, v.h);
        final kc = 1 + (rich - 1) * (1 - 0.6 * skin);
        final ks = 1 - _spare * skin;
        final out = _inGamut(toned(l), a * kc + sa * ks, b * kc + sb * ks);
        final i = ((bi * size + gi) * size + ri) * 3;
        data[i] = out.r;
        data[i + 1] = out.g;
        data[i + 2] = out.b;
      }
    }
  }
  return LutTable(size, data);
}

/// 화면이 못 내는 색이면 밝기·색상은 두고 진하기만 줄인다.
Rgb _inGamut(double l, double a, double b) {
  final h = math.atan2(b, a) * 180 / math.pi;
  var c = _len(a, b);
  for (var i = 0; i < 12; i++) {
    final back = srgbToOkLch(okLchToSrgb((l: l, c: c, h: h)));
    if (c < 1e-4 || ((back.c - c).abs() < 0.004 && (back.l - l).abs() < 0.004)) break;
    c *= 0.88;
  }
  return okLchToSrgb((l: l, c: c, h: h));
}

/// 표 만들기는 휴대폰에서 0.1초 남짓이라 따로 도는 자리에서.
Future<LutTable> lookTableInIsolate(ColorLook look, ColorLook photo) =>
    Isolate.run(() => lookTable(look, photo));

/// 사진 파일에서 색감 재기 (작게 풀어 한 번). 못 풀면 null.
Future<ColorLook?> lookOfPhoto(String path) async {
  try {
    final image = await decodePhoto(path, maxLongEdge: 200);
    try {
      final data = await image.toByteData();
      if (data == null) return null;
      return ColorLook.measure(data.buffer.asUint8List(), image.width, image.height);
    } finally {
      image.dispose();
    }
  } on Object {
    return null;
  }
}
