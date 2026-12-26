import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:beautychange/features/camera/fx/fx_values.dart';
import 'package:beautychange/features/camera/fx/glasses_shape.dart';
import 'package:beautychange/features/camera/fx/mesh_face.dart';
import 'package:flutter/services.dart';

/// 재질마다 구슬에 비친 빛을 구워 둔 그림 (`matcap.js` 가 만든다). 겉면이 보는 쪽으로 여기서 빛을 가져온다.
abstract final class FxLight {
  static const asset = 'assets/fx/matcaps.webp';
  static const double cell = 256;

  static Image? image;
  static Future<void>? _loading;

  /// 카메라를 열 때·효과 칸을 그리기 전에 한 번. 못 읽으면 안경만 안 그린다.
  static Future<void> load([AssetBundle? bundle]) => _loading ??= () async {
    try {
      final data = await (bundle ?? rootBundle).load(asset);
      final codec = await instantiateImageCodec(data.buffer.asUint8List());
      image = (await codec.getNextFrame()).image;
      codec.dispose();
    } on Object {
      _loading = null;
    }
  }();
}

/// 3D 안경 그리기 (ADR 0062): 그림자 → 다리 → 알(뒤가 비치는 색 + 비친 창) → 테. 머리 자세 하나에 붙는다.
class Eyewear {
  new(Json j) : _model = GlassesModel(j);

  final GlassesModel _model;

  void paint(Canvas canvas, MeshFace f) {
    final light = FxLight.image;
    if (light == null) return;
    final h = f.head;
    final drawn = [for (final p in _model.parts) _Placed(p, _model, f)];
    // 테가 살에 드리운 그림자 (알은 빼고 — 색 렌즈에 그림자까지 깔리면 칙칙하다).
    final e = h.scale;
    final down = Offset(h.r1.$1, h.r1.$2);
    for (final (blur, shift, alpha) in [(0.035, 0.055, 0.3), (0.012, 0.02, 0.18)]) {
      canvas
        ..saveLayer(
          null,
          Paint()
            ..blendMode = BlendMode.multiply
            ..color = Color.fromRGBO(0, 0, 0, alpha * (1 - 0.6 * _model.clear))
            ..imageFilter = ImageFilter.blur(
              sigmaX: e * blur,
              sigmaY: e * blur,
              tileMode: TileMode.decal,
            ),
        )
        ..translate(down.dx * e * shift, Offset(h.r1.$1, h.r1.$2).distance * e * shift);
      for (final p in drawn) {
        if (p.part.arm == 0 && p.part.material != GlassesMaterial.lens) p.solid(canvas);
      }
      canvas.restore();
    }
    for (final p in drawn) {
      if (p.part.arm != 0) p.paint(canvas, light);
    }
    for (final p in drawn) {
      if (p.part.material == GlassesMaterial.lens) p.lens(canvas, light);
    }
    final front = [
      for (final p in drawn)
        if (p.part.arm == 0 && p.part.material != GlassesMaterial.lens) p,
    ];
    final see = _model.clear == 0
        ? const <_Placed>[]
        : [
            for (final p in front)
              if (p.part.material == GlassesMaterial.body) p,
          ];
    if (see.isNotEmpty) _seeThrough(canvas, see, light);
    for (final p in front) {
      if (!see.contains(p)) p.paint(canvas, light);
    }
  }

  /// 비치는 테: 겹친 데가 진해지면 이음새가 보인다 → 나중 것이 앞엣것을 갈아 치운다. 브릿지 먼저, 알 테가 위.
  void _seeThrough(Canvas canvas, List<_Placed> front, Image light) {
    // 색과 빛은 겹을 나눈다: 빛은 검은 바탕에 그려 더하기만 한다.
    // 삼각형 끝은 계단이 지므로 반 픽셀만 부드럽게. 겹은 안경 크기만큼만 깐다 (화면 전체면 폰이 뜨거워진다).
    final box = front.map((p) => p.bounds).reduce((a, b) => a.expandToInclude(b)).inflate(3);
    final soft = ImageFilter.blur(sigmaX: 0.5, sigmaY: 0.5, tileMode: TileMode.decal);
    canvas.saveLayer(box, Paint()..imageFilter = soft);
    for (final p in front.reversed) {
      p.acetate(canvas, null, BlendMode.src);
    }
    canvas
      ..restore()
      ..saveLayer(
        box,
        Paint()
          ..imageFilter = soft
          ..blendMode = BlendMode.plus,
      );
    for (final p in front.reversed) {
      p.acetate(canvas, light, BlendMode.src);
    }
    canvas.restore();
  }
}

/// 한 묶음을 지금 머리 자세로 옮긴 것.
class _Placed {
  new(this.part, this.model, this.face)
    : _xy = Float32List(part.at.length ~/ 3 * 2),
      _n = Float32List(part.at.length) {
    final h = face.head;
    final s = h.scale;
    final (a, b, c) = (h.r0, h.r1, h.r2);
    final n = part.at.length ~/ 3;
    final depth = Float32List(n);
    for (var i = 0; i < n; i++) {
      final x = part.at[i * 3];
      final y = -(part.at[i * 3 + 1] + model.y);
      final z = part.at[i * 3 + 2] + model.z;
      _xy[i * 2] = s * (a.$1 * x + a.$2 * y + a.$3 * z) + h.xs[3];
      _xy[i * 2 + 1] = s * (b.$1 * x + b.$2 * y + b.$3 * z) + h.ys[3];
      depth[i] = c.$1 * x + c.$2 * y + c.$3 * z;
      final nx = part.normal[i * 3];
      final ny = -part.normal[i * 3 + 1];
      final nz = part.normal[i * 3 + 2];
      _n[i * 3] = a.$1 * nx + a.$2 * ny + a.$3 * nz;
      _n[i * 3 + 1] = b.$1 * nx + b.$2 * ny + b.$3 * nz;
      _n[i * 3 + 2] = c.$1 * nx + c.$2 * ny + c.$3 * nz;
    }
    _index = _seen(depth);
    // 다리는 그쪽 옆얼굴이 카메라를 볼 때만 보인다 (반대쪽은 얼굴 뒤).
    _show = part.arm == 0 ? 1 : smoothstep(-0.22, 0.02, c.$1 * part.arm * -1);
  }

  final GlassesPart part;
  final GlassesModel model;
  final MeshFace face;
  final Float32List _xy;
  final Float32List _n;
  late final Uint16List _index;
  late final double _show;

  /// 카메라를 보는 면만, 먼 것부터 (앞의 것이 뒤의 것을 덮게).
  Uint16List _seen(Float32List depth) {
    final from = part.index;
    final order = <(double, int)>[];
    for (var t = 0; t < from.length; t += 3) {
      final (a, b, c) = (from[t], from[t + 1], from[t + 2]);
      if (_n[a * 3 + 2] + _n[b * 3 + 2] + _n[c * 3 + 2] < -0.05) continue;
      order.add((depth[a] + depth[b] + depth[c], t));
    }
    order.sort((x, y) => x.$1.compareTo(y.$1));
    final out = Uint16List(order.length * 3);
    for (final (i, (_, t)) in order.indexed) {
      out[i * 3] = from[t];
      out[i * 3 + 1] = from[t + 1];
      out[i * 3 + 2] = from[t + 2];
    }
    return out;
  }

  int get _count => _xy.length ~/ 2;

  void _draw(
    Canvas canvas,
    Int32List colors, {
    Image? light,
    int cell = 0,
    BlendMode blend = BlendMode.srcOver,
  }) {
    Float32List? uv;
    if (light != null) {
      uv = Float32List(_count * 2);
      const half = FxLight.cell / 2;
      for (var i = 0; i < _count; i++) {
        uv[i * 2] = (cell + 0.5) * FxLight.cell + _n[i * 3] * half * 0.97;
        uv[i * 2 + 1] = half + _n[i * 3 + 1] * half * 0.97;
      }
    }
    final v = Vertices.raw(
      VertexMode.triangles,
      _xy,
      textureCoordinates: uv,
      colors: colors,
      indices: _index,
    );
    final paint = Paint()..blendMode = blend;
    if (light != null) {
      paint.shader = ImageShader(
        light,
        TileMode.clamp,
        TileMode.clamp,
        affine(1, 0, 0, 1, 0, 0),
        filterQuality: FilterQuality.medium,
      );
    }
    canvas.drawVertices(v, light == null ? BlendMode.dst : BlendMode.modulate, paint);
    v.dispose();
  }

  Int32List _flat(Color c) => Int32List(_count)..fillRange(0, _count, c.toARGB32());

  void solid(Canvas canvas) => _draw(canvas, _flat(const Color(0xFF000000)));

  /// 다리는 뒤로 갈수록 옅어지고, 머리카락 위에서는 안 보인다 (끝이 뜬 막대로 안 보이게).
  double _fade(int i) {
    if (part.arm == 0) return 1;
    final back = -part.at[i * 3 + 2];
    final skin = face.patch?.softSkin(_xy[i * 2], _xy[i * 2 + 1], face.size) ?? 1;
    // 경첩 바로 뒤는 늘 보인다 (테에서 끊겨 보이지 않게).
    final near = 1 - smoothstep(0.12, 0.24, back);
    return _show * (1 - smoothstep(0.35, 0.95, back)) * math.max(near, smoothstep(0.2, 0.7, skin));
  }

  Rect get bounds {
    var (l, t, r, b) = (_xy[0], _xy[1], _xy[0], _xy[1]);
    for (var i = 2; i + 1 < _xy.length; i += 2) {
      l = math.min(l, _xy[i]);
      r = math.max(r, _xy[i]);
      t = math.min(t, _xy[i + 1]);
      b = math.max(b, _xy[i + 1]);
    }
    return Rect.fromLTRB(l, t, r, b);
  }

  int get _studio => model.kind == GlassesKind.browline ? 1 : 0;

  void paint(Canvas canvas, Image light) {
    if (_show <= 0.01) return;
    if (part.material == GlassesMaterial.metal) {
      final base = _deep(model.metal);
      final c = Int32List(_count);
      for (var i = 0; i < _count; i++) {
        final k = part.color == null ? base : _deep(Color(part.color![i]));
        c[i] = Color.from(
          alpha: k.a * _fade(i),
          red: k.r * face.lit,
          green: k.g * face.lit,
          blue: k.b * face.lit,
        ).toARGB32();
      }
      _draw(canvas, c, light: light, cell: _studio);
      return;
    }
    acetate(canvas, null, BlendMode.srcOver);
    acetate(canvas, light, BlendMode.plus);
  }

  /// 뿔테의 바탕색에 부드러운 그늘 ([light] 없이) 또는 반짝이는 겉 ([light] 로).
  void acetate(Canvas canvas, Image? light, BlendMode blend) {
    final c = Int32List(_count);
    final s = model.bodyShine.clamp(0.0, 1.0) * face.lit;
    for (var i = 0; i < _count; i++) {
      final own = part.color == null ? null : Color(part.color![i]);
      final fade = _fade(i) * (own?.a ?? 1);
      if (light != null) {
        c[i] = Color.from(alpha: fade, red: s, green: s, blue: s).toARGB32();
        continue;
      }
      final up = _n[i * 3] * -0.26 + _n[i * 3 + 1] * -0.66 + _n[i * 3 + 2] * 0.7;
      // 비치는 테는 안쪽에서도 빛이 돌아 그늘이 덜 진다.
      final k =
          (0.62 + 0.25 * model.clear + (0.6 - 0.25 * model.clear) * math.max(0, up)) * face.lit;
      final base =
          own ??
          switch (model.tortoise) {
            (final a, final b) => _tortoise(i, a, b),
            null => model.body,
          };
      c[i] = Color.from(
        alpha: fade * _solid(i),
        red: (base.r * k).clamp(0, 1),
        green: (base.g * k).clamp(0, 1),
        blue: (base.b * k).clamp(0, 1),
      ).toARGB32();
    }
    _draw(canvas, c, light: light, cell: light == null ? 0 : 2 + _studio, blend: blend);
  }

  /// 투명한 테: 정면은 거의 비치고, 꺾인 가장자리는 빛이 여러 번 꺾여 제 색이 보인다. 불투명하면 1.
  double _solid(int i) {
    if (model.clear == 0) return 1;
    final edge = 1 - _n[i * 3 + 2].abs().clamp(0.0, 1.0);
    return 1 - model.clear * (1 - (0.14 + 0.5 * smoothstep(0.35, 0.95, edge)));
  }

  /// 쇠는 빛을 제 색으로 한 번 더 물들여 되비친다. 구워 둔 빛 그림은 이미 어둡게 눌려 있어서 제 색을 그대로 곱하면
  /// 금테가 카키색으로 죽는다 → 색을 짙게 해서 곱한다 (은색은 거의 그대로).
  static Color _deep(Color c) => Color.from(
    alpha: c.a,
    red: math.pow(c.r, 0.8).toDouble(),
    green: math.pow(c.g, 1.4).toDouble(),
    blue: math.pow(c.b, 1.55).toDouble(),
  );

  /// 호박색에 짙은 얼룩.
  Color _tortoise(int i, Color a, Color b) {
    final x = part.at[i * 3] + 7;
    final y = part.at[i * 3 + 1] + part.at[i * 3 + 2] * 0.7 + 3;
    final v = noise(x * 11, y * 11, 4) * 0.6 + noise(x * 23, y * 23, 9) * 0.4;
    return Color.lerp(a, b, 0.25 + 0.75 * smoothstep(0.26, 0.52, v))!;
  }

  void lens(Canvas canvas, Image light) {
    _draw(canvas, part.color!, blend: model.covers ? BlendMode.srcOver : BlendMode.multiply);
    final s = model.shine * (model.covers ? 0.35 : 1) * face.lit;
    _draw(
      canvas,
      _flat(Color.from(alpha: 1, red: s, green: s, blue: s)),
      light: light,
      cell: 4,
      blend: BlendMode.screen,
    );
  }
}
