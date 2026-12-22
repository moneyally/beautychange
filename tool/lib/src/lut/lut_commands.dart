import 'package:bc_tool/src/lut/lut3d.dart';
import 'package:bc_tool/src/lut/recipe.dart';
import 'package:bc_tool/src/lut/verify.dart';
import 'package:bc_tool/src/repo.dart';
import 'package:bc_tool/src/ssot.dart';
import 'package:bc_tool/src/yaml_util.dart';
import 'package:crypto/crypto.dart';

/// design/filters/{id}.yaml 레시피를 구워 LUT PNG 로 쓴다. 전면 변형은 {front_lut}.yaml.
List<String> bakeRecipes(Ssot s, {String? only}) {
  final written = <String>[];
  for (final f in s.filters.filters) {
    if (only != null && f.id != only) continue;
    for (final (id, file) in [
      (f.id, f.lutFile),
      if (f.frontLut != null) (f.frontLut!, f.frontLutFile!),
    ]) {
      final rel = 'design/filters/$id.yaml';
      final cube = 'design/filters/$id.cube';
      Lut3D lut;
      if (s.repo.exists(rel)) {
        lut = Recipe.parse(
          id,
          loadYamlMap(s.repo.read(rel), sourceUrl: rel),
        ).bake(s.filters.lutSize, guard: f.toneGuard ? const ToneGuard() : null);
      } else if (s.repo.exists(cube)) {
        lut = parseCube(s.repo.read(cube)).resample(s.filters.lutSize);
      } else {
        continue;
      }
      s.repo.writeBytes(file, lut.toPng());
      written.add(file);
    }
  }
  return written;
}

/// LUT 파일의 sha256 을 filters.yaml 에 적는다 (그 줄의 sha256 값만 바꾼다).
List<String> packHashes(Ssot s) {
  var text = s.repo.read('ssot/filters.yaml');
  final changed = <String>[];
  for (final f in s.filters.filters) {
    if (!s.repo.exists(f.lutFile)) continue;
    final hash = sha256.convert(s.repo.readBytes(f.lutFile)).toString();
    if (hash == f.sha256) continue;
    final line = RegExp(
      '^(\\s*- \\{id: ${RegExp.escape(f.id)},.*sha256: )(~|[0-9a-f]{64})(\\}.*)\$',
      multiLine: true,
    );
    if (!line.hasMatch(text)) throw StateError('filters.yaml 에서 ${f.id} 줄을 찾지 못했어요 (한 줄 형식이어야 해요)');
    text = text.replaceFirstMapped(line, (m) => '${m[1]}$hash${m[3]}');
    changed.add(f.id);
  }
  if (changed.isNotEmpty) s.repo.write('ssot/filters.yaml', text);
  return changed;
}

/// 모든 필터 LUT 를 승인 기준으로 검사해 표로 돌려준다.
List<(String, LutReport)> verifyAll(Ssot s, {String? only}) {
  final gates = FilterGates.fromYaml(s.gates);
  return [
    for (final f in s.filters.filters)
      if ((only == null || f.id == only) && s.repo.exists(f.lutFile))
        (
          f.id,
          verifyLut(
            Lut3D.fromPng(s.repo.readBytes(f.lutFile)),
            gates,
            intensity: f.rear / 100,
            tonal: f.tonal,
            grayExempt: f.exempt.contains('gray_ramp'),
            skinProtect: f.skinProtect / 100,
            natural: f.toneGuard,
            naturalSkin: gates.naturalSkinCategories.contains(f.category),
          ),
        ),
  ];
}

/// 단색 이미지 대신 확인용 항등 LUT.
void writeIdentity(Repo repo, String out, int size) =>
    repo.writeBytes(out, Lut3D.identity(size).toPng());
