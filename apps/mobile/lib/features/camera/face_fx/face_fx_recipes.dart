import 'dart:math' as math;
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
  // 반짝이만으로 된 효과(반짝이 비 등)는 양을 0 으로 내려도 조금은 남긴다 — 고른 효과가 빈 화면이 되지 않게.
  final amount = base.isEmpty ? math.max(g, 0.2) : g;
  return [
    ...base,
    if (glow != null && amount > 0)
      Glitter(
        amount,
        glow.$1,
        glow.$2,
        flares: e.sparkle,
        bit: _bitOf[e.id] ?? GlitterBit.spark,
        holo: _holo.contains(e.id),
      ),
  ];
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

const _rose = Color(0xFFFF8FB1);
const _pearl = Color(0xFFF3EEE8);

const List<Color> _shine = [_white, _gold, _softPink];
const List<Color> _cool = [_white, _silver, _lilac, _aqua];

const Map<String, List<FacePart>> _recipes = {
  'panda': [
    EyePatches(Color(0xFF2B2A30), alpha: 0.8),
    Blush(_blush, alpha: 0.22),
    Ears(EarKind.round, Color(0xFF2A2A2E), inner: Color(0xFF45454C)),
    Nose(NoseKind.round, Color(0xFF26262B)),
  ],
  'panda_glitter': [
    EyePatches(Color(0xFF332E3C), alpha: 0.72),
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
  'glasses_cat_eye': [
    Glasses(LensShape.catEye, Color(0xFFE85C8A), tint: Color(0x33FFB3CC), frameWidth: 0.055),
  ],
  'glasses_butterfly': [
    Glasses(LensShape.butterfly, Color(0xFFC9B6FF), tint: Color(0x66B9A6FF), frameWidth: 0.04),
  ],
  'glasses_aviator': [
    Glasses(LensShape.aviator, Color(0xFFD8B25A), tint: Color(0x8A6B4A2E), frameWidth: 0.028),
  ],
  'glasses_slim': [
    Glasses(LensShape.slim, Color(0xFF1E1E22), tint: Color(0xB01E1E26), frameWidth: 0.03),
  ],
  'glasses_flower': [
    Glasses(LensShape.flower, Color(0xFFFFC94D), tint: Color(0x40FFE38A), frameWidth: 0.045),
  ],
  'glasses_square_pink': [Glasses(LensShape.square, Color(0xFFFF9EBB), tint: Color(0x55FF8FB1))],
  'glasses_shield': [
    Glasses(LensShape.shield, Color(0xFFCFD6E6), tint: Color(0x7A7FA8FF), frameWidth: 0.03),
  ],
  'glasses_crystal': [
    Glasses(
      LensShape.soft,
      Color(0xFFE6E9F2),
      tint: Color(0x1AFFFFFF),
      frameWidth: 0.02,
      rhinestones: Color(0xFFDCE6FF),
    ),
  ],
  'glasses_pearl_chain': [
    Glasses(LensShape.round, Color(0xFFD9C08A), frameWidth: 0.03, chain: _pearl),
  ],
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
  'glitter_holo': [Blush(_lilac, alpha: 0.12)],
  'glitter_gold_dust': [Blush(_gold, alpha: 0.1)],
  'glitter_eyelids': [EyeShadow(Color(0xFFE48FA8), alpha: 0.4)],
  'glitter_lips': [LipShine(Color(0xFFFF5C8A))],
  'glitter_rose': [Blush(_rose, alpha: 0.3)],
  'glitter_rain': [],
  'glitter_silver_snow': [],
  'heart_rain': [Blush(_blush, alpha: 0.18)],
  'star_stickers': [
    Dots(DotKind.star, [_gold, _white, _softPink], count: 4, region: DotRegion.underEye),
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
  'glasses_cat_eye': (GlitterRegion.glasses, [_white, _pink]),
  'glasses_butterfly': (GlitterRegion.glasses, _cool),
  'glasses_flower': (GlitterRegion.glasses, [_white, _gold]),
  'glasses_shield': (GlitterRegion.glasses, _cool),
  'glasses_crystal': (GlitterRegion.glasses, [_white, _silver]),
  'glasses_pearl_chain': (GlitterRegion.glasses, [_white, _gold]),
  'glitter_holo': (GlitterRegion.face, [_white]),
  'glitter_gold_dust': (GlitterRegion.noseBridge, [_gold, _white, Color(0xFFFFE08A)]),
  'glitter_eyelids': (GlitterRegion.eyelids, [_white, _softPink, _gold]),
  'glitter_lips': (GlitterRegion.lips, [_white, _softPink]),
  'glitter_rose': (GlitterRegion.cheeks, [_rose, _white, _softPink]),
  'glitter_rain': (GlitterRegion.falling, [_white, _gold, _softPink]),
  'glitter_silver_snow': (GlitterRegion.falling, [_white, _silver, _aqua]),
  'heart_rain': (GlitterRegion.falling, [_pink, _rose, _softPink]),
  'star_stickers': (GlitterRegion.eyeCorner, [_white, _gold]),
  'butterflies': (GlitterRegion.head, [_white, _lilac, _aqua]),
  'hair_pins': (GlitterRegion.forehead, [_white, _softPink]),
};

/// 알갱이가 빛이 아닌 효과 (하트·별이 떨어진다).
const Map<String, GlitterBit> _bitOf = {
  'heart_rain': GlitterBit.heart,
  'glitter_silver_snow': GlitterBit.star,
};

/// 무지갯빛으로 도는 가루.
const Set<String> _holo = {'glitter_holo'};
