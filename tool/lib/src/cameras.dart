import 'package:bc_tool/src/gen/output.dart';
import 'package:bc_tool/src/samples.dart';
import 'package:bc_tool/src/ssot.dart';
import 'package:bc_tool/src/yaml_util.dart';

/// 카메라 하나 = 도구 값 한 벌 (ADR 0045). 원본 ssot/cameras.yaml.
class CameraSpec {
  const new({
    required this.id,
    required this.label,
    required this.note,
    required this.ops,
    this.sample = '',
  });

  final String id;
  final String label;
  final String note;

  /// 홈 카드 견본 (samples.yaml id).
  final String sample;
  final Map<String, Map<String, Object?>> ops;
}

List<CameraSpec> parseCameras(Map<String, Object?> doc, List<String> errors) {
  const where = 'cameras.yaml';
  final arb = RegExp(r'^camera[A-Z][A-Za-z0-9]*$');
  final seen = <String>{};
  return [
    for (final raw in Fields(where, doc, errors).objects('cameras'))
      () {
        final f = Fields('$where.cameras[${raw['id']}]', raw, errors)
          ..onlyKeys({'id', 'label', 'note', 'sample', 'ops'});
        final id = f.str('id', pattern: RegExp(r'^[a-z][a-z0-9_]*$'));
        if (!seen.add(id)) errors.add('${f.where}: 같은 id 가 또 있어요');
        return CameraSpec(
          id: id,
          label: f.str('label', pattern: arb),
          note: f.str('note', pattern: arb),
          sample: f.str('sample'),
          ops: {
            for (final e in f.obj('ops').entries)
              if (e.value case final Map<String, Object?> v) e.key: v,
          },
        );
      }(),
  ];
}

/// 묶음이 진짜 도구 값인지: 도구·필터가 있고, 값 이름과 범위가 맞고, 전부 무료이고, 필터가 하나 있다.
List<String> cameraErrors(
  List<CameraSpec> cameras,
  ToolsSpec tools,
  FiltersSpec filters,
  List<SampleSpec> samples,
) {
  final errors = <String>[];
  final faceOf = {for (final s in samples) s.id: s.person ?? s.id};
  final faces = <String>{};
  final toolOf = {for (final t in tools.tools) t.id: t};
  final filterTier = {for (final f in filters.filters) f.id: f.tier};
  for (final c in cameras) {
    final where = 'cameras.yaml.cameras[${c.id}]';
    final face = faceOf[c.sample];
    if (face == null) {
      errors.add('$where.sample: 없는 견본 ${c.sample}');
    } else if (!faces.add(face)) {
      errors.add('$where.sample: ${c.sample} 는 다른 카메라가 이미 써요 (홈에 같은 사진이 줄지어 나와요)');
    }
    if (!c.ops.containsKey('filter.lut')) errors.add('$where: filter.lut 가 필요해요');
    for (final MapEntry(key: id, value: values) in c.ops.entries) {
      final tool = toolOf[id];
      if (tool == null) {
        errors.add('$where: 없는 도구 $id');
        continue;
      }
      if (tool.tier != 'free') errors.add('$where: $id 는 ${tool.tier} 도구예요 (카메라는 전부 무료)');
      if (!tool.presetable && id != 'overlay.frame') errors.add('$where: $id 는 묶음에 담을 수 없는 도구예요');
      for (final MapEntry(key: name, :value) in values.entries) {
        final p = tool.params.where((p) => p.name == name).firstOrNull;
        final bad = switch (p?.type) {
          null => '없는 값',
          'int' =>
            value is! int || value < p!.min! || value > p.max! ? '${p!.min}~${p.max} 밖' : null,
          'enum' => !p!.values.contains(value) ? '없는 선택지' : null,
          'color' =>
            value is! String || !RegExp(r'^#[0-9A-F]{6}$').hasMatch(value) ? '색이 아님' : null,
          'asset' when p!.kind == 'filter' => switch (filterTier[value]) {
            null => '없는 필터',
            'free' => null,
            _ => '무료 필터가 아님',
          },
          _ => '묶음에 못 넣는 값',
        };
        if (bad != null) errors.add('$where.$id.$name: $value — $bad');
      }
    }
  }
  return errors;
}

List<GenFile> cameraFiles(List<CameraSpec> cameras) {
  if (cameras.isEmpty) return const [];
  final src = ['ssot/cameras.yaml'];
  String lit(Object? v) => v is String ? dartStr(v) : '$v';
  final b = StringBuffer(dartHeader(src))
    ..writeln("import 'package:edit_core/src/catalog/camera_def.dart';")
    ..writeln()
    ..writeln('/// 카메라 묶음 (화면 순서).')
    ..writeln('const builtInCameras = <CameraDef>[');
  for (final c in cameras) {
    b
      ..writeln('  CameraDef(')
      ..writeln('    id: ${dartStr(c.id)},')
      ..writeln('    label: ${dartStr(c.label)},')
      ..writeln('    note: ${dartStr(c.note)},')
      ..writeln('    sample: ${dartStr(c.sample)},')
      ..writeln('    ops: {');
    for (final e in c.ops.entries) {
      final values = e.value.entries.map((v) => '${dartStr(v.key)}: ${lit(v.value)}').join(', ');
      b.writeln('      ${dartStr(e.key)}: {$values},');
    }
    b
      ..writeln('    },')
      ..writeln('  ),');
  }
  b.writeln('];');
  final l = StringBuffer(dartHeader(src))
    ..writeln("import 'package:beautychange/l10n/gen/app_localizations.dart';")
    ..writeln();
  for (final (name, of) in [
    ('cameraLabel', (CameraSpec c) => c.label),
    ('cameraNote', (CameraSpec c) => c.note),
  ]) {
    l.writeln('String $name(AppLocalizations l, String id) => switch (id) {');
    for (final c in cameras) {
      l.writeln('  ${dartStr(c.id)} => l.${of(c)},');
    }
    l
      ..writeln("  _ => '',")
      ..writeln('};')
      ..writeln();
  }
  return [
    GenFile('packages/edit_core/lib/src/gen/cameras.g.dart', '$b', sources: src),
    GenFile('apps/mobile/lib/core/l10n/camera_labels.g.dart', '$l', sources: src),
  ];
}
