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
    );
  }

  final (double, double) skinHueRange;
  final double skinHueShiftMax;
  final double skinSatChangePctMax;
  final double skinHighlightLMax;
  final double grayRampDeltaEMax;
  final double blackLiftMax;
}

/// 필터 하나의 승인 검사 결과.
class LutReport {
  final List<String> failures = [];
  double worstHueShift = 0;
  double worstSatChangePct = 0;
  double maxSkinL = 0;
  double worstGrayDeltaE = 0;
  double blackLift = 0;

  bool get ok => failures.isEmpty;

  String summary() =>
      '피부 색상 ${worstHueShift.toStringAsFixed(1)}°, 채도 ${worstSatChangePct.toStringAsFixed(1)}%, '
      'L* ${maxSkinL.toStringAsFixed(1)}, 회색 ΔE ${worstGrayDeltaE.toStringAsFixed(2)}, '
      '검정 ${blackLift.toStringAsFixed(0)}';
}

/// [intensity] (0~1) 로 원본과 섞은 결과를 검사한다. 앱의 기본 강도로 부른다.
LutReport verifyLut(
  Lut3D lut,
  FilterGates g, {
  required double intensity,
  bool tonal = false,
  bool grayExempt = false,
  double skinProtect = 0,
}) {
  final report = LutReport();
  Rgb apply(Rgb c) {
    final o = lut.sample(c);
    return (
      r: c.r + (o.r - c.r) * intensity,
      g: c.g + (o.g - c.g) * intensity,
      b: c.b + (o.b - c.b) * intensity,
    );
  }

  // 피부: MST 1~10 을 밝기 4단계로. 이미 날아간 입력(L* > 95)은 하이라이트 검사에서 뺀다.
  // 채도는 CIE Lab 채도 C* 의 변화를 max(입력 C*, 20) 에 대한 비율로 본다 (밝은 피부의 작은 C* 에서
  // 비율이 부풀지 않게). 색상은 HSV 채도 0.12 이상인 샘플만 본다 (무채색에 가까우면 각도가 불안정).
  for (final e in monkSkinTones.entries) {
    final base = hexRgb(e.value);
    for (final k in [0.8, 0.9, 1.0, 1.06]) {
      final input = clampRgb((r: base.r * k, g: base.g * k, b: base.b * k));
      // 피부 샘플은 피부 마스크 위라고 보고 엔진의 피부 보호까지 적용한다.
      final out = skinProtect > 0 ? protectSkin(input, apply(input), skinProtect) : apply(input);
      final labIn = srgbToLab(input);
      final labOut = srgbToLab(out);
      if (labIn.l <= 95 && labOut.l > report.maxSkinL) report.maxSkinL = labOut.l;
      if (tonal) continue;
      final a = rgbToHsv(input);
      if (a.h < g.skinHueRange.$1 || a.h > g.skinHueRange.$2) continue;
      if (a.s >= 0.12) {
        final dh = hueDelta(a.h, rgbToHsv(out).h).abs();
        if (dh > report.worstHueShift) report.worstHueShift = dh;
      }
      double chroma(Lab x) => math.sqrt(x.a * x.a + x.b * x.b);
      final cIn = chroma(labIn);
      final ds = (chroma(labOut) - cIn).abs() / math.max(cIn, 20) * 100;
      if (ds > report.worstSatChangePct) report.worstSatChangePct = ds;
    }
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
  final black = apply((r: 0, g: 0, b: 0));
  report.blackLift = [black.r, black.g, black.b].reduce((a, b) => a > b ? a : b) * 255;
  if (report.blackLift > g.blackLiftMax) {
    report.failures.add('검정 띄우기 ${report.blackLift.toStringAsFixed(0)} > ${g.blackLiftMax}');
  }
  if (lut.bitsPerChannel < 16) {
    report.failures.add('${lut.bitsPerChannel}비트 PNG 는 밴딩이 생겨요 (16비트로 다시 만드세요)');
  }
  return report;
}
