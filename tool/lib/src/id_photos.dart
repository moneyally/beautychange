import 'package:bc_tool/src/gen/output.dart';
import 'package:bc_tool/src/yaml_util.dart';

const idPhotoSections = ['official', 'free'];
const idPhotoEdits = ['crop_only', 'full'];

class IdPhotoRow {
  const new({
    required this.id,
    required this.section,
    required this.label,
    required this.size,
    required this.head,
    required this.edit,
  });

  final String id;
  final String section;
  final String label;
  final List<double> size;
  final List<double> head;
  final String edit;
}

class IdPhotosSpec {
  const new({required this.dpis, required this.fileKb, required this.specs});

  factory empty() => const IdPhotosSpec(dpis: [], fileKb: [], specs: []);

  factory parse(Map<String, Object?> y, List<String> errors) {
    const where = 'id_photos.yaml';
    final root = Fields(where, y, errors)..onlyKeys({'dpis', 'file_kb', 'specs'});
    List<int> ints(String key) {
      final v = y[key];
      if (v is List && v.isNotEmpty && v.every((e) => e is int && e >= 0)) return v.cast<int>();
      errors.add('$where.$key: 0 이상 정수 목록이 필요해요');
      return const [];
    }

    final specs = <IdPhotoRow>[];
    final seen = <String>{};
    for (final m in root.objects('specs')) {
      final id = m['id'] is String ? m['id']! as String : '?';
      final w = '$where[$id]';
      final f = Fields(w, m, errors)
        ..onlyKeys({'id', 'section', 'label', 'size_mm', 'head_mm', 'edit', 'source'});
      List<double> pair(String key) {
        final v = m[key];
        if (v is List && v.length == 2 && v.every((e) => e is num && e > 0)) {
          return [for (final e in v) (e as num).toDouble()];
        }
        errors.add('$w.$key: 양수 두 개가 필요해요');
        return const [1, 1];
      }

      final row = IdPhotoRow(
        id: f.str('id', pattern: RegExp(r'^[a-z][a-z0-9_]*$')),
        section: f.oneOf('section', idPhotoSections),
        label: f.str('label', pattern: RegExp(r'^idPhoto[A-Z][A-Za-z0-9]*$')),
        size: pair('size_mm'),
        head: pair('head_mm'),
        edit: f.oneOf('edit', idPhotoEdits),
      );
      final source = f.str('source');
      if (!seen.add(id)) errors.add('$w: id 가 겹쳐요');
      if (row.head[0] >= row.head[1] || row.head[1] >= row.size[1]) {
        errors.add('$w.head_mm: 최소 < 최대 < 세로 여야 해요');
      }
      // 접수처에 내는 사진은 보정·합성하면 반려된다. 근거 주소도 꼭 있어야 한다.
      if (row.section == 'official') {
        if (row.edit != 'crop_only') errors.add('$w.edit: 제출용은 crop_only 여야 해요');
        if (!source.startsWith('https://')) errors.add('$w.source: 제출용은 공식 문서 주소가 필요해요');
      }
      specs.add(row);
    }
    return IdPhotosSpec(dpis: ints('dpis'), fileKb: ints('file_kb'), specs: specs);
  }

  final List<int> dpis;
  final List<int> fileKb;
  final List<IdPhotoRow> specs;
}

List<GenFile> idPhotoFiles(IdPhotosSpec s) {
  if (s.specs.isEmpty) return const [];
  final src = ['ssot/id_photos.yaml'];
  final core = StringBuffer(dartHeader(src))
    ..writeln("import 'package:edit_core/src/id_photo/id_photo.dart';")
    ..writeln()
    ..writeln('/// 뽑을 수 있는 화질 (인치당 점).')
    ..writeln('const idPhotoDpis = <int>[${s.dpis.join(', ')}];')
    ..writeln()
    ..writeln('/// 파일 용량 상한 (KB, 0 = 제한 없음).')
    ..writeln('const idPhotoFileKb = <int>[${s.fileKb.join(', ')}];')
    ..writeln()
    ..writeln('const builtInIdPhotos = <IdPhotoSpec>[');
  for (final r in s.specs) {
    core
      ..writeln('  IdPhotoSpec(')
      ..writeln('    id: ${dartStr(r.id)},')
      ..writeln('    section: ${dartStr(r.section)},')
      ..writeln('    widthMm: ${r.size[0]},')
      ..writeln('    heightMm: ${r.size[1]},')
      ..writeln('    headMinMm: ${r.head[0]},')
      ..writeln('    headMaxMm: ${r.head[1]},')
      ..writeln('    edit: IdPhotoEdit.${r.edit == 'full' ? 'full' : 'cropOnly'},')
      ..writeln('  ),');
  }
  core.writeln('];');
  final labels = StringBuffer(dartHeader(src))
    ..writeln("import 'package:beautychange/l10n/gen/app_localizations.dart';")
    ..writeln()
    ..writeln('String idPhotoLabel(AppLocalizations l, String id) => switch (id) {');
  for (final r in s.specs) {
    labels.writeln('  ${dartStr(r.id)} => l.${r.label},');
  }
  labels
    ..writeln('  _ => id,')
    ..writeln('};');
  return [
    GenFile('packages/edit_core/lib/src/gen/id_photos.g.dart', '$core', sources: src),
    GenFile('apps/mobile/lib/core/l10n/id_photo_labels.g.dart', '$labels', sources: src),
  ];
}
