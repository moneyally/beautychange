import 'dart:convert';
import 'dart:ui';

import 'package:beautychange/features/camera/fx/fx_mix.dart';
import 'package:beautychange/features/camera/fx/fx_recipe.dart';
import 'package:beautychange/features/camera/fx/fx_values.dart';
import 'package:beautychange/features/camera/fx/mesh_face.dart';
import 'package:beautychange/features/camera/fx/recipes.g.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/foundation.dart';

/// 지금 켠 얼굴 효과: 값 묶음 + 사용자가 정한 반짝이 양 (ADR 0062).
@immutable
class FaceFx {
  const new(this.recipe, this.amount);

  final FxRecipe recipe;

  /// 1 = 만든 모습 그대로, 0 = 반짝이 없음 (보석·귀·안경은 남는다).
  final double amount;

  @override
  bool operator ==(Object other) =>
      other is FaceFx && identical(other.recipe, recipe) && other.amount == amount;

  @override
  int get hashCode => Object.hash(identityHashCode(recipe), amount);
}

/// 반짝임이 이만큼 돌면 떨어지는 하트·눈까지 전부 처음 자리로 온다 (여기서 되풀이해야 안 튄다).
const faceFxTurns = 36;

/// 막대의 이 자리가 만든 모습 그대로다 (위로는 더 많고 크게).
const _asMade = 70;

final _recipes = <String, FxRecipe>{};

/// 효과 → 그릴 것. 값이 없는 효과면 null.
FaceFx? faceFxOf(FaceEffectDef e, {int? glitter}) {
  if (e.mix case final mix?) return FaceFx(_mixed(mix), 1);
  final json = faceEffectRecipes[e.id];
  if (json == null) return null;
  final recipe = _recipes[e.id] ??= FxRecipe(jsonDecode(json) as Json);
  // 반짝이만으로 된 효과는 양을 0 으로 내려도 조금은 남긴다 — 고른 효과가 빈 화면이 되지 않게.
  final least = recipe.onlyGrains ? 0.12 : 0.0;
  final amount = e.glitter == 0 ? 1.0 : (glitter ?? e.glitter).clamp(0, 100) / _asMade;
  return FaceFx(recipe, amount < least ? least : amount);
}

/// 섞은 효과는 만드는 동안 끝없이 바뀐다 → 최근 것만 들고 있는다 (띠의 동그라미와 지금 만드는 것).
FxRecipe _mixed(EffectMix mix) {
  final id = mix.id;
  final r = _mixes.remove(id) ?? FxRecipe(FxMix.recipe(mix));
  _mixes[id] = r;
  if (_mixes.length > 40) _mixes.remove(_mixes.keys.first);
  return r;
}

final _mixes = <String, FxRecipe>{};

/// [faces] 마다 [fx] 를 그린다. 미리보기·찍은 사진·동영상·고르는 칸이 모두 이 함수 하나를 쓴다.
/// [t] = 반짝임 바퀴 수, [most] = 뿌리기 한 겹에서 그릴 가장 많은 알갱이 (화면은 줄이고 저장은 다).
void paintFaceFx(
  Canvas canvas,
  Size size,
  List<FaceGeometry> faces,
  FaceFx? fx, {
  double t = 0,
  int most = 30000,
}) {
  if (fx == null) return;
  for (final g in faces) {
    final face = MeshFace.of(g, size);
    if (face != null) fx.recipe.paint(canvas, face, t, amount: fx.amount, most: most);
  }
}
