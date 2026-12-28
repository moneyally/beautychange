import 'dart:typed_data';

import 'package:edit_core/src/lut/color.dart';
import 'package:image/image.dart' as img;

/// 3D LUT. 입력·출력 모두 감마가 적용된 sRGB 0~1.
///
/// PNG 배치 (앱 셰이더와 같다): 너비 size², 높이 size.
///   x = r + b × size, y = g   (r 이 가장 빨리 바뀐다)
class Lut3D {
  new(this.size, this.data) : assert(data.length == size * size * size * 3, 'data length');

  factory identity(int size) => Lut3D.generate(size, (c) => c);

  factory generate(int size, Rgb Function(Rgb input) f) {
    final data = Float64List(size * size * size * 3);
    final n = size - 1;
    for (var b = 0; b < size; b++) {
      for (var g = 0; g < size; g++) {
        for (var r = 0; r < size; r++) {
          final o = clampRgb(f((r: r / n, g: g / n, b: b / n)));
          final i = ((b * size + g) * size + r) * 3;
          data[i] = o.r;
          data[i + 1] = o.g;
          data[i + 2] = o.b;
        }
      }
    }
    return Lut3D(size, data);
  }

  /// PNG 에서 읽는다. 배치가 맞지 않으면 FormatException.
  factory fromPng(List<int> bytes) {
    final image = img.decodePng(Uint8List.fromList(bytes));
    if (image == null) throw const FormatException('PNG 를 읽을 수 없어요');
    final size = image.height;
    if (image.width != size * size) {
      throw FormatException(
        'LUT PNG 는 ${size * size}×$size 여야 해요 (지금 ${image.width}×${image.height})',
      );
    }
    final data = Float64List(size * size * size * 3);
    for (var b = 0; b < size; b++) {
      for (var g = 0; g < size; g++) {
        for (var r = 0; r < size; r++) {
          final px = image.getPixel(r + b * size, g);
          final i = ((b * size + g) * size + r) * 3;
          data[i] = px.rNormalized.toDouble();
          data[i + 1] = px.gNormalized.toDouble();
          data[i + 2] = px.bNormalized.toDouble();
        }
      }
    }
    return Lut3D(size, data)..bitsPerChannel = image.bitsPerChannel;
  }

  final int size;
  final Float64List data;

  /// 읽어 온 PNG 의 채널 비트 수 (만든 LUT 는 16).
  int bitsPerChannel = 16;

  Rgb at(int r, int g, int b) {
    final i = ((b * size + g) * size + r) * 3;
    return (r: data[i], g: data[i + 1], b: data[i + 2]);
  }

  /// 사면체 보간. 앱 셰이더(lut_tetra.glsl)와 같은 식이다.
  Rgb sample(Rgb c) {
    final n = size - 1;
    final fr = c.r.clamp(0.0, 1.0) * n;
    final fg = c.g.clamp(0.0, 1.0) * n;
    final fb = c.b.clamp(0.0, 1.0) * n;
    final r0 = fr.floor().clamp(0, n - 1);
    final g0 = fg.floor().clamp(0, n - 1);
    final b0 = fb.floor().clamp(0, n - 1);
    final dr = fr - r0;
    final dg = fg - g0;
    final db = fb - b0;
    final c000 = at(r0, g0, b0);
    final c111 = at(r0 + 1, g0 + 1, b0 + 1);
    Rgb mix4(Rgb a, Rgb b1, Rgb b2, Rgb d, double w0, double w1, double w2, double w3) => (
      r: a.r * w0 + b1.r * w1 + b2.r * w2 + d.r * w3,
      g: a.g * w0 + b1.g * w1 + b2.g * w2 + d.g * w3,
      b: a.b * w0 + b1.b * w1 + b2.b * w2 + d.b * w3,
    );
    if (dr >= dg) {
      if (dg >= db) {
        return mix4(
          c000,
          at(r0 + 1, g0, b0),
          at(r0 + 1, g0 + 1, b0),
          c111,
          1 - dr,
          dr - dg,
          dg - db,
          db,
        );
      } else if (dr >= db) {
        return mix4(
          c000,
          at(r0 + 1, g0, b0),
          at(r0 + 1, g0, b0 + 1),
          c111,
          1 - dr,
          dr - db,
          db - dg,
          dg,
        );
      }
      return mix4(
        c000,
        at(r0, g0, b0 + 1),
        at(r0 + 1, g0, b0 + 1),
        c111,
        1 - db,
        db - dr,
        dr - dg,
        dg,
      );
    }
    if (db > dg) {
      return mix4(
        c000,
        at(r0, g0, b0 + 1),
        at(r0, g0 + 1, b0 + 1),
        c111,
        1 - db,
        db - dg,
        dg - dr,
        dr,
      );
    } else if (db > dr) {
      return mix4(
        c000,
        at(r0, g0 + 1, b0),
        at(r0, g0 + 1, b0 + 1),
        c111,
        1 - dg,
        dg - db,
        db - dr,
        dr,
      );
    }
    return mix4(
      c000,
      at(r0, g0 + 1, b0),
      at(r0 + 1, g0 + 1, b0),
      c111,
      1 - dg,
      dg - dr,
      dr - db,
      db,
    );
  }

  /// 다른 크기로 다시 뽑는다 (.cube 가져오기).
  Lut3D resample(int newSize) => newSize == size ? this : Lut3D.generate(newSize, sample);

  /// 16비트 RGB PNG (밴딩 방지, 설계서 19.4).
  List<int> toPng() {
    final image = img.Image(width: size * size, height: size, format: img.Format.uint16);
    for (var b = 0; b < size; b++) {
      for (var g = 0; g < size; g++) {
        for (var r = 0; r < size; r++) {
          final o = at(r, g, b);
          image.setPixelRgb(
            r + b * size,
            g,
            (o.r * 65535).round(),
            (o.g * 65535).round(),
            (o.b * 65535).round(),
          );
        }
      }
    }
    return img.encodePng(image, level: 9);
  }
}

/// Adobe/Resolve .cube 3D LUT 를 읽는다. DOMAIN 은 0~1 만 지원한다.
Lut3D parseCube(String text) {
  int? size;
  final values = <double>[];
  for (final raw in text.split('\n')) {
    final line = raw.trim();
    if (line.isEmpty || line.startsWith('#') || line.startsWith('TITLE')) continue;
    if (line.startsWith('LUT_3D_SIZE')) {
      size = int.parse(line.split(RegExp(r'\s+'))[1]);
      continue;
    }
    if (line.startsWith('LUT_1D_SIZE')) throw const FormatException('1D LUT 는 지원하지 않아요');
    if (line.startsWith('DOMAIN_MIN') || line.startsWith('DOMAIN_MAX')) {
      final parts = line.split(RegExp(r'\s+')).skip(1).map(double.parse).toList();
      final expected = line.startsWith('DOMAIN_MIN') ? 0.0 : 1.0;
      if (parts.any((v) => v != expected)) throw const FormatException('DOMAIN 은 0~1 이어야 해요');
      continue;
    }
    if (RegExp('^[A-Z_]+').hasMatch(line)) continue; // 다른 키워드는 무시
    final parts = line.split(RegExp(r'\s+'));
    if (parts.length != 3) throw FormatException('값 줄은 숫자 3개여야 해요: $line');
    values.addAll(parts.map(double.parse));
  }
  if (size == null) throw const FormatException('LUT_3D_SIZE 가 없어요');
  if (values.length != size * size * size * 3) {
    throw FormatException('값이 ${values.length ~/ 3}개예요 (${size * size * size}개 필요)');
  }
  return Lut3D(size, Float64List.fromList([for (final v in values) v.clamp(0.0, 1.0)]));
}
