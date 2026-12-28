import 'package:material_ui/material_ui.dart';

/// 조절 값(슬라이더) 이름 → 아이콘. 조절판 아이콘 줄에 쓴다 (오너 2026-12-21: 카메라 보정 앱처럼 아이콘 + 막대 하나).
///
/// 이름은 ssot/tools.yaml 의 int·angle 값 이름. 새 값을 넣으면 여기에도 한 줄 (시험이 빠진 이름을 알려 준다).
const Map<String, IconData> paramIcons = {
  'amount': Icons.tune,
  'angle': Icons.rotate_right,
  'background': Icons.landscape_outlined,
  'brightness': Icons.brightness_6_outlined,
  'clarity': Icons.deblur_outlined,
  'sharpen': Icons.center_focus_strong_outlined,
  'dehaze': Icons.filter_drama_outlined,
  'contrast': Icons.contrast,
  'direction': Icons.explore_outlined,
  'dust': Icons.grain,
  'exposure': Icons.exposure,
  'fade': Icons.gradient,
  'glitter': Icons.auto_awesome,
  'halation': Icons.flare,
  'chroma': Icons.gradient,
  'highlight': Icons.highlight_outlined,
  'highlights': Icons.wb_sunny_outlined,
  'horizontal': Icons.swap_horiz,
  'lens_tint': Icons.remove_red_eye_outlined,
  'opacity': Icons.opacity,
  'radius': Icons.adjust,
  'saturation': Icons.water_drop_outlined,
  'shade': Icons.invert_colors_outlined,
  'shadows': Icons.dark_mode_outlined,
  'size': Icons.open_in_full,
  'strength': Icons.speed,
  'subject': Icons.person_outline,
  'temperature': Icons.thermostat,
  'texture': Icons.texture,
  'tint': Icons.colorize_outlined,
  'vertical': Icons.swap_vert,
  'vibrance': Icons.palette_outlined,
  'warmth': Icons.local_fire_department_outlined,
};

/// 부분 보정 값(`personBrightness` …, ADR 0079)은 부분 이름을 떼고 같은 아이콘. 옷 색상은 팔레트.
IconData? _iconOf(String name) {
  final own = paramIcons[name];
  if (own != null) return own;
  final m = RegExp(r'^(person|hair|clothes|background)([A-Z]\w*)$').firstMatch(name);
  if (m == null) return null;
  final rest = m[2]!;
  if (rest == 'Hue') return Icons.palette_outlined;
  return paramIcons[rest[0].toLowerCase() + rest.substring(1)];
}

/// 이 값에 정해 둔 아이콘이 있나 (시험이 빠진 이름을 찾는다).
bool hasParamIcon(String name) => _iconOf(name) != null;

IconData paramIcon(String name) => _iconOf(name) ?? Icons.tune;
