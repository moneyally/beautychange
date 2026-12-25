// 효과 공장의 시험대 (.claude/skills/effect-factory). 앱에 들어가는 코드가 아니다.
// ignore_for_file: type=lint, strict_raw_type, inference_failure_on_untyped_parameter, inference_failure_on_collection_literal, inference_failure_on_function_invocation, inference_failure_on_instance_creation
// 시험판 엔진: 재료 6개 + 계산식만으로 그린다. 효과 이름을 아는 코드가 하나도 없다.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as m;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'dart:ui';

import 'package:flutter/painting.dart' show TextPainter, TextSpan, TextStyle, FontWeight, TextAlign;

import 'expr.dart';
import 'scatter.dart';

Color col(Object? v, [Color or = const Color(0xFFFFFFFF)]) {
  if (v is! String) return or;
  final h = v.replaceFirst('#', '');
  final x = int.parse(h, radix: 16);
  return Color(h.length == 8 ? x : 0xFF000000 | x);
}

BlendMode mode(Object? b) => switch (b) {
  'multiply' => BlendMode.multiply,
  'screen' => BlendMode.screen,
  'add' => BlendMode.plus,
  'overlay' => BlendMode.overlay,
  'softlight' => BlendMode.softLight,
  'dodge' => BlendMode.colorDodge,
  _ => BlendMode.srcOver,
};

class Face {
  Face(this.src, this.pts, this.masks, this.mesh, this.uv, this.size);
  final ui.Image src;
  final List<List<double>> pts; // 픽셀
  final Map<String, ui.Image> masks;
  final List<int> mesh;
  final List<List<double>> uv;
  final Size size;

  /// 머리 자세: 기준 얼굴(3차원)을 사진 위로 옮기는 식 (약한 원근). 단위 = 눈 사이 길이, 원점 = 두 눈 가운데, y 아래로, z 카메라 쪽으로.
  late final List<List<double>> canon;
  late final List<List<double>> headFit = _fit();
  List<List<double>> _fit() {
    final a = List.generate(4, (_) => List.filled(4, 0.0)),
        bx = List.filled(4, 0.0),
        by = List.filled(4, 0.0);
    for (var i = 0; i < canon.length; i++) {
      final v = [...canon[i], 1.0];
      for (var r = 0; r < 4; r++) {
        for (var k = 0; k < 4; k++) {
          a[r][k] += v[r] * v[k];
        }
        bx[r] += v[r] * pts[i][0];
        by[r] += v[r] * pts[i][1];
      }
    }
    List<double> solve(List<double> b0) {
      final m1 = [
            for (final r in a) [...r],
          ],
          b = [...b0];
      for (var c = 0; c < 4; c++) {
        var pv = c;
        for (var r = c + 1; r < 4; r++) {
          if (m1[r][c].abs() > m1[pv][c].abs()) pv = r;
        }
        final t = m1[c];
        m1[c] = m1[pv];
        m1[pv] = t;
        final tb = b[c];
        b[c] = b[pv];
        b[pv] = tb;
        for (var r = 0; r < 4; r++) {
          if (r == c) continue;
          final f = m1[r][c] / m1[c][c];
          for (var k = c; k < 4; k++) {
            m1[r][k] -= f * m1[c][k];
          }
          b[r] -= f * b[c];
        }
      }
      return [for (var r = 0; r < 4; r++) b[r] / m1[r][r]];
    }

    return [solve(bx), solve(by)];
  }

  Offset p(int i) => Offset(pts[i][0], pts[i][1]);
  Offset mid(List<int> k) => k.map(p).reduce((a, b) => a + b) / k.length.toDouble();
  late final Offset eyeL = mid([33, 133]), eyeR = mid([362, 263]);
  late final double e = (eyeR - eyeL).distance;
  late final double roll = (eyeR - eyeL).direction;
  Offset off(Offset o, double x, double y) =>
      o + Offset(x * m.cos(roll) - y * m.sin(roll), x * m.sin(roll) + y * m.cos(roll)) * e;
  late final Offset center = (mid([10, 152]) + p(4)) / 2;
  late final Map<String, Offset> at = {
    'nose': p(4),
    'noseBridge': p(6),
    'forehead': p(151),
    'crown': off(p(10), 0, -0.75),
    'chin': p(152),
    'mouth': mid([13, 14]),
    'mouthL': p(61),
    'mouthR': p(291),
    'eyeL': eyeL,
    'eyeR': eyeR,
    'underEyeL': off(eyeL, 0, .33),
    'underEyeR': off(eyeR, 0, .33),
    'cheekL': p(50),
    'cheekR': p(280),
    'earL': p(234),
    'earR': p(454),
    'shoulderL': off(p(152), -2.0, 1.4),
    'shoulderR': off(p(152), 2.0, 1.4),
    'face': center,
  };
}

Path svg(String d) {
  final t = RegExp(r'[MLQCZ]|-?\d*\.?\d+(?:e-?\d+)?').allMatches(d).map((x) => x[0]!).toList();
  final p = Path();
  var i = 0;
  var c = 'M';
  double n() => double.parse(t[i++]);
  while (i < t.length) {
    if (RegExp('[MLQCZ]').hasMatch(t[i])) {
      c = t[i++];
      if (c == 'Z') {
        p.close();
        continue;
      }
    }
    switch (c) {
      case 'M':
        p.moveTo(n(), n());
        c = 'L';
      case 'L':
        p.lineTo(n(), n());
      case 'Q':
        p.quadraticBezierTo(n(), n(), n(), n());
      case 'C':
        p.cubicTo(n(), n(), n(), n(), n(), n());
      default:
        i++;
    }
  }
  return p;
}

class Engine {
  Engine(this.f, this.stickers, this.noise);
  final Face f;
  final Map<String, ui.Image> stickers;
  final ui.Image noise;
  Size get s => f.size;
  double get _tx => f.size.width;
  final log = <String>[];

  Env run(Map r, double until) {
    const sig = [
      'smile',
      'mouth',
      'blinkL',
      'blinkR',
      'brow',
      'cheekPuff',
      'yaw',
      'pitch',
      'roll',
      'loud',
      'beat',
      'voice',
      'tap',
      'palmL',
      'palmR',
      'handX',
      'handY',
      'move',
    ];
    final e = <String, double>{'asp': s.height / s.width, for (final k in sig) k: 0};
    final fake = {
      for (final k in ((r['signals'] ?? {}) as Map).entries) k.key as String: P.parse(k.value),
    };
    for (final v in ((r['vars'] ?? {}) as Map).entries) {
      e[v.key as String] = P.parse(v.value)({...e, 't': 0});
    }
    final rules = [
      for (final x in (r['rules'] ?? []) as List)
        (
          P.parse(x['when']),
          {for (final q in (x['set'] as Map).entries) q.key as String: P.parse(q.value)},
        ),
    ];
    for (final x in rules) {
      for (final k in x.$2.keys) {
        e.putIfAbsent(k, () => 0);
      }
    }
    final was = List.filled(rules.length, false);
    for (var k = 0; k <= (until * 30).round(); k++) {
      e['t'] = k / 30;
      fake.forEach((n, x) => e[n] = x(e));
      for (var j = 0; j < rules.length; j++) {
        final on = rules[j].$1(e) != 0;
        if (on && !was[j]) {
          final nw = rules[j].$2.map((n, x) => MapEntry(n, x(e)));
          e.addAll(nw);
        }
        was[j] = on;
      }
    }
    return e;
  }

  Future<ui.Image> frame(Map r, double t) async {
    final e = run(r, t);
    var cur = f.src;
    for (final l0 in r['layers'] as List) {
      final l = l0 as Map;
      final one = !('${l['show']}'.contains(RegExp(r'\bi\b')));
      if (l['show'] != null && one && P.parse(l['show'])(e) == 0) continue;
      final rec = PictureRecorder();
      final c = Canvas(rec);
      c.drawImage(cur, Offset.zero, Paint());
      try {
        final masked = l['only'] != null || l['behind'] != null;
        final d = l['draw'] as Map?;
        final bl = Paint()..blendMode = mode(l['blend'] ?? (d ?? const {})['blend']);
        final group = masked || bl.blendMode != BlendMode.srcOver;
        if (group) c.saveLayer(Offset.zero & s, bl);
        if (d != null) {
          await _draw(c, {...l, ...d}, e, cur);
        } else if (l['scatter'] != null) {
          await scatter(c, l['scatter'] as Map, f, t);
        } else if (l['gems'] != null) {
          gems(c, l['gems'] as Map, f, t);
        } else if (l['grid'] != null) {
          _grid(c, l['grid'] as Map, e, cur);
        } else if (l['face3d'] != null) {
          _face3d(c, l['face3d'] as Map, e, cur);
        } else if (l['color'] != null) {
          _color(c, l['color'] as Map, e, cur);
        } else if (l['model'] != null) {
          _place(c, l, e, (cc, _) => _label(cc, '3D: ${l['prompt']}', const Color(0xFF3D6DF2)));
        } else if (l['ai'] != null) {
          _aiTag(c, l['ai'] as String);
        }
        if (l['only'] != null) _mask(c, l['only'] as String, BlendMode.dstIn);
        if (l['behind'] != null) _mask(c, l['behind'] as String, BlendMode.dstOut);
        if (group) c.restore();
      } catch (x) {
        log.add('$x');
      }
      cur = await rec.endRecording().toImage(s.width.round(), s.height.round());
    }
    return cur;
  }

  void _mask(Canvas c, String n, BlendMode b) {
    if (n == 'skin') {
      // 맨 피부: 얼굴에서 눈·눈썹·입술·콧구멍을 뺀 자리
      const holes = [
        [33, 246, 161, 160, 159, 158, 157, 173, 133, 155, 154, 153, 145, 144, 163, 7],
        [362, 398, 384, 385, 386, 387, 388, 466, 263, 249, 390, 373, 374, 380, 381, 382],
        [70, 63, 105, 66, 107, 55, 65, 52, 53, 46],
        [300, 293, 334, 296, 336, 285, 295, 282, 283, 276],
        [61, 185, 40, 39, 37, 0, 267, 269, 270, 409, 291, 375, 321, 405, 314, 17, 84, 181, 91, 146],
        [98, 97, 2, 326, 327, 294, 278, 344, 440, 1, 220, 115, 48, 64],
      ];
      c.saveLayer(Offset.zero & s, Paint()..blendMode = b);
      c.saveLayer(
        Offset.zero & s,
        Paint()
          ..imageFilter = ImageFilter.blur(
            sigmaX: f.e * .02,
            sigmaY: f.e * .02,
            tileMode: TileMode.decal,
          ),
      );
      c.drawImage(f.masks['face']!, Offset.zero, Paint());
      c.restore();
      final hp = Path();
      for (final o in holes) {
        hp.addPolygon([for (final i in o) f.p(i)], true);
      }
      c
        ..drawPath(
          hp,
          Paint()
            ..blendMode = BlendMode.dstOut
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, f.e * .035),
        )
        ..drawPath(
          hp,
          Paint()
            ..blendMode = BlendMode.dstOut
            ..style = PaintingStyle.stroke
            ..strokeWidth = f.e * .05
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, f.e * .03),
        );
      c.restore();
      return;
    }
    if (n == 'lips') {
      const o = [
        61,
        146,
        91,
        181,
        84,
        17,
        314,
        405,
        321,
        375,
        291,
        409,
        270,
        269,
        267,
        0,
        37,
        39,
        40,
        185,
      ];
      final path = Path()..addPolygon([for (final i in o) f.p(i)], true);
      c.saveLayer(Offset.zero & s, Paint()..blendMode = b);
      c.drawPath(path, Paint()..maskFilter = MaskFilter.blur(BlurStyle.normal, f.e * .02));
      c.restore();
      return;
    }
    final i = f.masks[n] ?? (throw FormatException('모르는 부위 $n'));
    c.drawImage(i, Offset.zero, Paint()..blendMode = b);
  }

  void _place(Canvas c, Map l, Env e0, void Function(Canvas, Env) body) {
    final on = (l['on'] ?? 'screen') as String;
    final n = (l['repeat'] as num?)?.toInt() ?? 1;
    final ex = {
      'z': P.parse(l['z']),
      for (final k in ['x', 'y', 'rot', 'alpha', 'blur']) k: P.parse(l[k], k == 'alpha' ? 1 : 0),
      for (final k in ['size', 'sx', 'sy']) k: P.parse(l[k], 1),
    };
    final show = l['show'] == null ? null : P.parse(l['show']);
    final skin = on == 'skin';
    final u = on == 'head'
        ? 1.0
        : skin
        ? _tx
        : on == 'screen'
        ? s.width
        : f.e;
    final head = on == 'head';
    final side = l['plane'] == 'side';
    if (!skin && !head && on != 'screen' && !f.at.containsKey(on))
      throw FormatException('모르는 자리 $on');
    for (var i = 0; i < n; i++) {
      final e = {...e0, 'i': i.toDouble(), 'n': n.toDouble()};
      if (show != null && show(e) == 0) continue;
      final v = ex.map((k, x) => MapEntry(k, x(e)));
      final a = v['alpha']!.clamp(0.0, 1.0);
      if (a <= 0.003 || v['size'] == 0) continue;
      c.save();
      if (skin) {
        final q = _uv(v['x']!, v['y']!);
        c.translate(q.dx * _tx, q.dy * _tx);
      } else if (head) {
        final h = f.headFit;
        final x = v['x']!, y = v['y']!, z = v['z']!;
        double q(List<double> r) => r[0] * x + r[1] * y + r[2] * z + r[3];
        // 앞판 = (가로, 세로), 옆판 = (뒤로, 세로)
        final ax = side ? [-h[0][2], -h[1][2]] : [h[0][0], h[1][0]], ay = [h[0][1], h[1][1]];
        c.transform(
          Float64List.fromList([
            ax[0],
            ax[1],
            0,
            0,
            ay[0],
            ay[1],
            0,
            0,
            0,
            0,
            1,
            0,
            q(h[0]),
            q(h[1]),
            0,
            1,
          ]),
        );
      } else if (on == 'screen') {
        c.translate(v['x']! * s.width, v['y']! * s.height);
      } else {
        final q = f.off(f.at[on]!, v['x']!, v['y']!);
        c
          ..translate(q.dx, q.dy)
          ..rotate(f.roll);
      }
      c
        ..rotate(v['rot']!)
        ..scale(u * v['size']! * v['sx']!, u * v['size']! * v['sy']!);
      final b = v['blur']! / (v['size']!.abs() + 1e-6);
      final soft = b > 0.001;
      if (a < 0.995 || soft)
        c.saveLayer(
          null,
          Paint()
            ..color = Color.fromRGBO(0, 0, 0, a)
            ..imageFilter = soft
                ? ImageFilter.blur(sigmaX: b / 2, sigmaY: b / 2, tileMode: TileMode.decal)
                : null,
        );
      body(c, e);
      if (a < 0.995 || soft) c.restore();
      c.restore();
    }
  }

  static Offset _uv(double x, double y) {
    double lin(double v, List<double> a, List<double> b) {
      for (var i = 1; i < a.length; i++) {
        if (v <= a[i]) return b[i - 1] + (v - a[i - 1]) / (a[i] - a[i - 1]) * (b[i] - b[i - 1]);
      }
      return b.last;
    }

    return Offset(
      lin(x, [0, .24, .32, .5, .68, .76, 1], [0, .277, .35, .5, .65, .723, 1]),
      lin(y, [0, .17, .38, .52, .7, .93, 1], [0, .107, .381, .527, .694, .954, 1]),
    );
  }

  Future<void> _draw(Canvas c, Map l, Env e, ui.Image cur) async {
    void Function(Canvas, Env) body;
    if (l['path'] != null) {
      final p = svg(l['path'] as String);
      final b = p.getBounds();
      final fill = l['fill'];
      Paint? fp;
      if (fill is String) fp = Paint()..color = col(fill);
      if (fill is List)
        fp = Paint()
          ..shader = ui.Gradient.linear(
            b.topCenter,
            b.bottomCenter + const Offset(0, 1e-4),
            [for (final x in fill) col(x)],
            [for (var i = 0; i < fill.length; i++) i / m.max(1, fill.length - 1)],
          );
      if (fill is Map) {
        final g = fill['radial'] as List;
        fp = Paint()
          ..shader = ui.Gradient.radial(
            b.center,
            m.max(b.longestSide / 2, 1e-4),
            [for (final x in g) col(x)],
            [for (var i = 0; i < g.length; i++) i / m.max(1, g.length - 1)],
            TileMode.clamp,
            _ell(b),
          );
      }
      fp?.isAntiAlias = true;
      final sp = l['stroke'] == null
          ? null
          : (Paint()
              ..color = col(l['stroke'])
              ..style = PaintingStyle.stroke
              ..strokeWidth = P.parse(l['sw'], .03)(e)
              ..strokeCap = StrokeCap.round
              ..strokeJoin = StrokeJoin.round);
      body = (c, _) {
        if (fp != null) c.drawPath(p, fp);
        if (sp != null) c.drawPath(p, sp);
      };
    } else if (l['text'] != null || l['texts'] != null) {
      final pick = P.parse(l['pick']);
      final list = l['texts'] as List? ?? [l['text']];
      final cache = <String, List<TextPainter>>{};
      body = (c, e) {
        final str = '${list[pick(e).floor() % list.length]}';
        final tp = cache.putIfAbsent(str, () {
          TextPainter mk(Paint? fg) => TextPainter(
            textDirection: TextDirection.ltr,
            textAlign: TextAlign.center,
            text: TextSpan(
              text: str,
              style: TextStyle(
                fontFamily: 'Pretendard',
                fontWeight: FontWeight.w700,
                fontSize: 100,
                color: fg == null ? col(l['color']) : null,
                foreground: fg,
                shadows: fg == null && l['glow'] != null
                    ? [
                        Shadow(color: col(l['glow']), blurRadius: 30),
                        Shadow(color: col(l['glow']), blurRadius: 60),
                      ]
                    : null,
              ),
            ),
          )..layout();
          return [
            if (l['stroke'] != null)
              mk(
                Paint()
                  ..color = col(l['stroke'])
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = 14
                  ..strokeJoin = StrokeJoin.round,
              ),
            mk(null),
          ];
        });
        final w = tp.last.width;
        if (w == 0) return;
        c
          ..save()
          ..scale(1 / w);
        for (final x in tp) {
          x.paint(c, Offset(-w / 2, -x.height / 2));
        }
        c.restore();
      };
    } else if (l['img'] != null) {
      final im = stickers[l['img']];
      if (im == null) {
        if (l['img'] != 'make') throw FormatException('없는 그림 ${l['img']}');
        body = (c, _) => _label(c, '${l['prompt']}', const Color(0xFFE0457B));
      } else {
        final h = im.height / im.width;
        body = (c, _) => c.drawImageRect(
          im,
          Offset.zero & Size(im.width.toDouble(), im.height.toDouble()),
          Rect.fromCenter(center: Offset.zero, width: 1, height: h),
          Paint()..filterQuality = FilterQuality.medium,
        );
      }
    } else if (l['cam'] != null) {
      // 살아 있는 내 모습 오린 것: 너비 1 = 그림 너비, 가운데 기준.
      final k = '${l['cam']}';
      final rec = PictureRecorder();
      final cc = Canvas(rec);
      cc.saveLayer(Offset.zero & s, Paint());
      cc.drawImage(cur, Offset.zero, Paint());
      if (k != 'all') _mask(cc, k, BlendMode.dstIn);
      cc.restore();
      final cut = await rec.endRecording().toImage(s.width.round(), s.height.round());
      final asp = s.height / s.width;
      body = (c, _) => c.drawImageRect(
        cut,
        Offset.zero & s,
        Rect.fromCenter(center: Offset.zero, width: 1, height: asp),
        Paint()..filterQuality = FilterQuality.medium,
      );
    } else {
      throw const FormatException('그릴 것 없음');
    }
    if (l['on'] == 'skin') {
      final rec = PictureRecorder();
      final tc = Canvas(rec);
      _place(tc, {...l, 'blend': null}, e, body);
      final tex = await rec.endRecording().toImage(_tx.round(), _tx.round());
      _mesh(
        c,
        tex,
        [for (final p in f.pts) Offset(p[0], p[1])],
        [for (final q in f.uv) Offset(q[0] * _tx, q[1] * _tx)],
      );
    } else {
      _place(c, l, e, body);
    }
  }

  void _mesh(Canvas c, ui.Image tex, List<Offset> pos, List<Offset> uv, [double a = 1]) {
    final v = Vertices(VertexMode.triangles, pos, textureCoordinates: uv, indices: f.mesh);
    c.drawVertices(
      v,
      BlendMode.dst,
      Paint()
        ..color = Color.fromRGBO(0, 0, 0, a)
        ..shader = ImageShader(
          tex,
          TileMode.clamp,
          TileMode.clamp,
          Float64List.fromList([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]),
          filterQuality: FilterQuality.medium,
        ),
    );
  }

  void _face3d(Canvas c, Map g, Env e, ui.Image cur) {
    final mv = (g['move'] as List? ?? [0, 0]).map(P.parse).toList();
    final pos = <Offset>[], src = <Offset>[];
    for (var i = 0; i < f.uv.length; i++) {
      final q = {...e, 'u': f.uv[i][0], 'v': f.uv[i][1], 'z': f.pts[i][2] / f.e};
      src.add(f.p(i));
      pos.add(f.off(f.p(i), mv[0](q), mv[1](q)));
    }
    final a = P.parse(g['alpha'], 1)(e).clamp(0.0, 1.0);
    if ((g['tex'] ?? 'cam') == 'cam') {
      _mesh(c, cur, pos, src, a);
    } else {
      c.drawVertices(
        Vertices(VertexMode.triangles, pos, indices: f.mesh),
        BlendMode.dst,
        Paint()..color = col(g['tex']).withValues(alpha: a),
      );
    }
  }

  void _grid(Canvas c, Map g, Env e, ui.Image cur) {
    final nc = ((g['cols'] as num?)?.toInt() ?? 30).clamp(1, 60),
        nr = ((g['rows'] as num?)?.toInt() ?? 45).clamp(1, 90);
    final split = g['split'] == true;
    final fr = (g['from'] as List? ?? ['x', 'y']).map(P.parse).toList(),
        to = (g['to'] as List? ?? ['x', 'y']).map(P.parse).toList();
    final tint = (g['tint'] as List?)?.map(P.parse).toList();
    final al = P.parse(g['alpha'], 1);
    final pos = <Offset>[], uv = <Offset>[], cs = <Color>[], ix = <int>[];
    final cr = m.cos(-f.roll), sr = m.sin(-f.roll);
    final q = {...e, 'ex': f.e / s.width, 'ey': f.e / s.height, 'i': 0.0, 'cx': 0.0, 'cy': 0.0};
    void vert(double x, double y) {
      q['x'] = x;
      q['y'] = y;
      final p = Offset(x * s.width, y * s.height);
      void rel(String n, Offset o) {
        final d = (p - o) / f.e;
        q['${n}x'] = d.dx * cr - d.dy * sr;
        q['${n}y'] = d.dx * sr + d.dy * cr;
      }

      rel('f', f.center);
      rel('eyeL', f.eyeL);
      rel('eyeR', f.eyeR);
      rel('mouth', f.at['mouth']!);
      rel('nose', f.at['nose']!);
      rel('chin', f.at['chin']!);
      pos.add(Offset(to[0](q) * s.width, to[1](q) * s.height));
      uv.add(
        Offset((fr[0](q) * s.width).clamp(0, s.width), (fr[1](q) * s.height).clamp(0, s.height)),
      );
      final a = al(q).clamp(0.0, 1.0);
      int ch(int k) => tint == null ? 255 : (tint[k](q).clamp(0.0, 1.0) * 255).round();
      cs.add(Color.fromARGB((a * 255).round(), ch(0), ch(1), ch(2)));
    }

    if (split) {
      for (var r = 0; r < nr; r++) {
        for (var k = 0; k < nc; k++) {
          q['i'] = (r * nc + k).toDouble();
          q['cx'] = (k + .5) / nc;
          q['cy'] = (r + .5) / nr;
          final b = pos.length;
          for (final (a, d) in const [(0, 0), (1, 0), (1, 1), (0, 1)]) {
            vert((k + a) / nc, (r + d) / nr);
          }
          ix.addAll([b, b + 1, b + 2, b, b + 2, b + 3]);
        }
      }
    } else {
      for (var r = 0; r <= nr; r++) {
        for (var k = 0; k <= nc; k++) {
          vert(k / nc, r / nr);
        }
      }
      for (var r = 0; r < nr; r++) {
        for (var k = 0; k < nc; k++) {
          final a = r * (nc + 1) + k;
          ix.addAll([a, a + 1, a + nc + 2, a, a + nc + 2, a + nc + 1]);
        }
      }
    }
    c.drawVertices(
      Vertices(VertexMode.triangles, pos, textureCoordinates: uv, colors: cs, indices: ix),
      BlendMode.modulate,
      Paint()
        ..shader = ImageShader(
          cur,
          TileMode.clamp,
          TileMode.clamp,
          Float64List.fromList([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]),
          filterQuality: FilterQuality.medium,
        ),
    );
  }

  void _color(Canvas c, Map g, Env e, ui.Image cur) {
    double v(String k, double or) => P.parse(g[k], or)(e);
    final loc = v('local', 0);
    if (loc > 0) {
      // 둘레보다 밝은 자리(번들거림·빛 반사)만 남긴다: (그림 + 흐린 그림을 뒤집은 것) / 2 → 가운데를 넘는 만큼 키움
      final gn = v('gain', 12), th = v('over', .05), tc = col(g['tint'], const Color(0xFFFFFFFF));
      final o = 255 * -(0.5 + th) * gn;
      final sig = v('blur', 0) * s.width / 2;
      c.saveLayer(
        Offset.zero & s,
        Paint()
          ..colorFilter = ColorFilter.matrix([
            gn * tc.r,
            0,
            0,
            0,
            o * tc.r,
            0,
            gn * tc.g,
            0,
            0,
            o * tc.g,
            0,
            0,
            gn * tc.b,
            0,
            o * tc.b,
            0,
            0,
            0,
            1,
            0,
          ])
          ..imageFilter = sig > 0
              ? ImageFilter.blur(sigmaX: sig, sigmaY: sig, tileMode: TileMode.clamp)
              : null,
      );
      const hl = [.15, .3, .05, 0.0, 0.0], il = [-.15, -.3, -.05, 0.0, 127.5];
      c.drawImage(
        cur,
        Offset.zero,
        Paint()..colorFilter = const ColorFilter.matrix([...hl, ...hl, ...hl, 0, 0, 0, 1, 0]),
      );
      c.drawImage(
        cur,
        Offset.zero,
        Paint()
          ..blendMode = BlendMode.plus
          ..colorFilter = const ColorFilter.matrix([...il, ...il, ...il, 0, 0, 0, 1, 0])
          ..imageFilter = ImageFilter.blur(
            sigmaX: loc * s.width / 2,
            sigmaY: loc * s.width / 2,
            tileMode: TileMode.clamp,
          ),
      );
      c.restore();
      return;
    }
    final sat = v('sat', 1),
        br = v('bright', 1),
        ct = v('contrast', 1),
        hue = v('hue', 0),
        blur = v('blur', 0),
        glow = v('glow', 0);
    final co = m.cos(hue), si = m.sin(hue);
    const lr = .213, lg = .715, lb = .072;
    final h = [
      lr + co * (1 - lr) - si * lr,
      lg - co * lg - si * lg,
      lb - co * lb + si * (1 - lb),
      lr - co * lr + si * .143,
      lg + co * (1 - lg) + si * .14,
      lb - co * lb - si * .283,
      lr - co * lr - si * (1 - lr),
      lg - co * lg + si * lg,
      lb + co * (1 - lb) + si * lb,
    ];
    final mt = <double>[];
    for (var r = 0; r < 3; r++) {
      final l = h[r * 3] + h[r * 3 + 1] + h[r * 3 + 2];
      final w = [lr, lg, lb];
      for (var k = 0; k < 3; k++) {
        mt.add((l * w[k] * (1 - sat) + h[r * 3 + k] * sat) * br * ct);
      }
      mt
        ..add(0)
        ..add(127.5 * (1 - ct));
    }
    mt.addAll([0, 0, 0, 1, 0]);
    final p = Paint()..colorFilter = ColorFilter.matrix(mt);
    if (blur > 0)
      p.imageFilter = ImageFilter.blur(
        sigmaX: blur * s.width / 2,
        sigmaY: blur * s.width / 2,
        tileMode: TileMode.clamp,
      );
    c.drawImage(cur, Offset.zero, p);
    if (g['tint'] != null)
      c.drawRect(
        Offset.zero & s,
        Paint()
          ..color = col(g['tint']).withValues(alpha: v('mix', .3).clamp(0, 1))
          ..blendMode = g['tintMode'] == null ? BlendMode.softLight : mode(g['tintMode']),
      );
    if (g['tint'] != null)
      c.drawRect(
        Offset.zero & s,
        Paint()
          ..color = col(g['tint']).withValues(alpha: v('mix', .3).clamp(0, 1))
          ..blendMode = BlendMode.color,
      );
    if (glow > 0)
      c.drawImage(
        cur,
        Offset.zero,
        Paint()
          ..blendMode = BlendMode.screen
          ..color = Color.fromRGBO(0, 0, 0, glow.clamp(0, 1) * .6)
          ..imageFilter = ImageFilter.blur(sigmaX: 14, sigmaY: 14, tileMode: TileMode.clamp),
      );
    final gr = v('grain', 0);
    if (gr > 0)
      c.drawRect(
        Offset.zero & s,
        Paint()
          ..blendMode = BlendMode.overlay
          ..color = Color.fromRGBO(0, 0, 0, gr.clamp(0, 1))
          ..shader = ImageShader(
            noise,
            TileMode.repeated,
            TileMode.repeated,
            Float64List.fromList([
              1,
              0,
              0,
              0,
              0,
              1,
              0,
              0,
              0,
              0,
              1,
              0,
              (e['t']! * 977) % 97,
              (e['t']! * 613) % 89,
              0,
              1,
            ]),
          ),
      );
    final vg = v('vignette', 0);
    if (vg > 0)
      c.drawRect(
        Offset.zero & s,
        Paint()
          ..shader = ui.Gradient.radial(
            s.center(Offset.zero),
            s.height * .62,
            [const Color(0x00000000), Color.fromRGBO(0, 0, 0, vg.clamp(0, 1) * .85)],
            [.45, 1],
          ),
      );
  }

  /// 번지는 색을 도형 비율(타원)에 맞춘다.
  Float64List _ell(Rect b) {
    final l = m.max(b.longestSide, 1e-4), sx = b.width / l, sy = m.max(b.height, 1e-4) / l;
    return Float64List.fromList([
      sx,
      0,
      0,
      0,
      0,
      sy,
      0,
      0,
      0,
      0,
      1,
      0,
      b.center.dx * (1 - sx),
      b.center.dy * (1 - sy),
      0,
      1,
    ]);
  }

  void _label(Canvas c, String t, Color k) {
    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset.zero, width: 1, height: 1),
        const Radius.circular(.12),
      ),
      Paint()..color = k.withValues(alpha: .35),
    );
    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset.zero, width: 1, height: 1),
        const Radius.circular(.12),
      ),
      Paint()
        ..color = k
        ..style = PaintingStyle.stroke
        ..strokeWidth = .02,
    );
    final tp = TextPainter(
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
      maxLines: 5,
      ellipsis: '…',
      text: TextSpan(
        text: t,
        style: const TextStyle(fontFamily: 'Pretendard', fontSize: 100, color: Color(0xFFFFFFFF)),
      ),
    )..layout(maxWidth: 850);
    c
      ..save()
      ..scale(.001);
    tp.paint(c, Offset(-tp.width / 2, -tp.height / 2));
    c.restore();
  }

  void _aiTag(Canvas c, String t) {
    final tp = TextPainter(
      textDirection: TextDirection.ltr,
      maxLines: 2,
      ellipsis: '…',
      text: TextSpan(
        text: '찍은 뒤 AI · $t',
        style: const TextStyle(fontFamily: 'Pretendard', fontSize: 17, color: Color(0xFFFFFFFF)),
      ),
    )..layout(maxWidth: s.width - 30);
    c.drawRect(
      Rect.fromLTWH(0, s.height - tp.height - 16, s.width, tp.height + 16),
      Paint()..color = const Color(0xCC000000),
    );
    tp.paint(c, Offset(15, s.height - tp.height - 8));
  }
}

/// 공장 작업 폴더 (factory.py setup 이 채운다).
final String dataDir = Platform.environment['FX_DIR'] ?? '/tmp/fx_factory';
Future<ui.Image> img(String path, [int? w]) async => (await (await ui.instantiateImageCodec(
  File(path).readAsBytesSync(),
  targetWidth: w,
)).getNextFrame()).image;

Future<Face> loadFace(String n) async {
  final j = jsonDecode(File('$dataDir/d/$n.json').readAsStringSync()) as Map;
  final k = jsonDecode(File('$dataDir/canon.json').readAsStringSync()) as Map;
  final w = int.parse(Platform.environment['W'] ?? '512');
  final src = await img('$dataDir/d/$n.png', w);
  final sz = Size(src.width.toDouble(), src.height.toDouble());
  final cv = [
    for (final v in k['v'] as List) [for (final q in v as List) (q as num).toDouble()],
  ];
  List<double> mid(int a, int b) => [for (var i = 0; i < 3; i++) (cv[a][i] + cv[b][i]) / 2];
  final eL = mid(33, 133), eR = mid(362, 263);
  final e = (eR[0] - eL[0]).abs();
  final sg = eR[0] > eL[0] ? 1.0 : -1.0;
  final can = [
    for (final v in cv) [v[0] / e * sg, -(v[1] - eL[1]) / e, (v[2] - eL[2]) / e],
  ];
  return Face(
    src,
    [
      for (final p in (j['pts'] as List).take(468))
        [(p[0] as num) * sz.width, (p[1] as num) * sz.height, (p[2] as num) * sz.width],
    ],
    {
      for (final x in ['bg', 'hair', 'body', 'face', 'clothes', 'person'])
        x: await img('$dataDir/d/${n}_$x.png', w),
    },
    [
      for (final t in k['f'] as List)
        for (final v in t as List) v as int,
    ],
    [
      for (final q in k['uv'] as List) [(q[0] as num).toDouble(), (q[1] as num).toDouble()],
    ],
    sz,
  )..canon = can;
}
