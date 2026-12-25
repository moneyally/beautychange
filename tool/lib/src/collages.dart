import 'package:bc_tool/src/gen/output.dart';
import 'package:bc_tool/src/yaml_util.dart';

typedef CollageStripRow = ({String label, double aspect, double footer, double margin, double gap});
typedef CollageRow = ({String id, String tree, int photos, CollageStripRow? strip});

/// tree 글의 사진 칸 수. 틀린 글이면 null (앱에서 읽는 쪽은 edit_core CollageNode.parse).
int? collageCells(String tree) {
  final cell = RegExp(r'(\d+(\.\d+)?)?o');
  // 안쪽 나눔부터 한 칸으로 접어 마지막에 한 칸만 남으면 바른 글이다.
  final split = RegExp('[hv]\\(${cell.pattern}(,${cell.pattern})+\\)');
  var s = tree;
  while (split.hasMatch(s)) {
    s = s.replaceAll(split, 'o');
  }
  return s == 'o' ? 'o'.allMatches(tree).length : null;
}

/// 콜라주 틀. 원본 ssot/collages.yaml.
class CollagesSpec {
  const new({
    required this.maxPhotos,
    required this.ratios,
    required this.papers,
    required this.layouts,
  });

  factory empty() => const CollagesSpec(maxPhotos: 0, ratios: [], papers: [], layouts: []);

  factory parse(Map<String, Object?> y, List<String> errors) {
    const where = 'collages.yaml';
    final root = Fields(where, y, errors)
      ..onlyKeys({'max_photos', 'ratios', 'papers', 'grids', 'strips'});
    final most = root.integer('max_photos', min: 2, max: 20);
    (num, num)? pair(Object? v) => v is List && v.length == 2 && v.every((e) => e is num && e > 0)
        ? (v[0] as num, v[1] as num)
        : null;
    final ratios = <(int, int)>[];
    for (final r in y['ratios'] is List ? y['ratios']! as List : const <Object?>[]) {
      if (pair(r) case (final int w, final int h)) {
        ratios.add((w, h));
      } else {
        errors.add('$where.ratios: [가로, 세로] 정수 두 개가 필요해요 ($r)');
      }
    }
    if (ratios.isEmpty) errors.add('$where.ratios: 하나는 있어야 해요');
    final papers = root.strings('papers');
    for (final c in papers) {
      if (!RegExp(r'^#[0-9A-F]{6}$').hasMatch(c)) {
        errors.add('$where.papers: "$c" 는 #RRGGBB 가 아니에요');
      }
    }
    if (papers.toSet().length != papers.length) errors.add('$where.papers: 같은 색이 두 번 있어요');
    final layouts = <CollageRow>[];
    final seen = <String>{};
    int cells(String at, String tree) {
      final n = collageCells(tree);
      if (n == null) {
        errors.add('$at.tree: 읽을 수 없어요 ($tree)');
      } else if (n < 2 || n > most) {
        errors.add('$at.tree: 사진은 2~$most장이어야 해요 ($n)');
      }
      return n ?? 0;
    }

    for (final (list, strip) in [('grids', false), ('strips', true)]) {
      for (final m in root.objects(list)) {
        final at = '$where.$list[${m['id']}]';
        final f = Fields(at, m, errors)
          ..onlyKeys({
            'id', 'tree', if (strip) ...['label', 'aspect', 'footer', 'margin', 'gap'], //
          });
        final id = f.str('id', pattern: RegExp(r'^[a-z][a-z0-9_]*$'));
        if (!seen.add(id)) errors.add('$at: id 가 겹쳐요');
        final tree = f.str('tree');
        CollageStripRow? paper;
        if (strip) {
          final a = pair(m['aspect']);
          if (a == null) errors.add('$at.aspect: [가로, 세로] 가 필요해요');
          paper = (
            label: f.str('label', pattern: RegExp(r'^collageStrip[A-Z][A-Za-z0-9]*$')),
            aspect: a == null ? 1 : a.$1 / a.$2,
            footer: f.number('footer'),
            margin: f.number('margin'),
            gap: f.number('gap'),
          );
          if (paper.footer <= 0 || paper.footer > 0.3) errors.add('$at.footer: 0~0.3');
          for (final v in [paper.margin, paper.gap]) {
            if (v < 0 || v > 0.2) errors.add('$at: margin·gap 은 0~0.2');
          }
        }
        layouts.add((id: id, tree: tree, photos: cells(at, tree), strip: paper));
      }
    }
    // 고를 수 있는 장수마다 틀이 하나는 있어야 한다 (빈 줄이 안 뜨게).
    for (var n = 2; n <= most; n++) {
      if (!layouts.any((l) => l.strip == null && l.photos == n)) {
        errors.add('$where.grids: 사진 $n장 틀이 없어요');
      }
    }
    return CollagesSpec(maxPhotos: most, ratios: ratios, papers: papers, layouts: layouts);
  }

  final int maxPhotos;
  final List<(int, int)> ratios;
  final List<String> papers;
  final List<CollageRow> layouts;
}

List<GenFile> collageFiles(CollagesSpec s) {
  if (s.layouts.isEmpty) return const [];
  final src = ['ssot/collages.yaml'];
  final core = StringBuffer(dartHeader(src))
    ..writeln("import 'package:edit_core/src/collage/collage.dart';")
    ..writeln()
    ..writeln('/// 콜라주 한 장에 넣을 수 있는 사진 수.')
    ..writeln('const collageMaxPhotos = ${s.maxPhotos};')
    ..writeln()
    ..writeln('/// 종이 비율 (가로, 세로). 첫째가 처음 값.')
    ..writeln(
      'const collageRatios = <(int, int)>[${s.ratios.map((r) => '(${r.$1}, ${r.$2})').join(', ')}];',
    )
    ..writeln()
    ..writeln('/// 바탕색. 첫째가 처음 값.')
    ..writeln('const collagePapers = <String>[${s.papers.map(dartStr).join(', ')}];')
    ..writeln()
    ..writeln('const builtInCollages = <CollageLayout>[');
  for (final l in s.layouts) {
    core
      ..writeln('  CollageLayout(')
      ..writeln('    id: ${dartStr(l.id)},')
      ..writeln('    photos: ${l.photos},')
      ..writeln('    tree: ${dartStr(l.tree)},');
    if (l.strip case final p?) {
      core.writeln(
        '    strip: CollageStrip(aspect: ${p.aspect}, footer: ${p.footer}, margin: ${p.margin}, gap: ${p.gap}),',
      );
    }
    core.writeln('  ),');
  }
  core.writeln('];');
  final labels = StringBuffer(dartHeader(src))
    ..writeln("import 'package:beautychange/l10n/gen/app_localizations.dart';")
    ..writeln()
    ..writeln('/// 네컷 틀 이름. 나머지 틀은 그림으로만 고른다 (이름 없음 = null).')
    ..writeln('String? collageStripLabel(AppLocalizations l, String id) => switch (id) {');
  for (final l in s.layouts) {
    if (l.strip case final p?) labels.writeln('  ${dartStr(l.id)} => l.${p.label},');
  }
  labels
    ..writeln('  _ => null,')
    ..writeln('};');
  return [
    GenFile('packages/edit_core/lib/src/gen/collages.g.dart', '$core', sources: src),
    GenFile('apps/mobile/lib/core/l10n/collage_labels.g.dart', '$labels', sources: src),
  ];
}
