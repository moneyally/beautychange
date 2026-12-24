import 'package:material_ui/material_ui.dart';

/// 묶음 화면(피부·얼굴형) 도구 아이콘. 이름은 전부 Flutter `icons.dart` 에 있는 것만 (2026-12-21 확인).
/// 없는 도구는 묶음 기본 아이콘.
const Map<String, IconData> toolItemIcons = {
  'beauty.auto': Icons.auto_fix_high,
  'skin.smooth': Icons.blur_on,
  'skin.blemish.auto': Icons.healing,
  'skin.blemish.manual': Icons.touch_app,
  'skin.darkcircle': Icons.dark_mode,
  'skin.tone': Icons.wb_sunny,
  'skin.shine': Icons.water_drop,
  'skin.wrinkle': Icons.waves,
  'skin.teeth': Icons.sentiment_satisfied_alt,
  'skin.detail': Icons.grain,
  'hair.flyaway': Icons.spa,
  'hair.hairline': Icons.height,
  'face.shape.slim': Icons.compress,
  'face.shape.small': Icons.close_fullscreen,
  'face.chin.length': Icons.vertical_align_bottom,
  'face.jaw.vline': Icons.expand_more,
  'face.cheekbone': Icons.unfold_less,
  'face.forehead.height': Icons.expand_less,
  'face.width': Icons.swap_horiz,
  'face.eyes.size': Icons.remove_red_eye,
  'face.eyes.distance': Icons.open_in_full,
  'face.eyes.tilt': Icons.straighten,
  'face.eyes.height': Icons.swap_vert,
  'face.eyes.aegyo': Icons.visibility,
  'face.nose.size': Icons.zoom_in_map,
  'face.nose.wing': Icons.density_small,
  'face.nose.bridge': Icons.format_size,
  'face.nose.tip': Icons.tag_faces,
  'face.mouth.size': Icons.emoji_emotions,
  'face.lips.thickness': Icons.brush,
  'face.mouth.smile': Icons.mood,
  'face.philtrum': Icons.align_vertical_bottom,
  'face.brows.thickness': Icons.gradient,
  'face.brows.height': Icons.zoom_out_map,
  'face.brows.tilt': Icons.flare,
};

IconData toolItemIcon(String id, {IconData fallback = Icons.face_retouching_natural}) =>
    toolItemIcons[id] ?? fallback;
