import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_color.dart';
import 'package:material_ui/material_ui.dart';

/// 붉은기 줄이기 (skin.redness, 원본 단계 — 잡티·주름과 같은 자리 live_heal.dart).
///
/// 정해 둔 '좋은 살색'에 맞추지 않는다. 얼굴마다 자기 피부색을 재고, 그보다 붉은 데만 자기 피부색 쪽으로 돌린다.
/// (처음엔 정해 둔 살색으로 돌렸더니 멀쩡한 살이 누레지고 붉은 볼은 그대로였다 — 눈 확인 2026-12-25.)
/// 밝기는 그대로 두고 색만 바꾼다. 필터보다 앞이라 흑백 필터에서도 색이 새지 않는다.
const rednessTool = 'skin.redness';

/// 붉은 자리 지도의 가로·세로 칸 수 (얼굴 네모를 나눈 것).
const _cols = 64;
const _rows = 80;

/// 자기 피부보다 이만큼(OkLab a) 더 붉으면 시작, 이만큼이면 다.
const _from = 0.004;
const _full = 0.022;

/// 막대 끝에서도 색을 다 갈아 끼우지는 않는다 (혈색이 조금은 남아야 살아 있다).
const _most = 0.85;

/// 이보다 적으면 줄일 붉은기가 없는 얼굴 (도구를 숨긴다): 다 붉은 칸으로 친 비율.
const _least = 0.004;

/// 바로 세운 사진 픽셀([rgba], [w]×[h])에서 얼굴 [f] 의 붉은 자리. 없으면 null.
RedMap? redMapIn(Uint8List rgba, int w, int h, FaceGeometry f) {
  if (!f.usable || w <= 0 || h <= 0) return null;
  final oval = _ring(f.oval, 0.97);
  final keepOut = [
    _ring(f.leftEye, 1.5),
    _ring(f.rightEye, 1.5),
    if (f.upperLip.length >= 2 && f.mouth.length >= 2) _ring([...f.upperLip, ...f.mouth], 1.18),
  ];
  var box = Rect.fromPoints(oval.first, oval.first);
  for (final p in oval) {
    box = box.expandToInclude(Rect.fromPoints(p, p));
  }
  box = box.intersect(const Rect.fromLTRB(0, 0, 1, 1));
  if (box.isEmpty) return null;

  // 칸마다 평균 색 (아홉 점).
  final cells = List<({double l, double a, double b, Rgb rgb})?>.filled(_cols * _rows, null);
  for (var j = 0; j < _rows; j++) {
    for (var i = 0; i < _cols; i++) {
      final at = _cell(box, i, j);
      if (!_in(at, oval) || keepOut.any((o) => _in(at, o))) continue;
      var (r, g, b) = (0.0, 0.0, 0.0);
      for (var s = 0; s < 9; s++) {
        final x = ((at.dx + box.width / _cols * ((s % 3) - 1) / 3) * w).floor().clamp(0, w - 1);
        final y = ((at.dy + box.height / _rows * ((s ~/ 3) - 1) / 3) * h).floor().clamp(0, h - 1);
        final k = (y * w + x) * 4;
        r += rgba[k];
        g += rgba[k + 1];
        b += rgba[k + 2];
      }
      final rgb = (r: r / 2295, g: g / 2295, b: b / 2295);
      final c = srgbToOkLch(rgb);
      final hr = c.h * math.pi / 180;
      cells[j * _cols + i] = (l: c.l, a: c.c * math.cos(hr), b: c.c * math.sin(hr), rgb: rgb);
    }
  }
  final all = cells.nonNulls.toList();
  if (all.length < 200) return null;
  double mid(Iterable<double> v) => ([...v]..sort())[v.length ~/ 2];
  // 자기 피부: 얼굴 안에서 가운데 밝기보다 많이 어둡지 않은 칸들 (머리카락·그늘 빼기)의 가운데 색.
  final light = mid(all.map((c) => c.l));
  final skin = [
    for (final c in all)
      if (c.l > light - 0.10 && c.a > 0) c,
  ];
  if (skin.length < 120) return null;
  // 볼 전체가 붉은 얼굴도 있어서 가운데보다 덜 붉은 쪽을 기준으로.
  final own = [...skin.map((c) => c.a)]..sort();
  final base = own[(own.length * 0.25).floor()];
  final calm = [
    for (final c in skin)
      if ((c.a - base).abs() < _from) c.rgb,
  ];
  if (calm.isEmpty) return null;
  final tone = (
    r: mid(calm.map((c) => c.r)),
    g: mid(calm.map((c) => c.g)),
    b: mid(calm.map((c) => c.b)),
  );

  final alpha = Uint8List(_cols * _rows);
  var sum = 0.0;
  for (var k = 0; k < cells.length; k++) {
    final c = cells[k];
    if (c == null) continue;
    // 어두운 붉은색은 머리카락·콧구멍이다.
    final lit = smoothstep(light - 0.22, light - 0.12, c.l);
    final v = smoothstep(_from, _full, c.a - base) * lit;
    alpha[k] = (v * 255).round();
    sum += v;
  }
  if (sum < _least * all.length) return null;
  return RedMap(
    box,
    _cols,
    _rows,
    _soften(alpha),
    Color.from(alpha: 1, red: tone.r, green: tone.g, blue: tone.b),
  );
}

/// 칸 경계가 안 보이게 이웃과 섞는다 (가장자리·눈·입 둘레는 저절로 옅어진다).
Uint8List _soften(Uint8List a) {
  var from = a;
  for (var pass = 0; pass < 2; pass++) {
    final out = Uint8List(a.length);
    for (var j = 0; j < _rows; j++) {
      for (var i = 0; i < _cols; i++) {
        var (sum, n) = (0, 0);
        for (var y = j - 1; y <= j + 1; y++) {
          for (var x = i - 1; x <= i + 1; x++) {
            n++;
            if (x >= 0 && y >= 0 && x < _cols && y < _rows) sum += from[y * _cols + x];
          }
        }
        out[j * _cols + i] = sum ~/ n;
      }
    }
    from = out;
  }
  return from;
}

Offset _cell(Rect box, int i, int j) =>
    Offset(box.left + box.width * (i + 0.5) / _cols, box.top + box.height * (j + 0.5) / _rows);

/// 순서를 믿지 않는 점들 → 가운데에서 본 각도로 세우고 [grow] 배.
List<Offset> _ring(List<Offset> ps, double grow) {
  final c = FaceGeometry.meanOf(ps);
  final sorted = [...ps]..sort((a, b) => (a - c).direction.compareTo((b - c).direction));
  return [for (final p in sorted) c + (p - c) * grow];
}

bool _in(Offset p, List<Offset> poly) {
  var inside = false;
  for (var i = 0, j = poly.length - 1; i < poly.length; j = i++) {
    final (a, b) = (poly[i], poly[j]);
    if ((a.dy > p.dy) != (b.dy > p.dy) &&
        p.dx < (b.dx - a.dx) * (p.dy - a.dy) / (b.dy - a.dy) + a.dx) {
      inside = !inside;
    }
  }
  return inside;
}

/// [m] 의 붉은 자리를 그 사람 피부색 쪽으로 ([size] = 원본 그림 크기, [amount] 0~1). 밝기는 그대로, 색만.
void paintCalm(Canvas canvas, Size size, RedMap m, double amount) {
  if (amount <= 0) return;
  final box = Rect.fromLTRB(
    m.box.left * size.width,
    m.box.top * size.height,
    m.box.right * size.width,
    m.box.bottom * size.height,
  );
  // 칸 가운데를 꼭짓점으로 하는 그물: 사이는 그래픽 칩이 부드럽게 이어 준다 (그림 파일을 만들지 않고 바로).
  final points = Float32List(m.cols * m.rows * 2);
  final colors = Int32List(m.cols * m.rows);
  final rgb = m.tone.toARGB32() & 0xFFFFFF;
  for (var j = 0; j < m.rows; j++) {
    for (var i = 0; i < m.cols; i++) {
      final k = j * m.cols + i;
      points[k * 2] = box.left + box.width * (i + 0.5) / m.cols;
      points[k * 2 + 1] = box.top + box.height * (j + 0.5) / m.rows;
      colors[k] = ((m.alpha[k] * amount * _most).round() << 24) | rgb;
    }
  }
  final index = Uint16List((m.cols - 1) * (m.rows - 1) * 6);
  var n = 0;
  for (var j = 0; j < m.rows - 1; j++) {
    for (var i = 0; i < m.cols - 1; i++) {
      final a = j * m.cols + i;
      final b = a + m.cols;
      for (final v in [a, a + 1, b, a + 1, b + 1, b]) {
        index[n++] = v;
      }
    }
  }
  final mesh = ui.Vertices.raw(ui.VertexMode.triangles, points, colors: colors, indices: index);
  canvas
    ..saveLayer(box, Paint()..blendMode = BlendMode.color)
    ..drawVertices(mesh, BlendMode.dst, Paint())
    ..restore();
  mesh.dispose();
}
