import 'dart:typed_data';

import 'package:edit_core/src/gen/filters.g.dart';
import 'package:edit_core/src/gen/lut_recipes.g.dart';
import 'package:edit_core/src/lut/recipe.dart';
import 'package:meta/meta.dart';

/// 앱 안 필터 색표 한 장을 굽는 법 (design/filters/{id}.yaml 을 bc_tool gen 이 옮겨 적은 것).
@immutable
class LutRecipe {
  const new({required this.toneGuard, required this.sha256, required this.ops});

  /// 하이라이트·검정 보호를 굽는지 (ssot/filters.yaml tone_guard).
  final bool toneGuard;

  /// bc_tool 이 구워 검사한 PNG 의 지문 (filters.yaml). 폰에 구워 둔 파일 이름으로도 쓴다 —
  /// 레시피가 바뀌면 지문도 바뀌어 새로 굽는다. 아직 안 구웠으면 null.
  final String? sha256;

  /// 레시피 연산 목록 ([Recipe.parse] 의 `ops`).
  final List<Object?> ops;
}

/// 앱 안 필터 색표 [lut] (필터 id 또는 전면 전용 id) 를 레시피로 구운 PNG. 모르는 이름이면 null.
///
/// bc_tool 이 굽는 것과 같은 코드라, 같은 기계면 바이트까지 같다 (filters.yaml sha256 과 맞는지 시험이 본다).
/// 무거운 일(한 장 0.1초 안팎)이라 앱은 이걸 다른 실 위에서 부른다.
Uint8List? bakeBuiltInLut(String lut) {
  final r = builtInLutRecipes[lut];
  if (r == null) return null;
  final png = Recipe.parse(lut, {
    'ops': r.ops,
  }).bake(filterLutSize, guard: r.toneGuard ? const ToneGuard() : null).toPng();
  return Uint8List.fromList(png);
}

/// 33³ 색표 PNG 머리 (1089×33, 16비트 RGB). 서버와 같은 검사. 받은 색표·폰에 구워 둔 색표를 읽을 때 본다.
bool isLutPng(List<int> b) {
  const sig = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
  if (b.length < 33) return false;
  for (var i = 0; i < 8; i++) {
    if (b[i] != sig[i]) return false;
  }
  int u32(int i) => b[i] << 24 | b[i + 1] << 16 | b[i + 2] << 8 | b[i + 3];
  const side = filterLutSize;
  return u32(16) == side * side && u32(20) == side && b[24] == 16 && b[25] == 2;
}
