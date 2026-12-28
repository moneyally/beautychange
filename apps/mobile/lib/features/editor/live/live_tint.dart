import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beautychange/features/editor/live/live_color.dart';
import 'package:beautychange/features/editor/live/live_math.dart' show LutTable;
import 'package:flutter/foundation.dart' show immutable;

/// 머리 염색(hair.color)과 얼굴·목 톤 맞추기(skin.neck) — ADR 0056.
///
/// 둘 다 같은 길이다: 사진을 한 번 재서 색 표(LUT)를 만들고, 부위 지도가 있는 데만 그 색으로 바꾼 **겹**을 한 장
/// 구워 둔다. 세기 막대는 겹을 얼마나 진하게 얹나만 바꾸므로 끄는 동안 다시 굽지 않는다 (발열).
/// 자리: 원본 바로 다음, 잡티·얼굴형·필터보다 앞 — 머리카락도 필터 색을 같이 받는다.
const hairTool = 'hair.color';
const neckTool = 'skin.neck';
const Set<String> partTools = {hairTool, neckTool};

/// 부위일 가능성 지도 (0~255, 사진 전체에 대한 것이고 사진보다 작아도 된다).
@immutable
class PartMap {
  const new(this.width, this.height, this.values);

  final int width;
  final int height;
  final Uint8List values;

  PartMap cropped(ui.Rect crop) {
    final l = (crop.left * width).round().clamp(0, width - 1);
    final t = (crop.top * height).round().clamp(0, height - 1);
    final w = (crop.width * width).round().clamp(1, width - l);
    final h = (crop.height * height).round().clamp(1, height - t);
    final out = Uint8List(w * h);
    for (var y = 0; y < h; y++) {
      out.setRange(y * w, (y + 1) * w, values, (t + y) * width + l);
    }
    return PartMap(w, h, out);
  }
}

/// 얼굴에서 머리카락이 아닌 자리를 짐작할 점 (0~1).
typedef FaceSpots = ({double width, ui.Offset leftEye, ui.Offset rightEye});

/// 천천히 바뀌는 색 (사진보다 훨씬 작은 칸). [spanX]×[spanY] 칸이 사진 전체다.
@immutable
class ColorField {
  const new(this.width, this.height, this.spanX, this.spanY, this.rgb);

  final int width;
  final int height;
  final double spanX;
  final double spanY;

  /// 칸마다 r·g·b (0~1).
  final Float32List rgb;

  /// 사진의 [u]·[v] (0~1) 자리 색.
  void sample(double u, double v, Float32List out) {
    final x = (u * spanX - 0.5).clamp(0.0, width - 1.0);
    final y = (v * spanY - 0.5).clamp(0.0, height - 1.0);
    final (x0, y0) = (x.floor(), y.floor());
    final (x1, y1) = (math.min(x0 + 1, width - 1), math.min(y0 + 1, height - 1));
    final (fx, fy) = (x - x0, y - y0);
    for (var k = 0; k < 3; k++) {
      double c(int px, int py) => rgb[(py * width + px) * 3 + k];
      out[k] =
          (c(x0, y0) * (1 - fx) + c(x1, y0) * fx) * (1 - fy) +
          (c(x0, y1) * (1 - fx) + c(x1, y1) * fx) * fy;
    }
  }
}

/// 머리카락 지도 (hair_matte.dart 가 만든다). 사진 전체에 대한 것이고 사진보다 작아도 된다.
@immutable
class HairMap {
  const new(
    this.width,
    this.height, {
    required this.alpha,
    required this.solid,
    required this.own,
    required this.around,
    this.view = const ui.Rect.fromLTRB(0, 0, 1, 1),
  });

  final int width;
  final int height;

  /// 칸마다 물들일 만큼 (머리카락이 섞인 비율).
  final Uint8List alpha;

  /// 머리카락 한가운데인 만큼 — 여기는 결 하나하나를 그대로 물들인다.
  final Uint8List solid;

  /// 가까운 머리색과, 가까운 살(배경)색.
  final ColorField own;
  final ColorField around;

  /// 그릴 그림이 사진의 어디인가.
  final ui.Rect view;

  HairMap cropped(ui.Rect r) => HairMap(
    width,
    height,
    alpha: alpha,
    solid: solid,
    own: own,
    around: around,
    view: ui.Rect.fromLTWH(
      view.left + r.left * view.width,
      view.top + r.top * view.height,
      r.width * view.width,
      r.height * view.height,
    ),
  );
}

/// 사진 한 장에서 잰 것. 없는 것은 null — 그 도구는 이 사진에서 숨는다.
@immutable
class FaceParts {
  const new({this.hair, this.hairLight = 0.3, this.neck, this.match, this.clothes});

  final HairMap? hair;

  /// 머리카락의 가운데 밝기 (OkLab L).
  final double hairLight;
  final PartMap? neck;
  final NeckMatch? match;

  /// 옷 (부분 보정, ADR 0079). 사진에서 [leastRegion] 이 안 되면 null.
  final PartMap? clothes;

  /// 사진의 [crop] (0~1) 만 자른 그림에 맞는 것 (고르기 카드).
  FaceParts cropped(ui.Rect crop) => FaceParts(
    hair: hair?.cropped(crop),
    hairLight: hairLight,
    neck: neck?.cropped(crop),
    match: match,
    clothes: clothes?.cropped(crop),
  );

  bool has(String key) => (key == neckTool ? neck : hair) != null;

  /// 겹 하나의 색 표. 이 사진엔 할 게 없으면 null.
  LutTable? tableOf(String key) {
    if (key == neckTool) return match == null ? null : neckTable(match!);
    final shade = hairShades[key];
    return shade == null ? null : hairTable(shade, hairLight);
  }
}

/// 얹을 겹 하나: key = 염색 색 이름 또는 [neckTool], amount 0~1.
typedef Tint = ({String key, double amount});

/// 염색 색: 얼마나 밝히나(OkLab L)와 색(a·b). 이름과 차례의 원본은 ssot/tools.yaml hair.color.
typedef HairShade = ({double lift, double a, double b});

const Map<String, HairShade> hairShades = {
  'hair_choco': (lift: 0.02, a: 0.026, b: 0.034),
  'hair_ash_brown': (lift: 0.10, a: 0.010, b: 0.032),
  'hair_milk_tea': (lift: 0.25, a: 0.024, b: 0.050),
  'hair_coral_brown': (lift: 0.12, a: 0.055, b: 0.050),
  'hair_red_wine': (lift: 0.03, a: 0.085, b: 0.022),
  'hair_rose_pink': (lift: 0.22, a: 0.085, b: 0.012),
  'hair_lavender': (lift: 0.20, a: 0.035, b: -0.045),
  'hair_ash_gray': (lift: 0.18, a: 0, b: -0.010),
  'hair_blue_black': (lift: 0, a: -0.008, b: -0.036),
  'hair_ash_khaki': (lift: 0.10, a: -0.007, b: 0.032),
};

/// 염색한 색. 밝기의 결(그늘·윤기)은 남긴다: 그늘은 몇 배로, 윤기는 조금만 밝혀서 쇠처럼 번쩍이지 않게.
LutTable hairTable(HairShade shade, double light) {
  final up = math.max(0, math.min(shade.lift, 0.70 - light)).toDouble();
  final gain = (light + up) / math.max(light, 0.10);
  final mid = light * gain;
  return _table((l, a, b) {
    // 새까만 데도 조금은 물든다 (까만 구멍처럼 남지 않게).
    var nl = l < light
        ? l * gain + up * 0.06 * (1 - l / light)
        : mid + (l - light) * (1 + (gain - 1) * 0.22);
    const knee = 0.74;
    const top = 0.90;
    if (nl > knee) nl = knee + (top - knee) * _tanh((nl - knee) / (top - knee));
    // 아주 어두운 데와 빛난 데는 색이 옅다.
    var s = (nl / (mid + 1e-6)).clamp(0.0, 1.3);
    if (s > 1) s = math.max(0.45, 1 - (s - 1) * 1.1);
    return (l: nl, a: a * _keepOwn + shade.a * s, b: b * _keepOwn + shade.b * s);
  });
}

/// 원래 머리색이 남는 만큼 (다 갈면 플라스틱 가발 같다).
const _keepOwn = 0.18;

double _tanh(double x) {
  final e = math.exp(2 * x);
  return (e - 1) / (e + 1);
}

/// 얼굴 살색 [face] 에 목·몸 살색 [body] 를 맞추는 양.
@immutable
class NeckMatch {
  const new(this.face, this.body);

  final Lab face;
  final Lab body;

  /// 밝기와 색을 얼마나 옮기나: 차이의 일부만, 상한 안에서.
  double get dl => ((face.l - body.l) * 0.65).clamp(-0.05, 0.07);
  (double, double) get dc {
    final (x, y) = ((face.a - body.a) * 0.75, (face.b - body.b) * 0.75);
    final k = math.min(1, 0.03 / math.max(_len(x, y), 1e-6));
    return (x * k, y * k);
  }

  /// 이미 맞아 있으면 할 게 없다.
  bool get useful => dl.abs() > 0.012 || _len(dc.$1, dc.$2) > 0.005;
}

typedef Lab = ({double l, double a, double b});

/// 얼굴 살색과 색 방향이 같은 만큼 0~1 — 목도리·옷·머리카락은 빠진다.
double skinGate(Lab c, Lab face) {
  final own = _len(face.a, face.b);
  final chroma = _len(c.a, c.b);
  var turn = (math.atan2(c.b, c.a) - math.atan2(face.b, face.a)).abs();
  if (turn > math.pi) turn = 2 * math.pi - turn;
  return ((chroma / math.max(own, 1e-6) - 0.28) / 0.27).clamp(0.0, 1.0) *
      ((62 - turn * 180 / math.pi) / 22).clamp(0.0, 1.0);
}

/// 밝기는 더하지 않고 곱한다 → 턱 밑 그늘이 그늘로 남는다. 이미 얼굴만큼 밝은 데는 더 안 밝힌다.
LutTable neckTable(NeckMatch m) {
  final gain = (m.body.l + m.dl) / m.body.l;
  final (da, db) = m.dc;
  return _table((l, a, b) {
    final g = skinGate((l: l, a: a, b: b), m.face);
    if (g <= 0) return (l: l, a: a, b: b);
    final room =
        (gain > 1 ? ((0.97 - l) / 0.12).clamp(0.0, 1.0) : 1.0) *
        (gain > 1 ? ((m.face.l + 0.02 - l) / 0.08).clamp(0.0, 1.0) : 1.0);
    final shade = (l / m.body.l).clamp(0.35, 1.1) * ((m.face.l + 0.06 - l) / 0.1).clamp(0.25, 1.0);
    return (l: l * (1 + (gain - 1) * room * g), a: a + da * shade * g, b: b + db * shade * g);
  });
}

double _len(double a, double b) => math.sqrt(a * a + b * b);

Lab labOf(double r, double g, double b) {
  final c = srgbToOkLch((r: r, g: g, b: b));
  final h = c.h * math.pi / 180;
  return (l: c.l, a: c.c * math.cos(h), b: c.c * math.sin(h));
}

LutTable _table(Lab Function(double l, double a, double b) f, {int size = 33}) {
  final data = Float32List(size * size * size * 3);
  final n = size - 1;
  var i = 0;
  for (var bi = 0; bi < size; bi++) {
    for (var gi = 0; gi < size; gi++) {
      for (var ri = 0; ri < size; ri++) {
        final o = labOf(ri / n, gi / n, bi / n);
        final v = f(o.l, o.a, o.b);
        final c = okLabInGamut(v.l.clamp(0.0, 1.0), v.a, v.b);
        data[i++] = c.r;
        data[i++] = c.g;
        data[i++] = c.b;
      }
    }
  }
  return LutTable(size, data);
}

/// [rgba] 를 [table] 색으로 바꾸고 [map] 만큼만 보이는 겹 (알파를 곱한 색). [filter] 를 주면 그 위에 필터까지.
Uint8List tintPixels(
  Uint8List rgba,
  int w,
  int h,
  LutTable table,
  PartMap map, {
  LutTable? filter,
}) {
  final out = Uint8List(w * h * 4);
  final c = Float32List(3);
  final v = map.values;
  final (mw, mh) = (map.width, map.height);
  for (var y = 0; y < h; y++) {
    final my = ((y + 0.5) * mh / h - 0.5).clamp(0.0, mh - 1.0);
    final y0 = my.floor();
    final y1 = math.min(y0 + 1, mh - 1);
    final fy = my - y0;
    for (var x = 0; x < w; x++) {
      final mx = ((x + 0.5) * mw / w - 0.5).clamp(0.0, mw - 1.0);
      final x0 = mx.floor();
      final x1 = math.min(x0 + 1, mw - 1);
      final fx = mx - x0;
      final a =
          (v[y0 * mw + x0] * (1 - fx) + v[y0 * mw + x1] * fx) * (1 - fy) +
          (v[y1 * mw + x0] * (1 - fx) + v[y1 * mw + x1] * fx) * fy;
      if (a < 1) continue;
      final i = (y * w + x) * 4;
      table.sampleInto(rgba[i] / 255, rgba[i + 1] / 255, rgba[i + 2] / 255, c);
      filter?.sampleInto(c[0], c[1], c[2], c);
      out[i] = (c[0].clamp(0.0, 1.0) * a).round();
      out[i + 1] = (c[1].clamp(0.0, 1.0) * a).round();
      out[i + 2] = (c[2].clamp(0.0, 1.0) * a).round();
      out[i + 3] = a.round();
    }
  }
  return out;
}

/// 머리를 [table] 색으로 물들인 겹 (알파를 곱한 색).
///
/// 한가운데는 결 그대로, 앞머리·옆머리처럼 살이 비치는 칸은 **머리 몫만** 새 색으로 바꾼다:
/// 새 색 = 지금 색 + α·(물든 머리색 − 머리색). 그래서 사이로 비치는 살은 살색 그대로다.
Uint8List dyePixels(Uint8List rgba, int w, int h, LutTable table, HairMap map, {LutTable? filter}) {
  final out = Uint8List(w * h * 4);
  final (full, own, dyed, skin, now, base) = (
    Float32List(3),
    Float32List(3),
    Float32List(3),
    Float32List(3),
    Float32List(3),
    Float32List(3),
  );
  final (mw, mh, view) = (map.width, map.height, map.view);
  for (var y = 0; y < h; y++) {
    final v = view.top + (y + 0.5) / h * view.height;
    final my = (v * mh - 0.5).clamp(0.0, mh - 1.0);
    final y0 = my.floor();
    final y1 = math.min(y0 + 1, mh - 1);
    final fy = my - y0;
    for (var x = 0; x < w; x++) {
      final u = view.left + (x + 0.5) / w * view.width;
      final mx = (u * mw - 0.5).clamp(0.0, mw - 1.0);
      final x0 = mx.floor();
      final x1 = math.min(x0 + 1, mw - 1);
      final fx = mx - x0;
      final (p, q0, r, t) = (y0 * mw + x0, y0 * mw + x1, y1 * mw + x0, y1 * mw + x1);
      final (wq, wr, wt) = (fx * (1 - fy), (1 - fx) * fy, fx * fy);
      final wp = 1 - wq - wr - wt;
      double of(Uint8List m) => (m[p] * wp + m[q0] * wq + m[r] * wr + m[t] * wt) / 255;
      final a = of(map.alpha);
      if (a < 0.004) continue;
      final i = (y * w + x) * 4;
      for (var k = 0; k < 3; k++) {
        base[k] = rgba[i + k] / 255;
      }
      table.sampleInto(base[0], base[1], base[2], full);
      final deep = of(map.solid);
      if (deep > 0.996) {
        for (var k = 0; k < 3; k++) {
          now[k] = base[k] + (full[k] - base[k]) * a;
        }
      } else {
        map.own.sample(u, v, own);
        map.around.sample(u, v, skin);
        table.sampleInto(own[0], own[1], own[2], dyed);
        final grain = _smooth(a, 0.45, 1) * 0.7;
        for (var k = 0; k < 3; k++) {
          final plain = full[k] - base[k];
          final mixed = (dyed[k] - own[k]) * (1 - grain) + plain * grain;
          now[k] = (base[k] + a * (mixed * (1 - deep) + plain * deep)).clamp(0.0, 1.0);
          skin[k] = (skin[k] * (1 - a) + dyed[k] * a).clamp(0.0, 1.0);
        }
        // 옅게 비치는 데 남는 옛 머리 기운(붉은 테두리)을 걷는다: 색기만 살색과 새 머리색 사이로.
        final q = _smooth(a, 0.02, 0.35) * (1 - deep);
        final (ln, lt) = (_luma(now), _luma(skin));
        // 섞인 칸은 원래 밝기나 물든 머리보다 크게 밝을 수 없다 — 안 그러면 이마·턱선에 밝은 줄이 선다.
        final top = math.max(_luma(base), _luma(dyed));
        final l = ln <= top ? ln : top + (ln - top) * (0.75 + 0.25 * deep);
        for (var k = 0; k < 3; k++) {
          final own = now[k] - ln;
          now[k] = (l + own + (skin[k] - lt - own) * q).clamp(0.0, 1.0);
        }
      }
      if (filter != null) {
        filter
          ..sampleInto(now[0], now[1], now[2], now)
          ..sampleInto(base[0], base[1], base[2], base);
      }
      // 겹의 끝이 티 나지 않게 옅은 데는 겹도 옅게 (얹은 결과는 같다).
      final cover = math.min(1, a * 3);
      final alpha = (cover * 255).round();
      for (var k = 0; k < 3; k++) {
        final c = (base[k] + (now[k] - base[k]) / cover).clamp(0.0, 1.0);
        out[i + k] = math.min(alpha, (c * cover * 255).round());
      }
      out[i + 3] = alpha;
    }
  }
  return out;
}

double _luma(Float32List c) => c[0] * 0.299 + c[1] * 0.587 + c[2] * 0.114;

double _smooth(double x, double a, double b) {
  final t = ((x - a) / (b - a)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

/// [key] 겹 한 장을 따로 도는 자리에서 굽는다. 이 사진에 할 게 없으면 null.
Future<ui.Image?> tintLayer(ui.Image source, FaceParts parts, String key) async =>
    (await tintPair(source, parts, key, null))?.$1;

/// 겹 두 장: 그대로 · [filter] 까지 입힌 것 (필터를 건 그림 위에 얹을 때). 표는 한 번만 만든다.
Future<(ui.Image, ui.Image?)?> tintPair(
  ui.Image source,
  FaceParts parts,
  String key,
  LutTable? filter,
) async {
  final data = parts.has(key) ? await source.toByteData() : null;
  if (data == null) return null;
  final (w, h) = (source.width, source.height);
  final made = await _bake(data.buffer.asUint8List(), w, h, parts, key, filter);
  if (made == null) return null;
  return (await _image(made.$1, w, h), made.$2 == null ? null : await _image(made.$2!, w, h));
}

Future<ui.Image> _image(Uint8List px, int w, int h) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(px);
  final desc = ui.ImageDescriptor.raw(
    buffer,
    width: w,
    height: h,
    pixelFormat: ui.PixelFormat.rgba8888,
  );
  final codec = await desc.instantiateCodec();
  final frame = await codec.getNextFrame();
  codec.dispose();
  desc.dispose();
  buffer.dispose();
  return frame.image;
}

/// 보낼 수 있는 값만 받는 함수에서 Isolate 를 연다 (live_photo.dart 참고).
Future<(Uint8List, Uint8List?)?> _bake(
  Uint8List rgba,
  int w,
  int h,
  FaceParts parts,
  String key,
  LutTable? filter,
) => Isolate.run(() {
  final table = parts.tableOf(key);
  if (table == null) return null;
  Uint8List bake(LutTable? filter) => key == neckTool
      ? tintPixels(rgba, w, h, table, parts.neck!, filter: filter)
      : dyePixels(rgba, w, h, table, parts.hair!, filter: filter);
  return (bake(null), filter == null ? null : bake(filter));
});

/// [image] 위에 겹들을 세기만큼 얹는다. 얹을 게 없으면 [image] 그대로 (미리보기).
ui.Image mixTintsSync(ui.Image image, List<(ui.Image, double)> layers) {
  if (layers.isEmpty) return image;
  final pic = _mix(image, layers);
  final out = pic.toImageSync(image.width, image.height);
  pic.dispose();
  return out;
}

/// [mixTintsSync] 와 같은 그림을 다 그려질 때까지 기다려 받는다 (저장).
Future<ui.Image> mixTints(ui.Image image, List<(ui.Image, double)> layers) async {
  final pic = _mix(image, layers);
  try {
    return await pic.toImage(image.width, image.height);
  } finally {
    pic.dispose();
  }
}

ui.Picture _mix(ui.Image image, List<(ui.Image, double)> layers) {
  final rec = ui.PictureRecorder();
  final canvas = ui.Canvas(rec)..drawImage(image, ui.Offset.zero, ui.Paint());
  final to = ui.Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble());
  for (final (layer, amount) in layers) {
    canvas.drawImageRect(
      layer,
      ui.Rect.fromLTWH(0, 0, layer.width.toDouble(), layer.height.toDouble()),
      to,
      ui.Paint()
        ..filterQuality = ui.FilterQuality.medium
        ..color = ui.Color.fromRGBO(0, 0, 0, amount.clamp(0.0, 1.0)),
    );
  }
  return rec.endRecording();
}

/// 머리카락 지도와 살 지도에서 잰다. [body]·[face] 는 0~255, 셋 다 [rgba] 와 같은 크기.
FaceParts measureParts(
  Uint8List rgba,
  int w,
  int h, {
  required HairMap? hair,
  required Uint8List body,
  required Uint8List face,
  Uint8List? clothes,
}) {
  final n = w * h;
  Lab at(int i) => labOf(rgba[i * 4] / 255, rgba[i * 4 + 1] / 255, rgba[i * 4 + 2] / 255);
  final step = math.max(1, n ~/ 60000);

  final hairL = <double>[];
  for (var i = 0; i < n; i += step) {
    if (hair != null && hair.alpha[i] > 178 && hair.solid[i] > 128) hairL.add(at(i).l);
  }
  hairL.sort();
  final hasHair = hairL.length * step > n * _leastHair;

  // 살색은 빛 받은 화소(밝기 55~92% 구간)에서 잰다. 그늘까지 넣으면 어두운 쪽으로 끌린다.
  Lab? lit(bool Function(int i, Lab c) use) {
    final px = <Lab>[];
    for (var i = 0; i < n; i += step) {
      final c = at(i);
      if (use(i, c)) px.add(c);
    }
    if (px.length * step < n * _leastSkin) return null;
    px.sort((x, y) => x.l.compareTo(y.l));
    final s = px.sublist((px.length * 0.55).floor(), (px.length * 0.92).ceil());
    double mid(double Function(Lab) f) => (s.map(f).toList()..sort())[s.length ~/ 2];
    return (l: mid((c) => c.l), a: mid((c) => c.a), b: mid((c) => c.b));
  }

  final faceTone = lit((i, _) => face[i] > 204);
  final bodyTone = faceTone == null
      ? null
      : lit((i, c) => body[i] > 191 && skinGate(c, faceTone) > 0.6);
  final match = bodyTone == null ? null : NeckMatch(faceTone!, bodyTone);
  final fits = match != null && match.useful;
  return FaceParts(
    hair: hasHair ? hair : null,
    hairLight: hasHair ? hairL[hairL.length ~/ 2] : 0.3,
    neck: fits ? PartMap(w, h, body) : null,
    match: fits ? match : null,
    clothes: clothes != null && _covers(clothes, leastRegion) ? PartMap(w, h, clothes) : null,
  );
}

/// 지도의 반 넘게 찬 칸이 [share] 보다 많은가.
bool _covers(Uint8List map, double share) {
  final step = math.max(1, map.length ~/ 60000);
  var on = 0;
  for (var i = 0; i < map.length; i += step) {
    if (map[i] > 127) on++;
  }
  return on * step > map.length * share;
}

/// 부분 보정 알약을 띄울 만큼 그 부분이 보여야 하는 비율 (사진의 2%).
const leastRegion = 0.02;

/// 머리카락·살이 사진의 이만큼은 보여야 한다.
const _leastHair = 0.008;
const _leastSkin = 0.004;
