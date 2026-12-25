import 'dart:math' as math;
import 'dart:typed_data';

import 'package:beautychange/features/id_photo/person_mask.dart';
import 'package:edit_core/edit_core.dart';
import 'package:image/image.dart' as img;

/// 증명사진 픽셀 일 (전부 순수 함수 — 별도 Isolate 에서 돌린다).

/// 반지름 [r] 상자 평균 (가장자리는 있는 칸만). 한 칸에 몇 번 안 더하므로 반지름과 상관없이 빠르다.
Float32List boxMean(Float32List src, int w, int h, int r) {
  final tmp = Float32List(src.length);
  final out = Float32List(src.length);
  for (var y = 0; y < h; y++) {
    var sum = 0.0;
    var n = 0;
    final row = y * w;
    for (var x = 0; x < math.min(r, w); x++) {
      sum += src[row + x];
      n++;
    }
    for (var x = 0; x < w; x++) {
      if (x + r < w) {
        sum += src[row + x + r];
        n++;
      }
      if (x - r - 1 >= 0) {
        sum -= src[row + x - r - 1];
        n--;
      }
      tmp[row + x] = sum / n;
    }
  }
  for (var x = 0; x < w; x++) {
    var sum = 0.0;
    var n = 0;
    for (var y = 0; y < math.min(r, h); y++) {
      sum += tmp[y * w + x];
      n++;
    }
    for (var y = 0; y < h; y++) {
      if (y + r < h) {
        sum += tmp[(y + r) * w + x];
        n++;
      }
      if (y - r - 1 >= 0) {
        sum -= tmp[(y - r - 1) * w + x];
        n--;
      }
      out[y * w + x] = sum / n;
    }
  }
  return out;
}

double _luma(Uint8List px, int i) => (px[i] * 0.299 + px[i + 1] * 0.587 + px[i + 2] * 0.114) / 255;

/// 거친 사람 지도를 사진 밝기의 경계에 맞춰 다듬는다 (guided filter, He·Sun·Tang 2010).
/// 지도는 256칸짜리라 그대로 쓰면 어깨·머리카락 둘레가 뭉개진다.
/// [radius] 를 안 주면 지도 한 칸 반쯤, [eps] 가 작을수록 가는 결(머리카락)을 따라간다.
/// [from] 아래는 0, [to] 위는 1 로 조인다.
Float32List refineMask(
  PersonMask mask,
  Uint8List rgba,
  int w,
  int h, {
  int? radius,
  double eps = 1e-3,
  double from = 0.12,
  double to = 0.88,
}) {
  final n = w * h;
  final guide = Float32List(n);
  final p = Float32List(n);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final i = y * w + x;
      guide[i] = _luma(rgba, i * 4);
      p[i] = mask.at((x + 0.5) / w, (y + 0.5) / h);
    }
  }
  // 지도 한 칸 반쯤의 반지름: 지도가 틀릴 수 있는 폭만큼만 사진을 믿는다.
  final r = math.max(2, radius ?? (1.5 * math.max(w / mask.width, h / mask.height)).round());
  Float32List mul(Float32List a, Float32List b) {
    final o = Float32List(n);
    for (var i = 0; i < n; i++) {
      o[i] = a[i] * b[i];
    }
    return o;
  }

  final mI = boxMean(guide, w, h, r);
  final mP = boxMean(p, w, h, r);
  final mIP = boxMean(mul(guide, p), w, h, r);
  final mII = boxMean(mul(guide, guide), w, h, r);
  final a = Float32List(n);
  final b = Float32List(n);
  for (var i = 0; i < n; i++) {
    final v = mII[i] - mI[i] * mI[i];
    a[i] = (mIP[i] - mI[i] * mP[i]) / (v + eps);
    b[i] = mP[i] - a[i] * mI[i];
  }
  final mA = boxMean(a, w, h, r);
  final mB = boxMean(b, w, h, r);
  final out = Float32List(n);
  for (var i = 0; i < n; i++) {
    final q = mA[i] * guide[i] + mB[i];
    // 양 끝을 조인다: 배경에 남는 옅은 얼룩과 몸 안의 옅은 구멍을 없앤다.
    out[i] = ((q - from) / (to - from)).clamp(0.0, 1.0);
  }
  return out;
}

/// 배경을 [color] (0xRRGGBB) 로. 둘레 픽셀에 섞인 옛 배경색을 새 색으로 바꿔 넣어 테두리가 안 남는다:
/// 보이는 색 = 사람·a + 옛배경·(1-a) → 새 색 = 보이는 색 + (1-a)·(새배경 - 옛배경).
///
/// 옛 배경이 어수선하면(꽃·간판) 옛 배경색을 한 색으로 어림할 수 없다 → 그 둘레만 경계를 안쪽으로 조인다.
Uint8List replaceBackground(Uint8List rgba, int w, int h, Float32List alpha, int color) {
  final n = w * h;
  final r = math.max(4, math.max(w, h) ~/ 40);
  final weight = Float32List(n);
  final l1 = Float32List(n);
  final l2 = Float32List(n);
  for (var i = 0; i < n; i++) {
    if (alpha[i] >= 0.02) continue;
    final l = _luma(rgba, i * 4);
    weight[i] = 1;
    l1[i] = l;
    l2[i] = l * l;
  }
  final mW = boxMean(weight, w, h, r);
  final m1 = boxMean(l1, w, h, r);
  final m2 = boxMean(l2, w, h, r);
  final a2 = Float32List(n);
  for (var i = 0; i < n; i++) {
    final a = alpha[i];
    if (a <= 0 || a >= 1 || mW[i] <= 0.01) {
      a2[i] = a;
      continue;
    }
    final mean = m1[i] / mW[i];
    final spread = math.sqrt(math.max(0, m2[i] / mW[i] - mean * mean));
    // 고른 벽 0.02 안팎, 꽃나무 0.15 이상.
    final busy = ((spread - 0.04) / 0.08).clamp(0.0, 1.0);
    a2[i] = ((a - 0.55 * busy) / (1 - 0.55 * busy)).clamp(0.0, 1.0);
  }
  final out = Uint8List(n * 4);
  for (var c = 0; c < 3; c++) {
    final next = (color >> (16 - 8 * c)) & 0xFF;
    final ch = Float32List(n);
    for (var i = 0; i < n; i++) {
      ch[i] = weight[i] * rgba[i * 4 + c];
    }
    final m = boxMean(ch, w, h, r);
    for (var i = 0; i < n; i++) {
      final a = a2[i];
      final now = rgba[i * 4 + c].toDouble();
      final double v;
      if (a <= 0) {
        v = next.toDouble();
      } else if (a >= 1) {
        v = now;
      } else if (mW[i] > 0.01) {
        v = now + (1 - a) * (next - m[i] / mW[i]);
      } else {
        // 가까이에 옛 배경이 없으면 (몸 안쪽) 그냥 섞는다.
        v = now * a + next * (1 - a);
      }
      out[i * 4 + c] = v.round().clamp(0, 255);
    }
  }
  for (var i = 0; i < n; i++) {
    out[i * 4 + 3] = 255;
  }
  return out;
}

/// [crop] 안에서 사람이 아닌 곳의 밝기 (제출용 규격 검사). 잴 곳이 거의 없으면 null.
IdBackground? measureBackground(Uint8List rgba, int w, int h, PersonMask mask, IdCrop crop) {
  var n = 0;
  var low = 0.0;
  var sum = 0.0;
  var sq = 0.0;
  final step = math.max(1, crop.width ~/ 200);
  var seen = 0;
  for (var y = math.max(0, crop.top.ceil()); y < math.min(h, crop.bottom); y += step) {
    for (var x = math.max(0, crop.left.ceil()); x < math.min(w, crop.right); x += step) {
      seen++;
      if (mask.at((x + 0.5) / w, (y + 0.5) / h) > 0.03) continue;
      final i = (y * w + x) * 4;
      final l = _luma(rgba, i) * 255;
      n++;
      low += math.min(rgba[i], math.min(rgba[i + 1], rgba[i + 2]));
      sum += l;
      sq += l * l;
    }
  }
  if (n < seen * 0.03 || n < 20) return null;
  final mean = sum / n;
  return IdBackground(mean: low / n, spread: math.sqrt(math.max(0, sq / n - mean * mean)));
}

/// JPEG 머리(JFIF)에 인치당 점을 적는다 — 인화점·접수 화면이 실제 크기를 안다.
Uint8List withJpegDpi(Uint8List jpg, int dpi) {
  if (jpg.length < 4 || jpg[0] != 0xFF || jpg[1] != 0xD8) return jpg;
  final hi = dpi >> 8;
  final lo = dpi & 0xFF;
  if (jpg.length > 18 && jpg[2] == 0xFF && jpg[3] == 0xE0 && jpg[6] == 0x4A && jpg[7] == 0x46) {
    return Uint8List.fromList(jpg)
      ..[13] = 1
      ..[14] = hi
      ..[15] = lo
      ..[16] = hi
      ..[17] = lo;
  }
  final app0 = [0xFF, 0xE0, 0, 16, 0x4A, 0x46, 0x49, 0x46, 0, 1, 1, 1, hi, lo, hi, lo, 0, 0];
  return Uint8List.fromList([...jpg.take(2), ...app0, ...jpg.skip(2)]);
}

/// [maxKb] 안에 드는 가장 좋은 화질의 JPEG (0 = 제한 없음). 아무리 낮춰도 안 되면 null.
Uint8List? encodeIdJpeg(Uint8List rgba, int w, int h, {required int dpi, int maxKb = 0}) {
  final image = img.Image.fromBytes(width: w, height: h, bytes: rgba.buffer, numChannels: 4);
  Uint8List at(int q) => withJpegDpi(img.encodeJpg(image, quality: q), dpi);
  final best = at(95);
  final limit = maxKb * 1024;
  if (limit == 0 || best.length <= limit) return best;
  var low = 40;
  var high = 94;
  Uint8List? found;
  while (low <= high) {
    final q = (low + high) ~/ 2;
    final bytes = at(q);
    if (bytes.length <= limit) {
      found = bytes;
      low = q + 1;
    } else {
      high = q - 1;
    }
  }
  return found;
}

/// 인화용 한 장: 흰 종이에 같은 사진 여러 장. [rgba] 는 규격 크기 그대로의 사진.
({Uint8List rgba, int width, int height}) printSheet(IdSheet s, Uint8List rgba, int w, int h) {
  final out = Uint8List(s.width * s.height * 4)..fillRange(0, s.width * s.height * 4, 255);
  for (final cell in s.cells) {
    for (var y = 0; y < s.cellHeight; y++) {
      for (var x = 0; x < s.cellWidth; x++) {
        // 눕힐 때는 시계 방향 90도.
        final (sx, sy) = s.turned ? (y, h - 1 - x) : (x, y);
        final from = (sy * w + sx) * 4;
        final to = ((cell.top + y) * s.width + cell.left + x) * 4;
        out[to] = rgba[from];
        out[to + 1] = rgba[from + 1];
        out[to + 2] = rgba[from + 2];
      }
    }
  }
  return (rgba: out, width: s.width, height: s.height);
}
