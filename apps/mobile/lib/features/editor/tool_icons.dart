import 'package:beautychange/features/editor/face_glyphs.dart';
import 'package:material_ui/material_ui.dart';

/// 편집기 도구 아이콘 (도구마다 다른 모양 — 같은 붓이 열 개면 미완성처럼 보인다). 이름은 전부 Flutter `icons.dart` 에 있는 것만 (2026-12-21 확인).
/// 없는 도구는 묶음 기본 아이콘.
const Map<String, IconData> toolItemIcons = {
  'beauty.auto': Icons.auto_fix_high,
  'skin.smooth': Icons.blur_on,
  'skin.blemish.auto': Icons.healing,
  'skin.blemish.manual': Icons.touch_app,
  'skin.darkcircle': Icons.dark_mode,
  'skin.tone': Icons.wb_sunny,
  'skin.shine': Icons.water_drop,
  'skin.redness': Icons.healing_outlined,
  'skin.neck': Icons.person_outline,
  'skin.wrinkle': Icons.waves,
  'skin.teeth': Icons.sentiment_satisfied_alt,
  'skin.detail': Icons.grain,
  'hair.flyaway': Icons.spa,
  'hair.hairline': Icons.height,
  'makeup.look': Icons.face_retouching_natural,
  'hair.color': Icons.format_color_fill,
  'makeup.lip': Icons.favorite_border,
  'makeup.blush': Icons.spa_outlined,
  'makeup.contour': Icons.contrast,
  'makeup.eyeshadow': Icons.palette_outlined,
  'makeup.eyeliner': Icons.gesture,
  'makeup.lashes': Icons.visibility_outlined,
  'makeup.lens': Icons.lens_blur,
  'makeup.glitter': Icons.diamond_outlined,
  'makeup.brow': Icons.draw_outlined,
  'filter.lut': Icons.filter_vintage_outlined,
  'effect.sparkle': Icons.auto_awesome_outlined,
  'effect.flash': Icons.flash_on_outlined,
  'effect.bloom': Icons.blur_circular,
  'effect.soft': Icons.blur_on,
  'effect.film': Icons.camera_roll_outlined,
  'effect.grain': Icons.grain,
  'effect.vignette': Icons.vignette_outlined,
  'adjust.auto': Icons.auto_fix_high,
  'adjust.basic': Icons.tune,
  'adjust.curve': Icons.show_chart,
  'adjust.hsl': Icons.colorize_outlined,
  'edit.rotate': Icons.rotate_90_degrees_cw_outlined,
  'edit.crop': Icons.crop,
  'bg.blur': Icons.blur_linear,
  'light.split': Icons.brightness_medium_outlined,
  'edit.perspective': Icons.vrpano_outlined,
  'body.legs': Icons.height,
  'overlay.text': Icons.title,
  'overlay.sticker': Icons.emoji_emotions_outlined,
  'overlay.frame': Icons.filter_frames_outlined,
  'overlay.mosaic': Icons.grid_view_outlined,
  'overlay.draw': Icons.draw_outlined,
  'overlay.datestamp': Icons.calendar_today_outlined,
};

/// 도구 그림: 얼굴 부위 도구는 직접 그린 것([faceGlyphs]), 나머지는 아이콘.
class ToolIcon extends StatelessWidget {
  const new(
    this.toolId, {
    super.key,
    required this.size,
    required this.color,
    this.fallback = Icons.face_retouching_natural,
  });

  final String toolId;
  final double size;
  final Color color;
  final IconData fallback;

  @override
  Widget build(BuildContext context) => faceGlyphs.containsKey(toolId)
      ? FaceGlyph(toolId, size: size, color: color)
      : Icon(toolItemIcons[toolId] ?? fallback, size: size, color: color);
}
