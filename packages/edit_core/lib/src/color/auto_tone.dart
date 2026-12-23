import 'dart:math' as math;
import 'dart:typed_data';

/// 자동 보정 (`adjust.auto`, macro): 줄인 사진 한 장을 보고 `adjust.basic` 값을 만든다 (ADR 0033).
///
/// 순수 계산이라 미리보기·저장·시험이 같은 값을 얻는다. 식의 근거는
/// `docs/research/engine_color_overlay_2026-12-23.md` 3절 (밝기 분위수 → 노출·대비, 회색 후보 → 색온도·색조).
/// 값의 뜻은 앱 `adjustMatrix`·톤 셰이더와 같다: 노출 = sRGB 에 2^(e/50), 대비 = 1 + c/50·0.6 배,
/// 색온도 = 빨강 +t·파랑 −t (t = 값/50·20, 0~255), 색조 = 초록 −값/50·15, 밝은 곳·어두운 곳 = 밝기² 비례로 더함.
abstract final class AutoTone {
  /// 자동 보정이 정하는 `adjust.basic` 값 (나머지 값은 사용자가 둔 그대로 둔다).
  static const keys = ['exposure', 'contrast', 'highlights', 'shadows', 'temperature', 'tint'];

  /// 중간 밝기 목표 (sRGB 밝기). 얼굴 칸을 주면 얼굴 밝기를 [faceTarget] 에 맞춘다.
  static const target = 0.46;
  static const faceTarget = 0.6;

  /// 값마다 넘지 않는 크기 — 자동이 사진을 망가뜨리지 않게 작게 둔다.
  static const maxExposure = 25;
  static const maxContrast = 20;
  static const maxTone = 25;
  static const maxWhite = 15;

  /// 차갑게(색온도 −)·초록 쪽(색조 −)으로는 이만큼까지만 — 따뜻한 분위기를 지우지 않게.
  static const maxCool = 5;

  /// 노출을 이만큼보다 적게 바꿀 거면 안 바꾼다 — 이미 괜찮은 사진을 괜히 만지지 않게.
  static const exposureDeadZone = 6;

  /// 회색 후보가 이만큼 안 되면 색은 건드리지 않는다 (노을·네온·한 가지 색 배경).
  static const minNeutral = 0.05;

  /// [rgba] ([w]×[h], 8비트 RGBA) 를 보고 [keys] 값을 만든다. [focus] 는 얼굴 칸 (0~1, x·y·w·h) — 있으면 그 밝기를 맞춘다.
  /// 그림이 너무 작거나 비면 null.
  static Map<String, int>? analyze(
    Uint8List rgba,
    int w,
    int h, {
    ({double x, double y, double w, double h})? focus,
  }) {
    final n = w * h;
    if (w < 8 || h < 8 || rgba.length < n * 4) return null;
    final hist = List<int>.filled(256, 0);
    final focusHist = List<int>.filled(256, 0);
    var focusN = 0;
    final fx0 = focus == null ? 0 : (focus.x * w).floor();
    final fy0 = focus == null ? 0 : (focus.y * h).floor();
    final fx1 = focus == null ? 0 : ((focus.x + focus.w) * w).ceil();
    final fy1 = focus == null ? 0 : ((focus.y + focus.h) * h).ceil();
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final i = (y * w + x) * 4;
        final l = _luma8(rgba[i], rgba[i + 1], rgba[i + 2]);
        hist[l]++;
        if (focus != null && x >= fx0 && x < fx1 && y >= fy0 && y < fy1) {
          focusHist[l]++;
          focusN++;
        }
      }
    }
    final p005 = _quantile(hist, n, 0.005);
    final p50 = _quantile(hist, n, 0.5);
    final p995 = _quantile(hist, n, 0.995);

    // 원본에서 하얗게 날아간 곳·까맣게 묻힌 곳의 비율 (노출을 바꿔도 되살아나지 않아서 원본으로 센다).
    var clipHi = 0;
    var clipLo = 0;
    for (var v = 0; v < 256; v++) {
      if (v >= 248) clipHi += hist[v];
      if (v <= 7) clipLo += hist[v];
    }
    final fHi = clipHi / n;
    final fLo = clipLo / n;

    // 1. 노출: 중간 밝기를 목표로 (얼굴이 있으면 얼굴 밝기). sRGB 에 곱하는 방식이라 log2 로.
    final useFace = focusN >= n * 0.01;
    final mid = useFace ? _quantile(focusHist, focusN, 0.5) : p50;
    final goal = useFace ? faceTarget : target;
    var exposure = mid <= 0.01
        ? maxExposure.toDouble()
        : (50 * _log2(goal / mid)).clamp(-25.0, 25.0);
    // 일부러 밝게 찍은 사진(화사한 셀카)은 어둡게 하지 않는다 — 하얗게 날아간 곳이 꽤 있을 때만, 그것도 조금만 내린다.
    if (exposure < 0) exposure = fHi > 0.03 ? math.max(exposure, -15) : 0;
    if (exposure.abs() < exposureDeadZone) exposure = 0;
    final ke = math.pow(2, exposure / 50).toDouble();

    // 2. 대비: 노출 뒤 밝기 범위가 꽤 좁을 때만(0.75 미만) 0.9 까지 넓힌다 (최대 20). 보통 사진(범위 0.8~0.95)은 그대로.
    final lo = (p005 * ke).clamp(0.0, 1.0);
    final hi = (p995 * ke).clamp(0.0, 1.0);
    final range = hi - lo;
    final contrast = range < 0.75 && range > 0.05
        ? (50 * (0.9 / range - 1) / 0.6).clamp(0.0, maxContrast.toDouble())
        : 0.0;
    final kc = 1 + contrast / 50 * 0.6;

    // 3. 밝은 곳·어두운 곳: 날아간 곳이 많으면 밝은 곳을 내리고, 묻힌 곳이 많으면 어두운 곳을 올린다.
    final after = ((hi - 0.5) * kc + 0.5).clamp(0.0, 1.0);
    final highlights = fHi > 0.02
        ? -math.min(maxTone.toDouble(), 4 + fHi * 150)
        : (after < 0.9 ? math.min(15, (0.9 - after) * 80) : 0.0);
    final shadows = fLo > 0.02 ? math.min(maxTone.toDouble(), 4 + fLo * 150) : 0.0;

    // 4. 색: 회색에 가까운 곳(피부 빼고)의 평균 빛 색을 Shades-of-Gray(p=6)와 흰 곳(상위 1%) 반반으로 보고 그만큼 되돌린다.
    var temperature = 0.0;
    var tint = 0.0;
    final cand = <int>[];
    for (var i = 0; i < n; i++) {
      final r = rgba[i * 4];
      final g = rgba[i * 4 + 1];
      final b = rgba[i * 4 + 2];
      final l = _luma8(r, g, b) / 255;
      if (l < 0.15 || l > 0.9) continue;
      final mx = math.max(r, math.max(g, b));
      final mn = math.min(r, math.min(g, b));
      if (mx >= 250 || (mx - mn) / mx > 0.3) continue; // 날아간 곳은 빛 색을 알 수 없다
      if (_skin(r, g, b)) continue;
      cand.add(i);
    }
    if (cand.length >= n * minNeutral) {
      final sog = _shadesOfGray(rgba, cand);
      final wp = _whitePatch(rgba, cand);
      final er = (sog.$1 + wp.$1) / 2;
      final eg = (sog.$2 + wp.$2) / 2;
      final eb = (sog.$3 + wp.$3) / 2;
      final gray = (er + eg + eb) / 3;
      if (gray > 0) {
        // 노출·대비 뒤의 색 차이만큼 (더하는 값은 0~255 기준).
        final k = ke * kc * 255;
        final t = (eb - er) * k / 2;
        final gOff = gray * k - eg * k;
        // 파랗게 뜬 것(그늘·형광등)과 초록이 뜬 것은 피부를 탁하게 해서 다 되돌리고, 따뜻한 쪽·분홍 쪽은
        // 일부러 낸 분위기(카페·노을)일 때가 많아 조금만 되돌린다.
        temperature = (t / 20 * 50).clamp(-maxCool.toDouble(), maxWhite.toDouble()) + 3;
        tint = (-gOff / 15 * 50).clamp(-maxCool.toDouble(), maxWhite.toDouble());
      }
    }
    return {
      'exposure': exposure.round(),
      'contrast': contrast.round(),
      'highlights': highlights.round(),
      'shadows': shadows.round(),
      'temperature': temperature.round().clamp(-maxWhite, maxWhite),
      'tint': tint.round(),
    };
  }

  /// [auto] 값을 세기 [amount] (0~100) 만큼 줄여 [base] (지금 `adjust.basic` 값) 위에 얹는다. [keys] 만 바꾼다.
  static Map<String, Object?> apply(Map<String, Object?> base, Map<String, int> auto, int amount) {
    final k = amount.clamp(0, 100) / 100;
    return {...base, for (final key in keys) key: ((auto[key] ?? 0) * k).round()};
  }

  static int _luma8(int r, int g, int b) =>
      (0.2126 * r + 0.7152 * g + 0.0722 * b).round().clamp(0, 255);

  static double _quantile(List<int> hist, int n, double q) {
    final want = q * n;
    var acc = 0;
    for (var v = 0; v < 256; v++) {
      acc += hist[v];
      if (acc >= want && acc > 0) return v / 255;
    }
    return 1;
  }

  static double _log2(double x) => math.log(x) / math.ln2;

  /// 흔한 피부 판정 (빨강 > 초록 > 파랑, 빨강이 파랑보다 꽤 큼) — 피부를 회색 기준에서 뺀다.
  static bool _skin(int r, int g, int b) => r > g && g > b && r - g > 10 && r > b * 1.25;

  static (double, double, double) _shadesOfGray(Uint8List px, List<int> idx) {
    const p = 6.0;
    var r = 0.0;
    var g = 0.0;
    var b = 0.0;
    for (final i in idx) {
      r += math.pow(px[i * 4] / 255, p);
      g += math.pow(px[i * 4 + 1] / 255, p);
      b += math.pow(px[i * 4 + 2] / 255, p);
    }
    final m = idx.length.toDouble();
    return (
      math.pow(r / m, 1 / p).toDouble(),
      math.pow(g / m, 1 / p).toDouble(),
      math.pow(b / m, 1 / p).toDouble(),
    );
  }

  static (double, double, double) _whitePatch(Uint8List px, List<int> idx) {
    final sorted = [...idx]
      ..sort((a, c) {
        final la = _luma8(px[a * 4], px[a * 4 + 1], px[a * 4 + 2]);
        final lc = _luma8(px[c * 4], px[c * 4 + 1], px[c * 4 + 2]);
        return lc != la ? lc.compareTo(la) : a.compareTo(c);
      });
    final top = sorted.take(math.max(1, sorted.length ~/ 100));
    var r = 0.0;
    var g = 0.0;
    var b = 0.0;
    var m = 0;
    for (final i in top) {
      r += px[i * 4] / 255;
      g += px[i * 4 + 1] / 255;
      b += px[i * 4 + 2] / 255;
      m++;
    }
    return (r / m, g / m, b / m);
  }
}
