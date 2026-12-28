import 'package:bc_tool/src/gen/output.dart';
import 'package:bc_tool/src/ssot.dart';
import 'package:bc_tool/src/yaml_util.dart';

const editCoreGen = 'packages/edit_core/lib/src/gen';

List<GenFile> editCoreFiles(Ssot s) => [
  GenFile('$editCoreGen/tools.g.dart', toolsDart(s.tools), sources: ['ssot/tools.yaml']),
  GenFile('$editCoreGen/filters.g.dart', filtersDart(s.filters), sources: ['ssot/filters.yaml']),
  GenFile(
    '$editCoreGen/lut_recipes.g.dart',
    lutRecipesDart(s),
    sources: ['ssot/filters.yaml', 'design/filters/*.yaml'],
  ),
  GenFile(
    '$editCoreGen/face_effects.g.dart',
    faceEffectsDart(s.faceEffects),
    sources: ['ssot/face_effects.yaml'],
  ),
  GenFile(
    '$editCoreGen/permissions.g.dart',
    permissionsDart(s.permissions),
    sources: ['ssot/permissions.yaml'],
  ),
];

String toolsDart(ToolsSpec t) {
  final b = StringBuffer(dartHeader(['ssot/tools.yaml']))
    ..writeln("import 'package:edit_core/src/registry/tool_def.dart';")
    ..writeln()
    ..writeln('/// 렌더 단계. 이 순서대로 그린다 (사용자 적용 순서와 무관).')
    ..writeln('enum RenderStage { ${t.stages.map(safeIdent).join(', ')} }')
    ..writeln()
    ..writeln('/// 도구 카테고리 (에디터 하단 탭 순서). [label] 은 ARB 키.')
    ..writeln('enum ToolCategory {');
  for (final c in t.categories) {
    b.writeln('  ${safeIdent(c.id)}(${dartStr(c.label)}),');
  }
  b
    ..writeln('  ;')
    ..writeln()
    ..writeln('  const ToolCategory(this.label);')
    ..writeln()
    ..writeln('  final String label;')
    ..writeln('}')
    ..writeln()
    ..writeln('/// 묶음 안 작은 탭 (얼굴형을 부위로 나눈다, 이 순서대로). [label] 은 ARB 키.')
    ..writeln('enum ToolPart {');
  for (final p in t.parts) {
    b.writeln('  ${safeIdent(p.id)}(${dartStr(p.label)}),');
  }
  b
    ..writeln('  ;')
    ..writeln()
    ..writeln('  const ToolPart(this.label);')
    ..writeln()
    ..writeln('  final String label;')
    ..writeln('}')
    ..writeln()
    ..writeln('/// 도구 정책 상한 (%).')
    ..writeln('final class ToolPolicy {')
    ..writeln('  const ToolPolicy._();')
    ..writeln()
    ..writeln('  /// 만 14세 미만 reshape 강도 상한.')
    ..writeln('  int get minorReshapeCap => ${t.policy['minor_reshape_cap']};')
    ..writeln()
    ..writeln('  /// 안경 감지 시 face.eyes.size 상한.')
    ..writeln('  int get glassesEyeCap => ${t.policy['glasses_eye_cap']};')
    ..writeln('}')
    ..writeln()
    ..writeln('const toolPolicy = ToolPolicy._();')
    ..writeln()
    ..writeln('/// ssot/tools.yaml 의 모든 도구 (${t.tools.length}개).')
    ..writeln('const builtInTools = <ToolDef>[');
  for (final tool in t.tools) {
    b
      ..writeln('  ToolDef(')
      ..writeln('    id: ${dartStr(tool.id)},')
      ..writeln('    category: ToolCategory.${safeIdent(tool.category)},')
      ..writeln('    stage: RenderStage.${safeIdent(tool.stage)},')
      ..writeln('    sub: ${tool.sub},')
      ..writeln('    engine: EngineKind.${tool.engine},')
      ..writeln('    tier: ToolTier.${tool.tier},')
      ..writeln('    scope: ToolScope.${tool.scope},')
      ..writeln('    accumulate: ${tool.accumulate},')
      ..writeln('    presetable: ${tool.presetable},')
      ..writeln('    minorHidden: ${tool.minorHidden},')
      ..writeln('    macro: ${tool.macro},')
      ..writeln('    release: ReleaseScope.${tool.release},')
      ..writeln('    label: ${dartStr(tool.label)},');
    if (tool.part != null) b.writeln('    part: ToolPart.${safeIdent(tool.part!)},');
    if (tool.camera != null) b.writeln('    cameraTier: QualityTier.${tool.camera},');
    if (tool.credits > 0) b.writeln('    credits: ${tool.credits},');
    b.writeln('    params: [');
    for (final p in tool.params) {
      b.write('      ParamDef(name: ${dartStr(p.name)}, type: ParamType.${paramTypes[p.type]}');
      if (p.min != null) b.write(', min: ${p.min}');
      if (p.max != null) b.write(', max: ${p.max}');
      if (p.defaultValue != null) b.write(', defaultValue: ${dartLit(p.defaultValue)}');
      if (p.values.isNotEmpty) b.write(', values: [${p.values.map(dartStr).join(', ')}]');
      if (p.kind != null) b.write(', assetKind: ${dartStr(p.kind!)}');
      b.writeln('),');
    }
    b
      ..writeln('    ],')
      ..writeln('  ),');
  }
  b.writeln('];');
  return b.toString();
}

/// 앱 안 필터 색표의 레시피. 폰이 이걸로 색표를 굽는다 — 색표 PNG 는 앱에 넣지 않는다 (ADR 0078).
/// 서버로 내는 필터(ship: server)는 받은 PNG 를 쓰니 빠진다.
String lutRecipesDart(Ssot s) {
  final b = StringBuffer(dartHeader(['ssot/filters.yaml', 'design/filters/*.yaml']))
    ..writeln("import 'package:edit_core/src/lut/bake.dart';")
    ..writeln()
    ..writeln('/// 색표 이름(필터 id 또는 전면 전용 front_lut) → 굽는 법.')
    ..writeln('const builtInLutRecipes = <String, LutRecipe>{');
  for (final f in s.filters.filters.where((x) => !x.server)) {
    for (final l in s.filters.lutsOf(f)) {
      final rel = 'design/filters/${l.id}.yaml';
      if (!s.repo.exists(rel)) continue; // 레시피 없는 색표는 bc_tool check 가 잡는다.
      final ops = loadYamlMap(s.repo.read(rel), sourceUrl: rel)['ops'];
      b.writeln(
        '  ${dartStr(l.id)}: LutRecipe(toneGuard: ${f.toneGuard}, '
        'sha256: ${l.sha256 == null ? 'null' : dartStr(l.sha256!)}, ops: ${_recipeLit(ops ?? const [])}),',
      );
    }
  }
  b.writeln('};');
  return b.toString();
}

/// 레시피 값을 Dart 상수로. 맵·목록은 `Recipe.parse` 가 읽는 모양(`Map<String, Object?>`·`List<Object?>`)으로.
String _recipeLit(Object? v) => switch (v) {
  final Map<Object?, Object?> m =>
    '<String, Object?>{${m.entries.map((e) => '${dartStr('${e.key}')}: ${_recipeLit(e.value)}').join(', ')}}',
  final List<Object?> l => '<Object?>[${l.map(_recipeLit).join(', ')}]',
  _ => dartLit(v),
};

String filtersDart(FiltersSpec f) {
  final b = StringBuffer(dartHeader(['ssot/filters.yaml']))
    ..writeln("import 'package:edit_core/src/catalog/filter_def.dart';")
    ..writeln("import 'package:edit_core/src/registry/tool_def.dart';")
    ..writeln()
    ..writeln('/// LUT 한 변의 칸 수.')
    ..writeln('const filterLutSize = ${f.lutSize};')
    ..writeln()
    ..writeln('/// 전면 카메라 기본 강도 = 후면 × 이 값.')
    ..writeln('const filterFrontScale = ${dartLit(f.frontScale)};')
    ..writeln()
    ..writeln('/// 필터가 쓸 수 있는 효과·반짝이 값 (받은 필터를 고를 때 이 밖의 값이면 받지 않는다, ADR 0071).')
    ..writeln('const filterEffectNames = <String>[${filterEffects.map(dartStr).join(', ')}];')
    ..writeln('const filterSparkleStyles = <String>[${sparkleStyles.map(dartStr).join(', ')}];')
    ..writeln('const filterSparkleSources = <String>[${sparkleSources.map(dartStr).join(', ')}];')
    ..writeln()
    ..writeln('const builtInFilterCategories = <FilterCategory>[');
  for (final c in f.categories) {
    b.writeln('  FilterCategory(id: ${dartStr(c.id)}, label: ${dartStr(c.label)}),');
  }
  b
    ..writeln('];')
    ..writeln()
    ..writeln(
      '/// ssot/filters.yaml 의 앱 안 필터 (${f.filters.where((x) => !x.server).length}개). 서버로 내는 것(ship: server)은 빠진다.',
    )
    ..writeln('const builtInFilters = <FilterDef>[');
  for (final x in f.filters.where((x) => !x.server)) {
    b
      ..writeln('  FilterDef(')
      ..writeln('    id: ${dartStr(x.id)},')
      ..writeln('    version: ${dartStr(x.version)},')
      ..writeln('    category: ${dartStr(x.category)},')
      ..writeln('    label: ${dartStr(x.label)},')
      ..writeln('    rearIntensity: ${x.rear},')
      ..writeln('    skinProtect: ${x.skinProtect},');
    if (x.front != null) b.writeln('    frontIntensity: ${x.front},');
    if (x.frontLut != null) b.writeln('    frontLut: ${dartStr(x.frontLut!)},');
    if (x.effects.isNotEmpty) {
      b.writeln(
        '    effects: {${x.effects.entries.map((e) => '${dartStr(e.key)}: ${e.value}').join(', ')}},',
      );
    }
    if (x.sparkleStyle != null) b.writeln('    sparkleStyle: ${dartStr(x.sparkleStyle!)},');
    if (x.sparkleSource != null) b.writeln('    sparkleSource: ${dartStr(x.sparkleSource!)},');
    if (x.tonal) b.writeln('    tonal: true,');
    if (x.sha256 != null) b.writeln('    sha256: ${dartStr(x.sha256!)},');
    b.writeln('  ),');
  }
  b.writeln('];');
  return b.toString();
}

String permissionsDart(PermissionsSpec p) {
  final b = StringBuffer(dartHeader(['ssot/permissions.yaml']))
    ..writeln('/// 앱이 요청하는 권한 종류. 플랫폼 권한 이름은 네이티브 생성 코드가 가진다.')
    ..writeln('enum PermissionKind {');
  for (final k in p.kinds) {
    b
      ..writeln('  /// ${k.when}')
      ..writeln(
        '  ${safeIdent(k.id)}(enabled: ${k.enabled}, hasRationale: ${k.rationale != null}, '
        'hasDeniedCopy: ${k.deniedBody != null}),',
      );
  }
  b
    ..writeln('  ;')
    ..writeln()
    ..writeln(
      '  const PermissionKind({required this.enabled, required this.hasRationale, '
      'required this.hasDeniedCopy});',
    )
    ..writeln()
    ..writeln('  /// false 면 매니페스트·Info.plist 에 선언하지 않았으므로 요청하지 않는다.')
    ..writeln('  final bool enabled;')
    ..writeln()
    ..writeln('  /// 시스템 창 전에 앱 안 사전 안내를 띄우는지.')
    ..writeln('  final bool hasRationale;')
    ..writeln()
    ..writeln('  /// 영구 거부 뒤 설정 이동 안내 문구가 있는지.')
    ..writeln('  final bool hasDeniedCopy;')
    ..writeln('}');
  return b.toString();
}

String faceEffectsDart(FaceEffectsSpec f) {
  final b = StringBuffer(dartHeader(['ssot/face_effects.yaml']))
    ..writeln("import 'package:edit_core/src/catalog/face_effect_def.dart';")
    ..writeln("import 'package:edit_core/src/registry/tool_def.dart';")
    ..writeln()
    ..writeln('const builtInFaceEffectGroups = <FaceEffectGroup>[');
  for (final g in f.groups) {
    b.writeln('  FaceEffectGroup(id: ${dartStr(g.id)}, label: ${dartStr(g.label)}),');
  }
  b
    ..writeln('];')
    ..writeln()
    ..writeln('/// ssot/face_effects.yaml 의 모든 얼굴 효과 (${f.effects.length}개).')
    ..writeln('const builtInFaceEffects = <FaceEffectDef>[');
  for (final e in f.effects) {
    b
      ..writeln('  FaceEffectDef(')
      ..writeln('    id: ${dartStr(e.id)},')
      ..writeln('    group: ${dartStr(e.group)},')
      ..writeln('    glitter: ${e.glitter},')
      ..writeln('    tier: ToolTier.${e.tier},')
      ..writeln('    label: ${dartStr(e.label)},')
      ..writeln('  ),');
  }
  b
    ..writeln('];')
    ..writeln()
    ..writeln('/// 내 효과 만들기에서 고르는 색.')
    ..writeln('const effectColors = <String>[');
  for (final c in f.colors) {
    b.writeln('  ${dartStr(c)},');
  }
  b
    ..writeln('];')
    ..writeln()
    ..writeln('/// 말로 만들기 칸의 글자 수 (서버도 같은 값, ADR 0068).')
    ..writeln('const effectWordsMax = ${f.words.maxChars};');
  return b.toString();
}
