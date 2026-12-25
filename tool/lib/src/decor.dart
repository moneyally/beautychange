import 'package:bc_tool/src/gen/output.dart';
import 'package:bc_tool/src/repo.dart';
import 'package:bc_tool/src/yaml_util.dart';

typedef DecorFontRow = ({
  String id,
  String family,
  String file,
  int weight,
  double scale,
  String label,
});
typedef TextLookRow = ({
  String id,
  String label,
  String font,
  String style,
  String color,
  String align,
  double size,
  double x,
  double y,
  int turn,
});
typedef StickerGroupRow = ({String id, String label, bool tint});
typedef StickerRow = ({String id, String group, int width, int height});

/// 꾸미기 재료 (글꼴·색·스티커). 원본 ssot/decor.yaml.
class DecorSpec {
  const new({
    required this.fonts,
    required this.looks,
    required this.colors,
    required this.groups,
    required this.stickers,
  });

  factory empty() => const DecorSpec(fonts: [], looks: [], colors: [], groups: [], stickers: []);

  factory parse(Map<String, Object?> y, List<String> errors) {
    const where = 'decor.yaml';
    final id = RegExp(r'^[a-z][a-z0-9_]*$');
    final root = Fields(where, y, errors)
      ..onlyKeys({'fonts', 'looks', 'colors', 'groups', 'stickers'});
    void unique(String what, Iterable<String> ids) {
      final seen = <String>{};
      for (final i in ids) {
        if (!seen.add(i)) errors.add('$where.$what: $i 가 두 번 있어요');
      }
    }

    final fonts = <DecorFontRow>[];
    for (final m in root.objects('fonts')) {
      final f = Fields('$where.fonts[${m['id']}]', m, errors)
        ..onlyKeys({'id', 'family', 'file', 'weight', 'scale', 'label'});
      fonts.add((
        id: f.str('id', pattern: id),
        family: f.str('family', pattern: RegExp(r'^[A-Za-z0-9]+$')),
        file: f.str('file', pattern: RegExp(r'^[A-Za-z0-9_/-]+\.(ttf|otf)$')),
        weight: f.integer('weight', min: 100, max: 900),
        scale: f.number('scale'),
        label: f.str('label', pattern: RegExp(r'^decorFont[A-Z][A-Za-z0-9]*$')),
      ));
    }
    final looks = <TextLookRow>[];
    for (final m in root.objects('looks')) {
      final at = '$where.looks[${m['id']}]';
      final f = Fields(at, m, errors)
        ..onlyKeys({
          'id', 'label', 'font', 'style', 'color', 'align', 'size', 'x', 'y', 'turn', //
        });
      final look = (
        id: f.str('id', pattern: id),
        label: f.str('label', pattern: RegExp(r'^decorLook[A-Z][A-Za-z0-9]*$')),
        font: f.str('font'),
        style: f.str('style', pattern: RegExp(r'^(plain|shadow|outline|box|glow|strip|bubble)$')),
        color: f.str('color', pattern: RegExp(r'^#[0-9A-F]{6}$')),
        align: f.str('align', pattern: RegExp(r'^(left|center|right)$')),
        size: f.number('size'),
        x: f.number('x'),
        y: f.number('y'),
        turn: m.containsKey('turn') ? f.integer('turn', min: -20, max: 20) : 0,
      );
      if (!fonts.any((e) => e.id == look.font)) errors.add('$at: 모르는 글꼴 ${look.font}');
      if (look.size < 0.02 || look.size > 0.4) errors.add('$at: size 는 0.02~0.4');
      if (look.x < 0 || look.x > 1 || look.y < 0 || look.y > 1) errors.add('$at: x·y 는 0~1');
      looks.add(look);
    }
    final colors = root.strings('colors');
    for (final c in colors) {
      if (!RegExp(r'^#[0-9A-F]{6}$').hasMatch(c)) {
        errors.add('$where.colors: "$c" 는 #RRGGBB 가 아니에요');
      }
    }
    final groups = <StickerGroupRow>[];
    for (final m in root.objects('groups')) {
      final f = Fields('$where.groups[${m['id']}]', m, errors)..onlyKeys({'id', 'label', 'tint'});
      groups.add((
        id: f.str('id', pattern: id),
        label: f.str('label', pattern: RegExp(r'^stickerGroup[A-Z][A-Za-z0-9]*$')),
        tint: f.flag('tint'),
      ));
    }
    final table = root.obj('stickers');
    final stickers = <StickerRow>[];
    for (final g in table.keys) {
      if (!groups.any((e) => e.id == g)) errors.add('$where.stickers: 모르는 묶음 $g');
    }
    for (final g in groups) {
      final rows = table[g.id];
      if (rows is! List || rows.isEmpty) {
        errors.add('$where.stickers.${g.id}: 스티커가 하나도 없어요');
        continue;
      }
      for (final r in rows) {
        if (r case [final String name, final int w, final int h]
            when id.hasMatch(name) && w > 0 && h > 0) {
          stickers.add((id: name, group: g.id, width: w, height: h));
        } else {
          errors.add('$where.stickers.${g.id}: [이름, 가로, 세로] 꼴이 아니에요 ($r)');
        }
      }
    }
    unique('fonts', fonts.map((f) => f.id));
    unique('looks', looks.map((f) => f.id));
    unique('colors', colors);
    unique('groups', groups.map((g) => g.id));
    unique('stickers', stickers.map((s) => s.id));
    return DecorSpec(
      fonts: fonts,
      looks: looks,
      colors: colors,
      groups: groups,
      stickers: stickers,
    );
  }

  final List<DecorFontRow> fonts;
  final List<TextLookRow> looks;
  final List<String> colors;
  final List<StickerGroupRow> groups;
  final List<StickerRow> stickers;
}

/// 글꼴·스티커 파일이 앱에 있고 pubspec.yaml 에 적혀 있는지. 목록에 없는 파일이 앱 크기만 키우지도 않는지.
List<String> decorAssetErrors(DecorSpec s, Repo repo) {
  if (s.fonts.isEmpty) return const [];
  final errors = <String>[];
  const app = 'apps/mobile';
  final pubspec = repo.readOrNull('$app/pubspec.yaml') ?? '';
  for (final f in s.fonts) {
    final asset = 'assets/fonts/${f.file}';
    if (!repo.exists('$app/$asset')) errors.add('decor.yaml.fonts[${f.id}]: 파일이 없어요 ($asset)');
    final entry = RegExp('asset:\\s*${RegExp.escape(asset)}\\s*\\n\\s*weight:\\s*${f.weight}\\b');
    if (!entry.hasMatch(pubspec) || !pubspec.contains('family: ${f.family}\n')) {
      errors.add('pubspec.yaml: fonts 에 ${f.family} · $asset (weight: ${f.weight}) 가 없어요');
    }
  }
  for (final license in ['assets/fonts/decor/OFL.txt', 'assets/stickers/FLUENT-LICENSE.txt']) {
    if (!repo.exists('$app/$license')) errors.add('decor.yaml: 사용 허락 파일이 없어요 ($license)');
  }
  for (final k in s.stickers) {
    final path = 'assets/stickers/${k.id}.webp';
    final size = repo.exists('$app/$path') ? webpSize(repo.readBytes('$app/$path')) : null;
    if (size == null) {
      errors.add('decor.yaml.stickers[${k.id}]: 그림이 없거나 WebP 가 아니에요 ($path)');
    } else if (size.$1 != k.width || size.$2 != k.height) {
      errors.add(
        'decor.yaml.stickers[${k.id}]: 크기가 달라요 (목록 ${k.width}×${k.height}, 그림 ${size.$1}×${size.$2})',
      );
    }
  }
  if (!pubspec.contains('- assets/stickers/')) {
    errors.add('pubspec.yaml: assets 에 assets/stickers/ 가 없어요');
  }
  return errors;
}

/// 확장 WebP(VP8X, 알파 있음)의 가로·세로. 아니면 null.
(int, int)? webpSize(List<int> b) {
  String tag(int at) => String.fromCharCodes(b.sublist(at, at + 4));
  if (b.length < 30 || tag(0) != 'RIFF' || tag(8) != 'WEBP' || tag(12) != 'VP8X') return null;
  int u24(int at) => b[at] | b[at + 1] << 8 | b[at + 2] << 16;
  return (u24(24) + 1, u24(27) + 1);
}

List<GenFile> decorFiles(DecorSpec s) {
  if (s.fonts.isEmpty) return const [];
  final src = ['ssot/decor.yaml'];
  final core = StringBuffer(dartHeader(src))
    ..writeln("import 'package:edit_core/src/decor/decor.dart';")
    ..writeln()
    ..writeln('/// 글자 글꼴. 첫 번째가 기본.')
    ..writeln('const builtInDecorFonts = <DecorFont>[');
  for (final f in s.fonts) {
    core
      ..writeln('  DecorFont(')
      ..writeln('    id: ${dartStr(f.id)},')
      ..writeln('    family: ${dartStr(f.family)},')
      ..writeln('    weight: ${f.weight},')
      ..writeln('    scale: ${f.scale},')
      ..writeln('    label: ${dartStr(f.label)},')
      ..writeln('  ),');
  }
  core
    ..writeln('];')
    ..writeln()
    ..writeln('/// 글자 느낌. 첫 번째가 처음 쓰는 글자의 느낌.')
    ..writeln('const builtInTextLooks = <TextLook>[');
  for (final k in s.looks) {
    core
      ..writeln('  TextLook(')
      ..writeln('    id: ${dartStr(k.id)},')
      ..writeln('    label: ${dartStr(k.label)},')
      ..writeln('    font: ${dartStr(k.font)},')
      ..writeln('    style: DecorStyle.${k.style},')
      ..writeln('    color: ${dartStr(k.color)},')
      ..writeln('    align: DecorAlign.${k.align},')
      ..writeln('    size: ${k.size},')
      ..writeln('    x: ${k.x},')
      ..writeln('    y: ${k.y},')
      ..writeln('    turn: ${k.turn},')
      ..writeln('  ),');
  }
  core
    ..writeln('];')
    ..writeln()
    ..writeln('/// 글자·낙서 색.')
    ..writeln('const decorColors = <String>[');
  for (final c in s.colors) {
    core.writeln('  ${dartStr(c)},');
  }
  core
    ..writeln('];')
    ..writeln()
    ..writeln('const builtInStickerGroups = <StickerGroup>[');
  for (final g in s.groups) {
    core.writeln(
      '  StickerGroup(id: ${dartStr(g.id)}, label: ${dartStr(g.label)}, tint: ${g.tint}),',
    );
  }
  core
    ..writeln('];')
    ..writeln()
    ..writeln('const builtInStickers = <StickerDef>[');
  for (final k in s.stickers) {
    core
      ..writeln('  StickerDef(')
      ..writeln('    id: ${dartStr(k.id)},')
      ..writeln('    group: ${dartStr(k.group)},')
      ..writeln('    width: ${k.width},')
      ..writeln('    height: ${k.height},')
      ..writeln('  ),');
  }
  core.writeln('];');
  final labels = StringBuffer(dartHeader(src))
    ..writeln("import 'package:beautychange/l10n/gen/app_localizations.dart';")
    ..writeln()
    ..writeln('String decorFontLabel(AppLocalizations l, String id) => switch (id) {');
  for (final f in s.fonts) {
    labels.writeln('  ${dartStr(f.id)} => l.${f.label},');
  }
  labels
    ..writeln('  _ => id,')
    ..writeln('};')
    ..writeln()
    ..writeln('String textLookLabel(AppLocalizations l, String id) => switch (id) {');
  for (final k in s.looks) {
    labels.writeln('  ${dartStr(k.id)} => l.${k.label},');
  }
  labels
    ..writeln('  _ => id,')
    ..writeln('};')
    ..writeln()
    ..writeln('String stickerGroupLabel(AppLocalizations l, String id) => switch (id) {');
  for (final g in s.groups) {
    labels.writeln('  ${dartStr(g.id)} => l.${g.label},');
  }
  labels
    ..writeln('  _ => id,')
    ..writeln('};');
  return [
    GenFile('packages/edit_core/lib/src/gen/decor.g.dart', '$core', sources: src),
    GenFile('apps/mobile/lib/core/l10n/decor_labels.g.dart', '$labels', sources: src),
  ];
}
