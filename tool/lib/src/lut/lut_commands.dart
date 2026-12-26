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
    for (final l in s.filters.lutsOf(f)) {
      final lut = _baked(s, f, l.id);
      if (lut == null) continue;
      s.repo.writeBytes(l.path, lut.toPng());
      written.add(l.path);
    }
  }
  return written;
}

/// 원본(레시피·.cube)에서 구운 색표. 원본이 없으면 null.
Lut3D? _baked(Ssot s, FilterSpec f, String id) {
  final rel = 'design/filters/$id.yaml';
  final cube = 'design/filters/$id.cube';
  if (s.repo.exists(rel)) {
    return Recipe.parse(
      id,
      loadYamlMap(s.repo.read(rel), sourceUrl: rel),
    ).bake(s.filters.lutSize, guard: f.toneGuard ? const ToneGuard() : null);
  }
  return s.repo.exists(cube) ? parseCube(s.repo.read(cube)).resample(s.filters.lutSize) : null;
}

/// 원본만 고치고 `lut bake` 를 잊은 색표들. 지문은 PNG 끼리만 견줘서 이걸 못 본다.
///
/// 파일 바이트가 아니라 색을 견준다 — 기계마다 소수 끝자리가, PNG 라이브러리마다 압축이 다를 수 있다.
List<String> staleLuts(Ssot s, {String? only}) {
  // 16비트 두 칸.
  const same = 2 / 65535;
  final stale = <String>[];
  for (final f in s.filters.filters) {
    if (only != null && f.id != only) continue;
    for (final l in s.filters.lutsOf(f)) {
      if (!s.repo.exists(l.path)) continue;
      final want = _baked(s, f, l.id);
      if (want == null) continue;
      final have = Lut3D.fromPng(s.repo.readBytes(l.path));
      if (have.size != want.size ||
          [for (var i = 0; i < want.data.length; i++) (want.data[i] - have.data[i]).abs()]
              .any((d) => d > same)) {
        stale.add(l.id);
      }
    }
  }
  return stale;
}

/// LUT 파일의 sha256 을 filters.yaml 에 적는다 (그 줄의 sha256 값만 바꾼다). 전면 전용은 variants 의 front_sha256.
List<String> packHashes(Ssot s) {
  var text = s.repo.read('ssot/filters.yaml');
  final changed = <String>[];
  for (final f in s.filters.filters) {
    for (final l in s.filters.lutsOf(f)) {
      if (!s.repo.exists(l.path)) continue;
      final hash = sha256.convert(s.repo.readBytes(l.path)).toString();
      if (hash == l.sha256) continue;
      final head = '^(\\s*- \\{id: ${RegExp.escape(f.id)},';
      final front = l.id == f.frontLut;
      final line = RegExp(
        front
            ? '$head.*front_lut: ${RegExp.escape(l.id)})(, front_sha256: [0-9a-f]{64})?(\\}.*)\$'
            : '$head.*[ ,]sha256: )(~|[0-9a-f]{64})(\\}.*)\$',
        multiLine: true,
      );
      if (!line.hasMatch(text)) {
        throw StateError('filters.yaml 에서 ${f.id} 줄을 찾지 못했어요 (한 줄 형식이어야 해요)');
      }
      text = text.replaceFirstMapped(
        line,
        (m) => '${m[1]}${front ? ', front_sha256: ' : ''}$hash${m[3]}',
      );
      changed.add(l.id);
    }
  }
  if (changed.isNotEmpty) s.repo.write('ssot/filters.yaml', text);
  return changed;
}

/// 색표 한 장을 승인 기준으로 검사한다.
LutReport verifyFilterLut(FilterSpec f, FilterGates gates, Lut3D lut, double intensity) =>
    verifyLut(
      lut,
      gates,
      intensity: intensity,
      tonal: f.tonal,
      grayExempt: f.exempt.contains('gray_ramp'),
      skinProtect: f.skinProtect / 100,
      natural: f.toneGuard,
      naturalSkin: gates.naturalSkinCategories.contains(f.category),
    );

/// 모든 필터 LUT(전면 전용 포함)를 승인 기준으로 검사해 표로 돌려준다.
List<(String, LutReport)> verifyAll(Ssot s, {String? only}) {
  final gates = FilterGates.fromYaml(s.gates);
  return [
    for (final f in s.filters.filters)
      if (only == null || f.id == only)
        for (final l in s.filters.lutsOf(f))
          if (s.repo.exists(l.path))
            (l.id, verifyFilterLut(f, gates, Lut3D.fromPng(s.repo.readBytes(l.path)), l.intensity)),
  ];
}

/// 단색 이미지 대신 확인용 항등 LUT.
void writeIdentity(Repo repo, String out, int size) =>
    repo.writeBytes(out, Lut3D.identity(size).toPng());
