import 'dart:math' as math;

/// 0~1 RGB. 감마가 적용된 sRGB 값.
typedef Rgb = ({double r, double g, double b});

double srgbToLinear(double c) =>
    c <= 0.04045 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();

double linearToSrgb(double c) {
  if (c <= 0) return 0;
  if (c >= 1) return 1;
  return c <= 0.0031308 ? c * 12.92 : 1.055 * math.pow(c, 1 / 2.4) - 0.055;
}

Rgb toLinear(Rgb c) => (r: srgbToLinear(c.r), g: srgbToLinear(c.g), b: srgbToLinear(c.b));

Rgb toSrgb(Rgb c) => (r: linearToSrgb(c.r), g: linearToSrgb(c.g), b: linearToSrgb(c.b));

Rgb clampRgb(Rgb c) => (r: c.r.clamp(0.0, 1.0), g: c.g.clamp(0.0, 1.0), b: c.b.clamp(0.0, 1.0));

Rgb hexRgb(String hex) {
  final v = int.parse(hex.replaceFirst('#', ''), radix: 16);
  return (r: ((v >> 16) & 255) / 255, g: ((v >> 8) & 255) / 255, b: (v & 255) / 255);
}

/// Rec.709 휘도 (선형 RGB 입력).
double luma(Rgb lin) => 0.2126 * lin.r + 0.7152 * lin.g + 0.0722 * lin.b;

// ───── CIE Lab (D65) ─────

typedef Lab = ({double l, double a, double b});

Lab srgbToLab(Rgb c) {
  final lin = toLinear(c);
  final x = (0.4124564 * lin.r + 0.3575761 * lin.g + 0.1804375 * lin.b) / 0.95047;
  final y = 0.2126729 * lin.r + 0.7151522 * lin.g + 0.0721750 * lin.b;
  final z = (0.0193339 * lin.r + 0.1191920 * lin.g + 0.9503041 * lin.b) / 1.08883;
  double f(double t) =>
      t > 216 / 24389 ? math.pow(t, 1 / 3).toDouble() : (24389 / 27 * t + 16) / 116;
  final fx = f(x);
  final fy = f(y);
  final fz = f(z);
  return (l: 116 * fy - 16, a: 500 * (fx - fy), b: 200 * (fy - fz));
}

/// CIEDE2000 색차 (Sharma 2005 구현).
double deltaE2000(Lab x, Lab y) {
  const rad = math.pi / 180;
  final c1 = math.sqrt(x.a * x.a + x.b * x.b);
  final c2 = math.sqrt(y.a * y.a + y.b * y.b);
  final cBar = (c1 + c2) / 2;
  final g = 0.5 * (1 - math.sqrt(math.pow(cBar, 7) / (math.pow(cBar, 7) + math.pow(25, 7))));
  final a1 = (1 + g) * x.a;
  final a2 = (1 + g) * y.a;
  final c1p = math.sqrt(a1 * a1 + x.b * x.b);
  final c2p = math.sqrt(a2 * a2 + y.b * y.b);
  double hue(double b, double a) {
    if (a == 0 && b == 0) return 0;
    final h = math.atan2(b, a) / rad;
    return h < 0 ? h + 360 : h;
  }

  final h1 = hue(x.b, a1);
  final h2 = hue(y.b, a2);
  final dL = y.l - x.l;
  final dC = c2p - c1p;
  var dh = 0.0;
  if (c1p * c2p != 0) {
    dh = h2 - h1;
    if (dh > 180) dh -= 360;
    if (dh < -180) dh += 360;
  }
  final dH = 2 * math.sqrt(c1p * c2p) * math.sin(dh * rad / 2);
  final lBar = (x.l + y.l) / 2;
  final cBarP = (c1p + c2p) / 2;
  var hBar = h1 + h2;
  if (c1p * c2p != 0) {
    if ((h1 - h2).abs() <= 180) {
      hBar = (h1 + h2) / 2;
    } else {
      hBar = h1 + h2 < 360 ? (h1 + h2 + 360) / 2 : (h1 + h2 - 360) / 2;
    }
  }
  final t =
      1 -
      0.17 * math.cos((hBar - 30) * rad) +
      0.24 * math.cos(2 * hBar * rad) +
      0.32 * math.cos((3 * hBar + 6) * rad) -
      0.20 * math.cos((4 * hBar - 63) * rad);
  final dTheta = 30 * math.exp(-math.pow((hBar - 275) / 25, 2));
  final rc = 2 * math.sqrt(math.pow(cBarP, 7) / (math.pow(cBarP, 7) + math.pow(25, 7)));
  final sl = 1 + 0.015 * math.pow(lBar - 50, 2) / math.sqrt(20 + math.pow(lBar - 50, 2));
  final sc = 1 + 0.045 * cBarP;
  final sh = 1 + 0.015 * cBarP * t;
  final rt = -math.sin(2 * dTheta * rad) * rc;
  return math.sqrt(
    math.pow(dL / sl, 2) + math.pow(dC / sc, 2) + math.pow(dH / sh, 2) + rt * (dC / sc) * (dH / sh),
  );
}

// ───── HSV ─────

typedef Hsv = ({double h, double s, double v});

Hsv rgbToHsv(Rgb c) {
  final mx = math.max(c.r, math.max(c.g, c.b));
  final mn = math.min(c.r, math.min(c.g, c.b));
  final d = mx - mn;
  var h = 0.0;
  if (d > 0) {
    if (mx == c.r) {
      h = 60 * (((c.g - c.b) / d) % 6);
    } else if (mx == c.g) {
      h = 60 * ((c.b - c.r) / d + 2);
    } else {
      h = 60 * ((c.r - c.g) / d + 4);
    }
  }
  if (h < 0) h += 360;
  return (h: h, s: mx == 0 ? 0 : d / mx, v: mx);
}

/// 두 색상 각도의 부호 있는 차 (-180~180).
double hueDelta(double from, double to) {
  var d = to - from;
  while (d > 180) {
    d -= 360;
  }
  while (d < -180) {
    d += 360;
  }
  return d;
}

// ───── OkLab / OkLCh (지각 균등, 피부 보호에 쓴다) ─────

typedef OkLch = ({double l, double c, double h});

OkLch srgbToOkLch(Rgb c) {
  final lin = toLinear(c);
  final l = math.pow(0.4122214708 * lin.r + 0.5363325363 * lin.g + 0.0514459929 * lin.b, 1 / 3);
  final m = math.pow(0.2119034982 * lin.r + 0.6806995451 * lin.g + 0.1073969566 * lin.b, 1 / 3);
  final s = math.pow(0.0883024619 * lin.r + 0.2817188376 * lin.g + 0.6299787005 * lin.b, 1 / 3);
  final okL = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s;
  final okA = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s;
  final okB = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s;
  final h = math.atan2(okB, okA) * 180 / math.pi;
  return (l: okL, c: math.sqrt(okA * okA + okB * okB), h: h < 0 ? h + 360 : h);
}

Rgb okLchToSrgb(OkLch v) {
  final hr = v.h * math.pi / 180;
  final a = v.c * math.cos(hr);
  final b = v.c * math.sin(hr);
  final l = math.pow(v.l + 0.3963377774 * a + 0.2158037573 * b, 3).toDouble();
  final m = math.pow(v.l - 0.1055613458 * a - 0.0638541728 * b, 3).toDouble();
  final s = math.pow(v.l - 0.0894841775 * a - 1.2914855480 * b, 3).toDouble();
  return toSrgb((
    r: 4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
    g: -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
    b: -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s,
  ));
}

double smoothstep(double e0, double e1, double x) {
  final t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}
