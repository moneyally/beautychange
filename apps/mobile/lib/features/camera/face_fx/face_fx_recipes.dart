import 'dart:ui';

import 'package:beautychange/features/camera/face_fx/face_fx_paint.dart';
import 'package:edit_core/edit_core.dart';

/// 얼굴 효과 id → 그릴 부품 (ADR 0034). 반짝이 양은 효과 목록의 glitter(0~100, 사용자가 바꾸면 그 값)를 따른다.
/// 새 효과를 ssot/face_effects.yaml 에 넣으면 여기에 부품을 적는다 (없으면 시험이 막는다).
List<FacePart> facePartsOf(FaceEffectDef e, {int? glitter}) {
  final g = (glitter ?? e.glitter).clamp(0, 100) / 100;
  final base = _recipes[e.id];
  if (base == null) return const [];
  final glow = _glitterOf[e.id];
  return [...base, if (glow != null && g > 0) Glitter(g, glow.$1, glow.$2, flares: e.sparkle)];
}

/// 이 효과를 그릴 수 있나 (부품이 있나).
bool canDrawFaceEffect(FaceEffectDef e) => _recipes.containsKey(e.id);

const _white = Color(0xFFFFFFFF);
const _pink = Color(0xFFFF9EBB);
const _softPink = Color(0xFFFFC2D4);
const _gold = Color(0xFFF2C14E);
const _silver = Color(0xFFE6E9F2);
const _lilac = Color(0xFFC9B6FF);
const _aqua = Color(0xFFA8E6F0);
const _blush = Color(0xFFFF7A9A);

const List<Color> _shine = [_white, _gold, _softPink];
const List<Color> _cool = [_white, _silver, _lilac, _aqua];

const Map<String, List<FacePart>> _recipes = {
  'panda': [
    Blush(_blush, alpha: 0.22),
    Ears(EarKind.round, Color(0xFF2A2A2E), inner: Color(0xFF45454C)),
    Nose(NoseKind.round, Color(0xFF26262B)),
  ],
  'panda_glitter': [
    Blush(_blush, alpha: 0.28),
    Ears(EarKind.round, Color(0xFF2A2A2E), inner: Color(0xFF45454C)),
    Nose(NoseKind.round, Color(0xFF26262B)),
  ],
  'cat': [
    Blush(_blush, alpha: 0.22),
    Ears(EarKind.cat, Color(0xFFF3D3B0), inner: _softPink),
    Nose(NoseKind.cat, Color(0xFFF58AA6), whiskers: true),
  ],
  'bunny': [
    Blush(_blush, alpha: 0.3),
    Ears(EarKind.bunny, Color(0xFFFFF7F7), inner: _softPink),
    Nose(NoseKind.bunny, Color(0xFFF7A1B5), whiskers: true),
  ],
  'puppy': [
    Blush(_blush, alpha: 0.2),
    Ears(EarKind.floppy, Color(0xFF9A6A47), inner: Color(0xFFC79B78)),
    Nose(NoseKind.puppy, Color(0xFF2B2422)),
  ],
  'bear_glitter': [
    Blush(_blush, alpha: 0.26),
    Ears(EarKind.round, Color(0xFFA77A55), inner: Color(0xFFD9B08C)),
    Nose(NoseKind.round, Color(0xFF5A3D2B)),
  ],
  'glasses_round_glitter': [Glasses(LensShape.round, Color(0xFFDCDDE6), tint: Color(0x22B9C8FF))],
  'glasses_heart_glitter': [
    Glasses(LensShape.heart, Color(0xFFFF7FA8), tint: Color(0x55FF9EC0), frameWidth: 0.06),
  ],
  'glasses_star': [Glasses(LensShape.star, Color(0xFFE9B949), tint: Color(0x40FFE08A))],
  'glasses_y2k_tint': [
    Glasses(LensShape.wide, Color(0xFFB8B8C8), tint: Color(0x6683A4FF), frameWidth: 0.03),
  ],
  'glasses_clear': [Glasses(LensShape.soft, Color(0xFF2C2A30), frameWidth: 0.04)],
  'glitter_freckles': [
    Blush(_blush, alpha: 0.3),
    Dots(
      DotKind.freckle,
      [Color(0xFF7A4A36), Color(0xFF8E5A44), Color(0xFFA06A52)],
      count: 75,
      region: DotRegion.noseBridge,
    ),
  ],
  'glitter_tears': [
    Tears([_white, _aqua, _lilac]),
  ],
  'cheek_hearts': [
    Blush(_blush, alpha: 0.2),
    Dots(DotKind.heart, [Color(0xFFFF6F9C), Color(0xFFFF9EBB)], count: 3),
  ],
  'gem_dots': [
    Dots(DotKind.gem, [_lilac, _aqua, _softPink, _white], count: 5, region: DotRegion.underEye),
  ],
  'crown_glitter': [
    Crown(_gold, gems: [Color(0xFFFF6F9C), Color(0xFF7FB8FF), Color(0xFFFF6F9C)]),
  ],
  'butterflies': [
    Butterflies([Color(0xFFB9A6FF), Color(0xFF9FD8FF), Color(0xFFFFB3CC)]),
  ],
  'hair_pins': [
    HairPins([Color(0xFFFFD1DC), Color(0xFFCDE7FF), Color(0xFFFFF1B8)]),
  ],
};

/// 반짝이를 뿌릴 자리·색.
const Map<String, (GlitterRegion, List<Color>)> _glitterOf = {
  'panda_glitter': (GlitterRegion.cheeks, _shine),
  'bear_glitter': (GlitterRegion.cheeks, _shine),
  'glasses_round_glitter': (GlitterRegion.glasses, _cool),
  'glasses_heart_glitter': (GlitterRegion.glasses, [_white, _pink, _softPink]),
  'glasses_star': (GlitterRegion.glasses, [_white, _gold]),
  'glitter_freckles': (GlitterRegion.eyeCorner, [_white, _gold]),
  'glitter_tears': (GlitterRegion.underEye, _cool),
  'cheek_hearts': (GlitterRegion.cheeks, [_white, _softPink]),
  'gem_dots': (GlitterRegion.eyeCorner, _cool),
  'crown_glitter': (GlitterRegion.crown, [_white, _gold]),
  'butterflies': (GlitterRegion.head, [_white, _lilac, _aqua]),
  'hair_pins': (GlitterRegion.forehead, [_white, _softPink]),
};
