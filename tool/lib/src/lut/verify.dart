import 'dart:math' as math;

import 'package:bc_tool/src/lut/color.dart';
import 'package:bc_tool/src/lut/lut3d.dart';
import 'package:bc_tool/src/lut/recipe.dart';

/// Monk Skin Tone 10단계 기준색 (Google·Ellis Monk, CC BY 4.0).
/// 1·2·5 는 공개 표와 대조했다. 나머지는 skintone.google 에서 다시 확인할 것 (설계서 23장 미확인 목록).
const monkSkinTones = {
  'mst1': '#F6EDE4',
  'mst2': '#F3E7DB',
  'mst3': '#F7EAD0',
  'mst4': '#EADABA',
  'mst5': '#D7BD96',
  'mst6': '#A07E56',
  'mst7': '#825C43',
  'mst8': '#604134',
  'mst9': '#3A312A',
  'mst10': '#292420',
};

/// ssot/quality_gates.yaml filters 절.
class FilterGates {
  new({
    required this.skinHueRange,
    required this.skinHueShiftMax,
    required this.skinSatChangePctMax,
    required this.skinHighlightLMax,
    required this.grayRampDeltaEMax,
    required this.blackLiftMax,
    this.naturalWhiteDetailMin = 2,
    this.naturalBlackLiftMax = 16,
    this.skinEdgeMask = 0.5,
    this.skinEdgeHueShiftMax = 8,
    this.naturalSkinCategories = const {},
    this.grayRampExemptDeltaEMax = 15,
  });

  factory fromYaml(Map<String, Object?> gates) {
    final f = gates['filters']! as Map<String, Object?>;
    final range = (f['skin_hue_range_deg']! as List<Object?>).cast<num>();
    return FilterGates(
      skinHueRange: (range[0].toDouble(), range[1].toDouble()),
      skinHueShiftMax: (f['skin_hue_shift_deg_max']! as num).toDouble(),
      skinSatChangePctMax: (f['skin_saturation_change_pct_max']! as num).toDouble(),
      skinHighlightLMax: (f['skin_highlight_lstar_max']! as num).toDouble(),
      grayRampDeltaEMax: (f['gray_ramp_delta_e2000_max']! as num).toDouble(),
      blackLiftMax: (f['black_lift_rgb_max']! as num).toDouble(),
      naturalWhiteDetailMin: (f['natural_white_detail_lstar_min']! as num).toDouble(),
      naturalBlackLiftMax: (f['natural_black_lift_rgb_max']! as num).toDouble(),
      skinEdgeMask: (f['skin_edge_mask']! as num).toDouble(),
      skinEdgeHueShiftMax: (f['skin_edge_hue_shift_deg_max']! as num).toDouble(),
      naturalSkinCategories: {...(f['natural_skin_categories']! as List<Object?>).cast<String>()},
      grayRampExemptDeltaEMax: (f['gray_ramp_exempt_delta_e2000_max']! as num).toDouble(),
    );
  }

  final (double, double) skinHueRange;
  final double skinHueShiftMax;
  final double skinSatChangePctMax;
  final double skinHighlightLMax;
  final double grayRampDeltaEMax;
  final double blackLiftMax;

  /// 자연 필터(하이라이트·검정 보호를 구운 것): 흰 옷 결(입력 L* 92 와 99 의 출력 차)이 이만큼은 남아야 한다.
  final double naturalWhiteDetailMin;

  /// 자연 필터: 검정이 뜨는 상한 (0~255). 다른 필터는 [blackLiftMax].
  final double naturalBlackLiftMax;

  /// 얼굴 가장자리 = 피부 마스크가 반쯤 걸린 곳. 피부 보호 세기에 이 값을 곱해 잰다.
  final double skinEdgeMask;

  /// 얼굴이 주인공인 분류([naturalSkinCategories])는 가장자리 피부 색상 이동도 이만큼까지.
  final double skinEdgeHueShiftMax;

  /// 인물·데일리처럼 얼굴이 주인공인 분류. 강도 100% 와 얼굴 가장자리까지 피부 기준을 본다.
  final Set<String> naturalSkinCategories;

  /// 회색 램프 예외(의도한 색조)여도 이보다 크면 실패.
  final double grayRampExemptDeltaEMax;
}

/// 필터 하나의 승인 검사 결과.
class LutReport {
  final List<String> failures = [];
  double worstHueShift = 0;
  double worstSatChangePct = 0;
  double maxSkinL = 0;
  double worstGrayDeltaE = 0;
  double blackLift = 0;

  /// 얼굴 가장자리(마스크 반쯤)의 피부 색상 이동. 얼굴 가운데만 보호가 다 걸려 가운데와 가장자리가 따로 놀면 크다.
  double edgeHueShift = 0;

  /// 보호 없이(얼굴 마스크 밖 몸 피부: 목·팔·손) 피부 색상 이동. 기준은 두지 않고 검사표에 보인다.
  double bareHueShift = 0;

  /// 흰 옷 결: 회색 L* 92 와 99 입력의 출력 L* 차. 날아가면 0 에 가깝다.
  double whiteDetail = 0;

  bool get ok => failures.isEmpty;

  String summary() =>
      '피부 색상 ${worstHueShift.toStringAsFixed(1)}°, 채도 ${worstSatChangePct.toStringAsFixed(1)}%, '
      '가장자리 ${edgeHueShift.toStringAsFixed(1)}°, 보호 없이 ${bareHueShift.toStringAsFixed(1)}°, L* ${maxSkinL.toStringAsFixed(1)}, 회색 ΔE ${worstGrayDeltaE.toStringAsFixed(2)}, '
      '검정 ${blackLift.toStringAsFixed(0)}, 흰 결 ${whiteDetail.toStringAsFixed(1)}';
}

/// [intensity] (0~1) 로 원본과 섞은 결과를 검사한다. 앱의 기본 강도로 부른다.
LutReport verifyLut(
  Lut3D lut,
  FilterGates g, {
  required double intensity,
  bool tonal = false,
  bool grayExempt = false,
  double skinProtect = 0,
  bool natural = false,
  bool naturalSkin = false,
}) {
  final report = LutReport();
  Rgb mixAt(Rgb c, double k) {
    final o = lut.sample(c);
    return (r: c.r + (o.r - c.r) * k, g: c.g + (o.g - c.g) * k, b: c.b + (o.b - c.b) * k);
  }

  Rgb apply(Rgb c) => mixAt(c, intensity);

  // 피부: MST 1~10 을 밝기 4단계로. 이미 날아간 입력(L* > 95)은 하이라이트 검사에서 뺀다.
  // 채도는 CIE Lab 채도 C* 의 변화를 max(입력 C*, 20) 에 대한 비율로 본다 (밝은 피부의 작은 C* 에서
  // 비율이 부풀지 않게). 색상은 HSV 채도 0.12 이상인 샘플만 본다 (무채색에 가까우면 각도가 불안정).
  // 피부 샘플은 피부 마스크 위라고 보고 엔진의 피부 보호([protect] = 보호 세기 × 마스크)까지 적용한다.
  ({double hue, double sat, double l}) skinAt(double k, double protect) {
    var hue = 0.0;
    var sat = 0.0;
    var l = 0.0;
    for (final e in monkSkinTones.entries) {
      final base = hexRgb(e.value);
      for (final m in [0.8, 0.9, 1.0, 1.06]) {
        final input = clampRgb((r: base.r * m, g: base.g * m, b: base.b * m));
        final out = protect > 0 ? protectSkin(input, mixAt(input, k), protect) : mixAt(input, k);
        final labIn = srgbToLab(input);
        final labOut = srgbToLab(out);
        if (labIn.l <= 95 && labOut.l > l) l = labOut.l;
        final a = rgbToHsv(input);
        if (a.h < g.skinHueRange.$1 || a.h > g.skinHueRange.$2) continue;
        if (a.s >= 0.12) hue = math.max(hue, hueDelta(a.h, rgbToHsv(out).h).abs());
        double chroma(Lab x) => math.sqrt(x.a * x.a + x.b * x.b);
        final cIn = chroma(labIn);
        sat = math.max(sat, (chroma(labOut) - cIn).abs() / math.max(cIn, 20) * 100);
      }
    }
    return (hue: hue, sat: sat, l: l);
  }

  // 보호 상한(recipe.skinHueCapDeg 4°)이 기준(5°)보다 작아서 마스크가 다 걸린 얼굴 가운데만 재면 어떤 필터든
  // 통과한다. 그래서 마스크가 반쯤 걸린 가장자리도 잰다 — 가운데는 보호되고 가장자리만 틀어지면 얼굴이 오려 붙인 듯 보인다.
  // 얼굴이 주인공인 분류는 사용자가 강도를 100 까지 올렸을 때도 같은 기준.
  final ks = [intensity, if (naturalSkin && intensity < 1) 1.0];
  for (final k in ks) {
    final c = skinAt(k, skinProtect);
    report.maxSkinL = math.max(report.maxSkinL, c.l);
    if (tonal) continue;
    report.worstHueShift = math.max(report.worstHueShift, c.hue);
    report.worstSatChangePct = math.max(report.worstSatChangePct, c.sat);
    if (skinProtect > 0) {
      report.edgeHueShift = math.max(
        report.edgeHueShift,
        skinAt(k, skinProtect * g.skinEdgeMask).hue,
      );
      report.bareHueShift = math.max(report.bareHueShift, skinAt(k, 0).hue);
    } else {
      report.edgeHueShift = math.max(report.edgeHueShift, c.hue);
      report.bareHueShift = math.max(report.bareHueShift, c.hue);
    }
  }
  if (naturalSkin && !tonal && report.edgeHueShift > g.skinEdgeHueShiftMax) {
    report.failures.add(
      '얼굴 가장자리 피부 색상 이동 ${report.edgeHueShift.toStringAsFixed(1)}° > ${g.skinEdgeHueShiftMax}° '
      '(가운데만 보호돼 얼굴이 따로 놀아요)',
    );
  }
  if (!tonal) {
    if (report.worstHueShift > g.skinHueShiftMax) {
      report.failures.add(
        '피부 색상 이동 ${report.worstHueShift.toStringAsFixed(1)}° > ${g.skinHueShiftMax}°',
      );
    }
    if (report.worstSatChangePct > g.skinSatChangePctMax) {
      report.failures.add(
        '피부 채도 변화 ${report.worstSatChangePct.toStringAsFixed(1)}% > ${g.skinSatChangePctMax}%',
      );
    }
  }
  if (report.maxSkinL > g.skinHighlightLMax) {
    report.failures.add(
      '피부 하이라이트 L* ${report.maxSkinL.toStringAsFixed(1)} > ${g.skinHighlightLMax}',
    );
  }
  // 회색 램프: 같은 밝기의 중립 회색과의 색차 (색이 틀어졌는지만 본다).
  for (var i = 0; i <= 10; i++) {
    final v = i / 10;
    final lab = srgbToLab(apply((r: v, g: v, b: v)));
    final de = deltaE2000(lab, (l: lab.l, a: 0, b: 0));
    if (de > report.worstGrayDeltaE) report.worstGrayDeltaE = de;
  }
  if (!tonal && !grayExempt && report.worstGrayDeltaE > g.grayRampDeltaEMax) {
    report.failures.add(
      '회색 램프 색 틀어짐 ΔE ${report.worstGrayDeltaE.toStringAsFixed(2)} > ${g.grayRampDeltaEMax} '
      '(의도한 색조면 filters.yaml 에 exempt: [gray_ramp])',
    );
  }
  // 예외는 '떨어지는 것 목록'이 되면 안 된다: 필요 없는 예외는 빼게 하고, 예외여도 상한은 둔다.
  if (!tonal && grayExempt) {
    if (report.worstGrayDeltaE <= g.grayRampDeltaEMax) {
      report.failures.add(
        '회색 램프 예외가 필요 없어요 (ΔE ${report.worstGrayDeltaE.toStringAsFixed(2)} ≤ ${g.grayRampDeltaEMax}) '
        '— filters.yaml 에서 exempt: [gray_ramp] 를 빼세요',
      );
    } else if (report.worstGrayDeltaE > g.grayRampExemptDeltaEMax) {
      report.failures.add(
        '회색 램프 색 틀어짐 ΔE ${report.worstGrayDeltaE.toStringAsFixed(2)} > 예외 상한 ${g.grayRampExemptDeltaEMax}',
      );
    }
  }
  final black = apply((r: 0, g: 0, b: 0));
  report.blackLift = [black.r, black.g, black.b].reduce((a, b) => a > b ? a : b) * 255;
  final liftMax = natural ? g.naturalBlackLiftMax : g.blackLiftMax;
  if (report.blackLift > liftMax) {
    report.failures.add('검정 띄우기 ${report.blackLift.toStringAsFixed(0)} > $liftMax');
  }
  // 흰 옷·하늘 결: L* 92 와 99 회색이 출력에서도 구분돼야 한다 (하얗게 날아가면 0).
  double grayOfLstar(double lstar) {
    final y = lstar > 8 ? math.pow((lstar + 16) / 116, 3).toDouble() : lstar / 903.3;
    final v = linearToSrgb(y);
    return v;
  }

  final w1 = grayOfLstar(92);
  final w2 = grayOfLstar(99);
  report.whiteDetail =
      srgbToLab(apply((r: w2, g: w2, b: w2))).l - srgbToLab(apply((r: w1, g: w1, b: w1))).l;
  if (natural && report.whiteDetail < g.naturalWhiteDetailMin) {
    report.failures.add(
      '흰 옷 결 L* 차 ${report.whiteDetail.toStringAsFixed(1)} < ${g.naturalWhiteDetailMin} (하얗게 날아감)',
    );
  }
  if (lut.bitsPerChannel < 16) {
    report.failures.add('${lut.bitsPerChannel}비트 PNG 는 밴딩이 생겨요 (16비트로 다시 만드세요)');
  }
  return report;
}
