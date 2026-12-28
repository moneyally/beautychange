import 'dart:convert';

import 'package:bc_tool/src/ai_templates.dart';
import 'package:bc_tool/src/cameras.dart';
import 'package:bc_tool/src/collages.dart';
import 'package:bc_tool/src/decor.dart';
import 'package:bc_tool/src/id_photos.dart';

import 'package:bc_tool/src/repo.dart';
import 'package:bc_tool/src/samples.dart';
import 'package:bc_tool/src/yaml_util.dart';

/// ssot/ 폴더 전체를 읽고 스키마를 검사한 결과.
class Ssot {
  new _(this.repo);

  /// 읽기. 스키마 오류는 [schemaErrors] 에 모은다 (예외를 던지지 않는다).
  factory load(Repo repo) {
    final s = Ssot._(repo);
    Map<String, Object?> yaml(String rel) {
      try {
        return loadYamlMap(repo.read(rel), sourceUrl: rel);
      } on Object catch (e) {
        s.schemaErrors.add('$rel: 읽을 수 없어요 ($e)');
        return const {};
      }
    }

    s
      ..tools = ToolsSpec.parse(yaml('ssot/tools.yaml'), s.schemaErrors)
      ..filters = FiltersSpec.parse(yaml('ssot/filters.yaml'), s.schemaErrors)
      ..permissions = PermissionsSpec.parse(yaml('ssot/permissions.yaml'), s.schemaErrors)
      ..app = AppSpec.parse(yaml('ssot/app.yaml'), s.schemaErrors)
      ..tracking = TrackingSpec.parse(yaml('ssot/tracking_plan.yaml'), s.schemaErrors)
      ..remoteConfig = RemoteConfigSpec.parse(yaml('ssot/remote_config.yaml'), s.schemaErrors)
      ..entitlements = EntitlementsSpec.parse(yaml('ssot/entitlements.yaml'), s.schemaErrors)
      ..faceEffects = FaceEffectsSpec.parse(
        yaml('ssot/face_effects.yaml'),
        s.schemaErrors,
        (id) => repo.read('design/effects/$id.json'),
      )
      ..gates = yaml('ssot/quality_gates.yaml');
    try {
      s.tokens = TokensSpec.parse(
        jsonDecode(repo.read('ssot/design_tokens.json')) as Map<String, Object?>,
        s.schemaErrors,
      );
    } on Object catch (e) {
      s
        ..schemaErrors.add('ssot/design_tokens.json: 읽을 수 없어요 ($e)')
        ..tokens = TokensSpec.parse(const {}, []);
    }
    s.aiTemplates = repo.exists('ssot/ai_templates.yaml')
        ? AiTemplatesSpec.parse(yaml('ssot/ai_templates.yaml'), s.schemaErrors)
        : AiTemplatesSpec.empty();
    s.idPhotos = repo.exists('ssot/id_photos.yaml')
        ? IdPhotosSpec.parse(yaml('ssot/id_photos.yaml'), s.schemaErrors)
        : IdPhotosSpec.empty();
    s.collages = repo.exists('ssot/collages.yaml')
        ? CollagesSpec.parse(yaml('ssot/collages.yaml'), s.schemaErrors)
        : CollagesSpec.empty();
    s.decor = repo.exists('ssot/decor.yaml')
        ? DecorSpec.parse(yaml('ssot/decor.yaml'), s.schemaErrors)
        : DecorSpec.empty();
    s.samples = repo.exists('ssot/samples.yaml')
        ? parseSamples(yaml('ssot/samples.yaml'), s.schemaErrors)
        : const [];
    s.cameras = repo.exists('ssot/cameras.yaml')
        ? parseCameras(yaml('ssot/cameras.yaml'), s.schemaErrors)
        : const [];
    s.promises = yaml('ssot/promises.yaml');
    return s;
  }

  final Repo repo;
  final List<String> schemaErrors = [];
  late ToolsSpec tools;
  late FiltersSpec filters;
  late PermissionsSpec permissions;
  late AppSpec app;
  late TrackingSpec tracking;
  late RemoteConfigSpec remoteConfig;
  late EntitlementsSpec entitlements;
  late FaceEffectsSpec faceEffects;
  late TokensSpec tokens;
  late AiTemplatesSpec aiTemplates;
  late IdPhotosSpec idPhotos;
  late CollagesSpec collages;
  late DecorSpec decor;

  /// 견본 사진 (ADR 0043).
  late List<SampleSpec> samples;

  /// 카메라 묶음 (ADR 0045).
  late List<CameraSpec> cameras;

  /// 사용자에게 한 약속 (promises.dart brokenPromises 가 본다).
  late Map<String, Object?> promises;
  late Map<String, Object?> gates;
}

// ───────────────────────── tools.yaml ─────────────────────────

const toolCategories = [
  'beauty',
  'reshape',
  'body',
  'makeup',
  'filter',
  'adjust',
  'edit',
  'decor',
  'ai',
];
const engines = ['gpu', 'warp', 'mask', 'cloud'];
const tiers = ['free', 'pro', 'credit'];
const scopes = ['image', 'face', 'body', 'region', 'layer'];
const releases = ['must', 'should', 'later'];
const qualityTiers = ['q1', 'q2', 'q3'];
const paramTypes = {
  'int': 'int',
  'bool': 'bool',
  'enum': 'enumeration',
  'color': 'color',
  'asset': 'asset',
  'strokes': 'strokes',
  'rect': 'rect',
  'text': 'text',
  'curve': 'curve',
  'hsl8': 'hsl8',
  'angle': 'angle',
  'layers': 'layers',
};

final _toolId = RegExp(r'^[a-z]+(\.[a-z0-9_]+)+$');
final _arbKey = RegExp(r'^[a-z][A-Za-z0-9]*$');
final _hex6 = RegExp(r'^#[0-9A-Fa-f]{6}$');

class ParamSpec {
  new(this.name, this.type, this.min, this.max, this.defaultValue, this.values, this.kind);

  final String name;

  /// ssot 표기 (int, enum …).
  final String type;
  final int? min;
  final int? max;
  final Object? defaultValue;
  final List<String> values;
  final String? kind;
}

class CategorySpec {
  new(this.id, this.label);

  final String id;
  final String label;
}

class ToolSpec {
  new({
    required this.id,
    required this.category,
    required this.stage,
    required this.sub,
    required this.engine,
    required this.tier,
    required this.scope,
    required this.accumulate,
    required this.presetable,
    required this.minorHidden,
    required this.macro,
    required this.release,
    required this.label,
    required this.params,
    required this.camera,
    required this.credits,
    this.part,
  });

  final String id;
  final String category;

  /// 묶음 안 작은 탭 (얼굴형: 얼굴·눈·코·입·눈썹). 없으면 나누지 않는 묶음.
  final String? part;
  final String stage;
  final int sub;
  final String engine;
  final String tier;
  final String scope;
  final bool accumulate;
  final bool presetable;
  final bool minorHidden;
  final bool macro;
  final String release;
  final String label;
  final List<ParamSpec> params;
  final String? camera;
  final int credits;
}

class ToolsSpec {
  new(this.policy, this.categories, this.stages, this.tools, {this.parts = const []});

  factory parse(Map<String, Object?> y, List<String> errors) {
    final root = Fields('tools.yaml', y, errors)
      ..onlyKeys({'policy', 'categories', 'parts', 'stages', 'tools'});
    final policyMap = root.obj('policy');
    final pf = Fields('tools.yaml.policy', policyMap, errors)
      ..onlyKeys({'minor_reshape_cap', 'glasses_eye_cap'});
    final policy = {
      'minor_reshape_cap': pf.integer('minor_reshape_cap', min: 0, max: 100),
      'glasses_eye_cap': pf.integer('glasses_eye_cap', min: 0, max: 100),
    };
    final categories = <CategorySpec>[];
    for (final c in root.objects('categories')) {
      final f = Fields('tools.yaml.categories', c, errors)..onlyKeys({'id', 'label'});
      categories.add(CategorySpec(f.oneOf('id', toolCategories), f.str('label', pattern: _arbKey)));
    }
    final catIds = [for (final c in categories) c.id];
    if (catIds.join(',') != toolCategories.join(',')) {
      errors.add('tools.yaml.categories: ${toolCategories.join(', ')} 를 이 순서로 모두 둬야 해요');
    }
    final parts = <CategorySpec>[];
    for (final c in root.objects('parts', optional: true)) {
      final f = Fields('tools.yaml.parts', c, errors)..onlyKeys({'id', 'label'});
      parts.add(
        CategorySpec(f.str('id', pattern: RegExp(r'^[a-z]+$')), f.str('label', pattern: _arbKey)),
      );
    }
    final stages = root.strings('stages');
    final tools = <ToolSpec>[];
    final seen = <String>{};
    for (final t in root.objects('tools')) {
      final id = t['id'] is String ? t['id']! as String : '?';
      final f = Fields('tools.yaml[$id]', t, errors)
        ..onlyKeys({
          'id',
          'category',
          'part',
          'stage',
          'sub',
          'engine',
          'tier',
          'scope',
          'accumulate',
          'presetable',
          'camera',
          'minor_hidden',
          'kind',
          'release',
          'credits',
          'label',
          'params',
        })
        ..str('id', pattern: _toolId);
      if (!seen.add(id)) errors.add('tools.yaml[$id]: id 가 겹쳐요');
      final tier = f.oneOf('tier', tiers);
      final engine = f.oneOf('engine', engines);
      final accumulate = f.flag('accumulate', fallback: false);
      final presetable = f.flag('presetable');
      final kind = f.optStr('kind');
      if (kind != null && kind != 'macro') errors.add('tools.yaml[$id].kind: macro 만 쓸 수 있어요');
      final credits = f.integer('credits', min: 1, fallback: 0);
      if ((tier == 'credit') != (credits > 0)) {
        errors.add('tools.yaml[$id]: credit 등급과 credits 는 함께 써야 해요');
      }
      if ((engine == 'cloud') != (tier == 'credit')) {
        errors.add('tools.yaml[$id]: cloud 엔진은 credit 등급이어야 해요 (반대도 같음)');
      }
      if (presetable && accumulate) {
        errors.add('tools.yaml[$id]: 쌓이는 도구(위치 종속)는 프리셋에 담을 수 없어요');
      }
      final camera = f.map['camera'] == null ? null : f.oneOf('camera', qualityTiers);
      if (camera != null && engine == 'cloud') {
        errors.add('tools.yaml[$id]: cloud 도구는 카메라에서 쓸 수 없어요');
      }
      final params = <ParamSpec>[];
      for (final e in f.obj('params').entries) {
        final pm = e.value;
        if (pm is! Map<String, Object?>) {
          errors.add('tools.yaml[$id].params.${e.key}: 맵이 필요해요');
          continue;
        }
        params.add(_param(id, e.key, pm, errors));
      }
      tools.add(
        ToolSpec(
          id: id,
          category: f.oneOf('category', toolCategories),
          stage: f.oneOf('stage', stages.isEmpty ? ['?'] : stages),
          sub: f.integer('sub', min: 0, fallback: 0),
          engine: engine,
          tier: tier,
          scope: f.oneOf('scope', scopes),
          accumulate: accumulate,
          presetable: presetable,
          minorHidden: f.flag('minor_hidden', fallback: false),
          macro: kind == 'macro',
          release: f.oneOf('release', releases, fallback: 'must'),
          label: f.str('label', pattern: RegExp(r'^tool[A-Z][A-Za-z0-9]*$')),
          params: params,
          camera: camera,
          credits: credits,
          part: f.map['part'] == null ? null : f.oneOf('part', [for (final p in parts) p.id]),
        ),
      );
    }
    // 한 묶음에서 어떤 도구는 작은 탭에 있고 어떤 도구는 없으면 그 도구가 화면에서 사라진다.
    for (final c in toolCategories) {
      final here = [
        for (final t in tools)
          if (t.category == c) t,
      ];
      if (here.any((t) => t.part != null)) {
        for (final t in here) {
          if (t.part == null) errors.add('tools.yaml[${t.id}]: $c 묶음은 part 가 필요해요');
        }
      }
    }
    return ToolsSpec(policy, categories, stages, tools, parts: parts);
  }

  static ParamSpec _param(String toolId, String name, Map<String, Object?> m, List<String> errors) {
    final f = Fields('tools.yaml[$toolId].params.$name', m, errors)
      ..onlyKeys({'type', 'min', 'max', 'default', 'values', 'kind'});
    final type = f.oneOf('type', paramTypes.keys);
    int? min;
    int? max;
    var def = m['default'];
    var values = const <String>[];
    switch (type) {
      case 'int':
        min = f.integer('min');
        max = f.integer('max');
        if (min >= max) errors.add('${f.where}: min < max 여야 해요');
        final d = f.integer('default', min: min, max: max);
        def = d;
        if (min < 0 && min != -max) errors.add('${f.where}: 양방향 슬라이더는 -n~n 이어야 해요');
      case 'angle':
        def = f.integer('default', min: 0, max: 359);
      case 'bool':
        def = f.flag('default');
      case 'enum':
        values = f.strings('values');
        if (values.length < 2) errors.add('${f.where}: values 가 2개 이상 필요해요');
        def = f.oneOf('default', values.isEmpty ? ['?'] : values);
      case 'color':
        def = f.str('default', pattern: _hex6).toUpperCase();
        // 고를 색 동그라미 (화장 팔레트). 있으면 모두 #RRGGBB 이고 기본색이 들어 있어야 한다.
        if (m.containsKey('values')) {
          values = [for (final v in f.strings('values')) v.toUpperCase()];
          for (final v in values) {
            if (!_hex6.hasMatch(v)) errors.add('${f.where}: values 의 "$v" 는 #RRGGBB 가 아니에요');
          }
          if (values.toSet().length != values.length) {
            errors.add('${f.where}: values 에 같은 색이 두 번 있어요');
          }
          if (!values.contains(def)) errors.add('${f.where}: default 가 values 안에 있어야 해요');
        }
      case 'asset':
        f.str('kind', pattern: RegExp(r'^[a-z_]+$'));
        def = null;
      default:
        if (def != null) errors.add('${f.where}: $type 은 default 를 쓰지 않아요');
    }
    return ParamSpec(name, type, min, max, def, values, m['kind'] as String?);
  }

  final Map<String, int> policy;
  final List<CategorySpec> categories;
  final List<String> stages;
  final List<CategorySpec> parts;
  final List<ToolSpec> tools;
}

// ───────────────────────── filters.yaml ─────────────────────────

const filterEffects = [
  'grain',
  'vignette',
  'halation',
  'dust',
  'sparkle',
  'bloom',
  'flash',
  'soft',
  'chroma',
];
const sparkleStyles = ['star', 'cross', 'heart', 'snow', 'rainbow', 'gold'];
const sparkleSources = ['highlights', 'glasses', 'face', 'all'];
const filterExemptions = ['gray_ramp'];

class FilterSpec {
  new({
    required this.id,
    required this.version,
    required this.category,
    required this.label,
    required this.rear,
    required this.front,
    required this.frontLut,
    required this.effects,
    required this.tonal,
    required this.exempt,
    required this.sha256,
    required this.skinProtect,
    this.frontSha256,
    this.sparkleStyle,
    this.sparkleSource,
    this.toneGuard = false,
    this.server = false,
    this.names = const {},
    this.hidden = false,
  });

  final String id;
  final String version;
  final String category;

  /// ARB 키. 서버로 내는 필터(ship: server)는 앱에 문구가 없어서 '' 이고 [names] 를 쓴다.
  final String label;

  /// ship: server — 앱에 넣지 않고 서버 목록으로 내보낸다 (ADR 0071).
  final bool server;

  /// 서버 필터 이름 (언어 → 이름).
  final Map<String, String> names;

  /// 서버 필터를 새로 고르지 못하게 숨긴다. 한 번 낸 필터는 지우지 않고 이것으로 내린다 (ADR 0071).
  final bool hidden;
  final int rear;
  final int? front;
  final String? frontLut;
  final Map<String, int> effects;
  final bool tonal;
  final List<String> exempt;
  final String? sha256;

  /// 전면 전용 LUT 의 지문.
  final String? frontSha256;
  final String? sparkleStyle;
  final String? sparkleSource;

  /// 0~100. 피부 마스크 위 보호 강도.
  final int skinProtect;

  /// LUT 를 구울 때 하이라이트·검정 보호를 넣는지 (recipe.dart toneGuard).
  /// 생략하면 [toneGuardCategories] 카테고리만 켠다.
  final bool toneGuard;

  /// 색표 PNG 자리. 앱 필터는 [builtInLutDir] (앱에 넣지 않고 폰이 레시피로 굽는다 — 이 PNG 는 검사·지문의 기준),
  /// 서버 필터는 [serverLutDir] (서버가 그대로 내려 준다).
  String get _dir => server ? serverLutDir : builtInLutDir;
  String get lutFile => '$_dir/${id}_v$version.png';
  String? get frontLutFile => frontLut == null ? null : '$_dir/${frontLut}_v$version.png';
}

/// 앱 안 필터 색표 PNG (`bc_tool lut bake` 가 굽고 `lut verify` 가 잰다). 앱에는 레시피만 실린다 (ADR 0078).
const builtInLutDir = 'design/filters/luts';

/// 서버로 내는 필터의 색표를 두는 곳 (앱 assets 밖, `bc_tool filters push` 가 올린다).
const serverLutDir = 'design/filters/server_luts';

/// 서버 필터 이름의 최대 글자 수 (필터 띠 칸에 들어가는 길이).
const serverFilterNameMax = 10;

/// 하이라이트·검정 보호를 기본으로 켜는 카테고리 — 자연스러움이 목표인 묶음.
/// 필름·디카·무드처럼 날린 흰색·뜬 검정이 의도인 묶음은 끈다 (필터마다 tone_guard 로 바꿀 수 있다).
const toneGuardCategories = {'portrait', 'daily', 'tone'};

class FiltersSpec {
  new(this.lutSize, this.frontScale, this.categories, this.filters);

  factory parse(Map<String, Object?> y, List<String> errors) {
    final root = Fields('filters.yaml', y, errors)
      ..onlyKeys({'lut_size', 'front_scale', 'skin_protect_default', 'categories', 'filters'});
    final skinDefault = root.integer('skin_protect_default', min: 0, max: 100);
    final size = root.integer('lut_size', min: 17, max: 65);
    final frontScale = root.number('front_scale');
    if (frontScale <= 0 || frontScale > 1) errors.add('filters.yaml.front_scale: 0~1 이어야 해요');
    final categories = <CategorySpec>[];
    for (final c in root.objects('categories')) {
      final f = Fields('filters.yaml.categories', c, errors)..onlyKeys({'id', 'label'});
      categories.add(
        CategorySpec(
          f.str('id', pattern: RegExp(r'^[a-z]+$')),
          f.str('label', pattern: RegExp(r'^filterCat[A-Z][A-Za-z0-9]*$')),
        ),
      );
    }
    final catIds = {for (final c in categories) c.id};
    final filters = <FilterSpec>[];
    final seen = <String>{};
    for (final m in root.objects('filters')) {
      final id = m['id'] is String ? m['id']! as String : '?';
      final f = Fields('filters.yaml[$id]', m, errors)
        ..onlyKeys({
          'id',
          'version',
          'category',
          'label',
          'intensity',
          'variants',
          'effects',
          'pass',
          'tonal',
          'exempt',
          'sha256',
          'sparkle_style',
          'sparkle_source',
          'skin_protect',
          'tone_guard',
          'ship',
          'name',
          'hidden',
        })
        ..str('id', pattern: RegExp(r'^[a-z]+_[a-z0-9_]+$'));
      if (!seen.add(id)) errors.add('filters.yaml[$id]: id 가 겹쳐요');
      final category = f.oneOf('category', catIds.isEmpty ? ['?'] : catIds);
      if (!id.startsWith('${category}_')) {
        errors.add('filters.yaml[$id]: id 는 카테고리 이름으로 시작해야 해요 (${category}_…)');
      }
      final intensity = Fields('filters.yaml[$id].intensity', f.obj('intensity'), errors)
        ..onlyKeys({'rear', 'front'});
      final variants = Fields(
        'filters.yaml[$id].variants',
        f.obj('variants', optional: true),
        errors,
      )..onlyKeys({'front_lut', 'front_sha256'});
      final effects = <String, int>{};
      for (final e in f.obj('effects', optional: true).entries) {
        if (!filterEffects.contains(e.key)) {
          errors.add('filters.yaml[$id].effects: 모르는 효과 ${e.key} (${filterEffects.join(', ')})');
        }
        final v = e.value;
        if (v is! int || v < 0 || v > 100) {
          errors.add('filters.yaml[$id].effects.${e.key}: 0~100 정수여야 해요');
        } else {
          effects[e.key] = v;
        }
      }
      if ((m['sparkle_style'] != null || m['sparkle_source'] != null) &&
          effects['sparkle'] == null) {
        errors.add('filters.yaml[$id]: sparkle_style / sparkle_source 는 effects.sparkle 과 함께 써요');
      }
      final tonal = f.flag('tonal', fallback: false);
      final skin = f.integer('skin_protect', min: 0, max: 100, fallback: tonal ? 0 : skinDefault);
      if (tonal && skin != 0) errors.add('filters.yaml[$id]: tonal 필터는 skin_protect: 0 이어야 해요');
      final exempt = f.strings('exempt', optional: true);
      for (final e in exempt) {
        if (!filterExemptions.contains(e)) errors.add('filters.yaml[$id].exempt: 모르는 예외 $e');
      }
      final server = f.oneOf('ship', const ['app', 'server'], fallback: 'app') == 'server';
      final names = <String, String>{};
      if (server) {
        if (m['label'] != null) {
          errors.add('filters.yaml[$id]: 서버 필터는 label 대신 name: {ko, en} 을 써요');
        }
        final n = Fields('filters.yaml[$id].name', f.obj('name'), errors)..onlyKeys({'ko', 'en'});
        for (final lang in const ['ko', 'en']) {
          final v = n.str(lang);
          if (v.runes.length > serverFilterNameMax) {
            errors.add(
              'filters.yaml[$id].name.$lang: $serverFilterNameMax자 이하 (지금 ${v.runes.length}자)',
            );
          }
          names[lang] = v;
        }
      } else if (m['name'] != null || m['hidden'] != null) {
        errors.add('filters.yaml[$id]: name·hidden 은 ship: server 필터만 써요 (앱 필터는 label)');
      }
      filters.add(
        FilterSpec(
          id: id,
          version: f.str('version', pattern: RegExp(r'^\d+\.\d+$')),
          category: category,
          label: server ? '' : f.str('label', pattern: RegExp(r'^filter[A-Z][A-Za-z0-9]*$')),
          server: server,
          names: names,
          hidden: f.flag('hidden', fallback: false),
          rear: intensity.integer('rear', min: 0, max: 100),
          front: intensity.optInt('front', min: 0, max: 100),
          frontLut: variants.optStr('front_lut', pattern: RegExp(r'^[a-z0-9_]+$')),
          frontSha256: variants.optStr('front_sha256', pattern: RegExp(r'^[0-9a-f]{64}$')),
          effects: effects,
          tonal: tonal,
          skinProtect: skin,
          exempt: exempt,
          sha256: f.optStr('sha256', pattern: RegExp(r'^[0-9a-f]{64}$')),
          sparkleStyle: m['sparkle_style'] == null ? null : f.oneOf('sparkle_style', sparkleStyles),
          sparkleSource: m['sparkle_source'] == null
              ? null
              : f.oneOf('sparkle_source', sparkleSources),
          toneGuard: f.flag('tone_guard', fallback: toneGuardCategories.contains(category)),
        ),
      );
    }
    for (final c in categories) {
      if (!filters.any((x) => x.category == c.id)) {
        errors.add('filters.yaml.categories[${c.id}]: 필터가 없는 카테고리는 숨겨지지 않으니 빼 주세요');
      }
    }
    return FiltersSpec(size, frontScale, categories, filters);
  }

  final int lutSize;
  final double frontScale;
  final List<CategorySpec> categories;
  final List<FilterSpec> filters;

  /// [f] 가 쓰는 색표 전부: 기본 한 장, 있으면 전면 전용 한 장. 굽기·지문·검사가 모두 이 목록을 돈다.
  List<LutFile> lutsOf(FilterSpec f) => [
    (id: f.id, path: f.lutFile, sha256: f.sha256, intensity: f.rear / 100),
    if (f.frontLut case final front?)
      (
        id: front,
        path: f.frontLutFile!,
        sha256: f.frontSha256,
        intensity: (f.front ?? (f.rear * frontScale).round()) / 100,
      ),
  ];
}

/// 색표 한 장: 레시피 id (design/filters/{id}.yaml), PNG 경로, 적어 둔 지문, 앱 기본 강도 (0~1).
typedef LutFile = ({String id, String path, String? sha256, double intensity});

// ───────────────────────── permissions.yaml ─────────────────────────

class PermissionKindSpec {
  new(this.id, this.enabled, this.rationale, this.deniedBody, this.when);

  final String id;
  final bool enabled;

  /// title, body, allow 의 ARB 키. null 이면 시스템 창만.
  final Map<String, String>? rationale;
  final String? deniedBody;
  final String when;
}

class AndroidPermissionSpec {
  new(
    this.name,
    this.kind,
    this.minSdk,
    this.maxSdk,
    this.enabled,
    this.note, {
    this.strip = false,
  });

  /// 라이브러리가 넣은 선언도 뺀다.
  final bool strip;

  final String name;
  final String? kind;
  final int? minSdk;
  final int? maxSdk;
  final bool enabled;
  final String? note;
}

class IosUsageSpec {
  new(this.key, this.kind, this.enabled, this.text);

  final String key;
  final String kind;
  final bool enabled;

  /// locale → 문구.
  final Map<String, String> text;
}

class QueryIntentSpec {
  new(this.action, this.mime);

  final String action;
  final String? mime;
}

class PermissionsSpec {
  new({
    required this.kinds,
    required this.android,
    required this.queries,
    required this.queryIntents,
    required this.androidNever,
    required this.iosUsage,
    required this.iosFlags,
    required this.querySchemes,
    required this.iosNever,
  });

  factory parse(Map<String, Object?> y, List<String> errors) {
    final root = Fields('permissions.yaml', y, errors)..onlyKeys({'kinds', 'android', 'ios'});
    final kinds = <PermissionKindSpec>[];
    for (final k in root.objects('kinds')) {
      final f = Fields('permissions.yaml.kinds', k, errors)
        ..onlyKeys({'id', 'when', 'rationale', 'denied', 'enabled'});
      final id = f.str('id', pattern: RegExp(r'^[a-z][A-Za-z]*$'));
      final r = f.optObj('rationale');
      Map<String, String>? rationale;
      if (r != null) {
        final rf = Fields('permissions.yaml.kinds[$id].rationale', r, errors)
          ..onlyKeys({'title', 'body', 'allow'});
        rationale = {
          'title': rf.str('title', pattern: _arbKey),
          'body': rf.str('body', pattern: _arbKey),
          'allow': rf.str('allow', pattern: _arbKey),
        };
      }
      final d = f.optObj('denied');
      final denied = d == null
          ? null
          : (Fields(
              'permissions.yaml.kinds[$id].denied',
              d,
              errors,
            )..onlyKeys({'body'})).str('body', pattern: _arbKey);
      kinds.add(
        PermissionKindSpec(id, f.flag('enabled', fallback: true), rationale, denied, f.str('when')),
      );
    }
    final kindIds = {for (final k in kinds) k.id};
    final a = Fields('permissions.yaml.android', root.obj('android'), errors)
      ..onlyKeys({'permissions', 'queries', 'query_intents', 'never'});
    final android = <AndroidPermissionSpec>[];
    for (final m in a.objects('permissions')) {
      final f = Fields('permissions.yaml.android.permissions', m, errors)
        ..onlyKeys({
          'name',
          'kind',
          'min_sdk',
          'max_sdk',
          'play_declaration',
          'enabled',
          'strip',
          'note',
        });
      final kind = m['kind'] == null ? null : f.oneOf('kind', kindIds);
      android.add(
        AndroidPermissionSpec(
          f.str('name', pattern: RegExp(r'^[a-z][a-z0-9_.]*\.[A-Z_]+$')),
          kind,
          f.optInt('min_sdk', min: 21),
          f.optInt('max_sdk', min: 21),
          f.flag('enabled', fallback: true),
          f.optStr('note'),
          strip: f.flag('strip', fallback: false),
        ),
      );
    }
    final intents = <QueryIntentSpec>[];
    for (final m in a.objects('query_intents', optional: true)) {
      final f = Fields('permissions.yaml.android.query_intents', m, errors)
        ..onlyKeys({'action', 'mime', 'note'});
      intents.add(QueryIntentSpec(f.str('action'), f.optStr('mime')));
    }
    final i = Fields('permissions.yaml.ios', root.obj('ios'), errors)
      ..onlyKeys({'usage', 'flags', 'query_schemes', 'never'});
    final usage = <IosUsageSpec>[];
    for (final m in i.objects('usage')) {
      final key = m['key'] is String ? m['key']! as String : '?';
      final f = Fields('permissions.yaml.ios.usage[$key]', m, errors);
      final text = <String, String>{};
      for (final e in m.entries) {
        if (const {'key', 'kind', 'enabled'}.contains(e.key)) continue;
        if (e.value is String) {
          text[e.key] = e.value! as String;
        } else {
          errors.add('${f.where}.${e.key}: 문구는 문자열이어야 해요');
        }
      }
      usage.add(
        IosUsageSpec(
          f.str('key', pattern: RegExp(r'^NS[A-Za-z]+UsageDescription$')),
          f.oneOf('kind', kindIds),
          f.flag('enabled', fallback: true),
          text,
        ),
      );
    }
    final flags = <String, bool>{};
    for (final e in i.obj('flags', optional: true).entries) {
      if (e.value is bool) {
        flags[e.key] = e.value! as bool;
      } else {
        errors.add('permissions.yaml.ios.flags.${e.key}: true/false 여야 해요');
      }
    }
    return PermissionsSpec(
      kinds: kinds,
      android: android,
      queries: a.strings('queries', optional: true),
      queryIntents: intents,
      androidNever: a.strings('never'),
      iosUsage: usage,
      iosFlags: flags,
      querySchemes: i.strings('query_schemes', optional: true),
      iosNever: i.strings('never'),
    );
  }

  final List<PermissionKindSpec> kinds;
  final List<AndroidPermissionSpec> android;
  final List<String> queries;
  final List<QueryIntentSpec> queryIntents;
  final List<String> androidNever;
  final List<IosUsageSpec> iosUsage;
  final Map<String, bool> iosFlags;
  final List<String> querySchemes;
  final List<String> iosNever;
}

// ───────────────────────── app.yaml ─────────────────────────

class AppSpec {
  new(
    this.displayName,
    this.defaultLocale,
    this.fallbackLocale,
    this.locales,
    this.links, [
    this.login = const {},
  ]);

  factory parse(Map<String, Object?> y, List<String> errors) {
    final f = Fields(
      'app.yaml',
      y,
      errors,
    )..onlyKeys({'display_name', 'default_locale', 'fallback_locale', 'locales', 'links', 'login'});
    final links = <String, String>{};
    final rawLinks = f.obj('links');
    for (final k in linkKeys) {
      final v = rawLinks[k];
      if (v is! String) {
        errors.add('app.yaml.links.$k: 문자열이 필요해요 (아직 없으면 "")');
        continue;
      }
      if (v.isNotEmpty && !v.startsWith('https://')) {
        errors.add('app.yaml.links.$k: https 주소만 써요');
      }
      links[k] = v;
    }
    for (final k in rawLinks.keys) {
      if (!linkKeys.contains(k)) errors.add('app.yaml.links.$k: 모르는 키예요');
    }
    final login = <String, String>{};
    final rawLogin = y['login'];
    if (rawLogin != null && rawLogin is! Map) errors.add('app.yaml.login: 묶음이 필요해요');
    final loginMap = rawLogin is Map ? rawLogin : const <Object?, Object?>{};
    for (final k in loginKeys) {
      final v = loginMap[k] ?? '';
      if (v is! String) {
        errors.add('app.yaml.login.$k: 문자열이 필요해요 (아직 없으면 "")');
        continue;
      }
      if (k == 'kakao_native_app_key') {
        if (v.isNotEmpty && !kakaoAppKey.hasMatch(v)) {
          errors.add('app.yaml.login.$k: 카카오 네이티브 앱 키 모양이 아니에요 (영문 소문자·숫자 32자)');
        }
      } else if (v.isNotEmpty && !googleClientId.hasMatch(v)) {
        errors.add(
          'app.yaml.login.$k: Google OAuth 클라이언트 ID 모양이 아니에요 (…apps.googleusercontent.com)',
        );
      }
      login[k] = v;
    }
    for (final k in loginMap.keys) {
      if (!loginKeys.contains(k)) errors.add('app.yaml.login.$k: 모르는 키예요');
    }
    final locales = f.strings('locales');
    final names = <String, String>{};
    for (final e in f.obj('display_name').entries) {
      if (e.value is String) names[e.key] = e.value! as String;
    }
    for (final l in locales) {
      if (!names.containsKey(l)) errors.add('app.yaml.display_name: $l 이름이 없어요');
    }
    return AppSpec(
      names,
      f.oneOf('default_locale', locales.isEmpty ? ['?'] : locales),
      f.oneOf('fallback_locale', locales.isEmpty ? ['?'] : locales),
      locales,
      links,
      login,
    );
  }

  static const linkKeys = ['terms', 'privacy', 'support'];

  /// 로그인 공개값 (비밀 아님). Google 서버용(웹) ID 는 Android·iOS 가 ID 토큰의 aud 로 쓴다.
  /// 카카오 네이티브 앱 키는 앱이 SDK 를 켜는 데 쓰고, 서버 BC_KAKAO_APP_KEYS 에도 넣는다 (ID 토큰 aud).
  static const loginKeys = [
    'google_server_client_id',
    'google_ios_client_id',
    'kakao_native_app_key',
  ];
  static final kakaoAppKey = RegExp(r'^[0-9a-f]{32}$');

  /// 카카오 로그인 뒤 앱으로 돌아올 주소 (`kakao{앱 키}`, 카카오 Flutter 시작하기 문서). 키가 없으면 null.
  String? get kakaoUrlScheme {
    final key = login['kakao_native_app_key'] ?? '';
    return key.isEmpty ? null : 'kakao$key';
  }

  static final googleClientId = RegExp(r'^[0-9]+-[a-z0-9]+\.apps\.googleusercontent\.com$');

  /// 키 → 공개값. 빈 문자열이면 아직 없음 → 앱이 그 로그인을 숨긴다.
  final Map<String, String> login;

  /// iOS 가 Google 로그인 뒤 돌아올 주소 = 클라이언트 ID 를 뒤집은 것 (Google Sign-In iOS 안내).
  String? get googleIosUrlScheme {
    final id = login['google_ios_client_id'] ?? '';
    if (id.isEmpty) return null;
    return 'com.googleusercontent.apps.${id.replaceAll('.apps.googleusercontent.com', '')}';
  }

  /// 키 → https 주소. 빈 문자열은 아직 정하지 않은 것.
  final Map<String, String> links;
  final Map<String, String> displayName;
  final String defaultLocale;
  final String fallbackLocale;
  final List<String> locales;
}

// ───────────────────────── tracking_plan.yaml ─────────────────────────

class EventPropSpec {
  new(this.name, this.type, this.values);

  final String name;
  final String type;
  final List<String> values;
}

class EventSpec {
  new(this.name, this.props);

  final String name;
  final List<EventPropSpec> props;
}

class TrackingSpec {
  new(this.forbidden, this.events);

  factory parse(Map<String, Object?> y, List<String> errors) {
    final root = Fields('tracking_plan.yaml', y, errors)..onlyKeys({'forbidden_props', 'events'});
    final events = <EventSpec>[];
    final seen = <String>{};
    for (final m in root.objects('events')) {
      final f = Fields('tracking_plan.yaml.events', m, errors)..onlyKeys({'name', 'props'});
      final name = f.str('name', pattern: RegExp(r'^[a-z]+(_[a-z0-9]+)+$|^[a-z]+$'));
      if (!seen.add(name)) errors.add('tracking_plan.yaml[$name]: 이름이 겹쳐요');
      final props = <EventPropSpec>[];
      for (final e in f.obj('props', optional: true).entries) {
        final pm = e.value;
        if (pm is! Map<String, Object?>) {
          errors.add('tracking_plan.yaml[$name].${e.key}: 맵이 필요해요');
          continue;
        }
        final pf = Fields('tracking_plan.yaml[$name].${e.key}', pm, errors)
          ..onlyKeys({'type', 'values'});
        final type = pf.oneOf('type', const ['string', 'int', 'bool', 'enum', 'string_list']);
        final values = type == 'enum' ? pf.strings('values') : const <String>[];
        if (!RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(e.key)) {
          errors.add('tracking_plan.yaml[$name].${e.key}: 속성 이름은 snake_case 여야 해요');
        }
        props.add(EventPropSpec(e.key, type, values));
      }
      events.add(EventSpec(name, props));
    }
    return TrackingSpec(root.strings('forbidden_props'), events);
  }

  final List<String> forbidden;
  final List<EventSpec> events;
}

// ───────────────────────── remote_config.yaml ─────────────────────────

class RemoteKeySpec {
  new(this.key, this.type, this.defaultValue, this.desc);

  final String key;
  final String type;
  final Object defaultValue;
  final String desc;
}

class RemoteConfigSpec {
  new(this.keys);

  factory parse(Map<String, Object?> y, List<String> errors) {
    final root = Fields('remote_config.yaml', y, errors)..onlyKeys({'keys'});
    final keys = <RemoteKeySpec>[];
    for (final m in root.objects('keys')) {
      final f = Fields('remote_config.yaml.keys', m, errors)
        ..onlyKeys({'key', 'type', 'default', 'desc'});
      final key = f.str('key', pattern: RegExp(r'^[a-z][a-z0-9_]*$'));
      final type = f.oneOf('type', const ['bool', 'int', 'double', 'string']);
      final def = switch (type) {
        'bool' => f.flag('default'),
        'int' => f.integer('default'),
        'double' => f.number('default'),
        _ => f.str('default'),
      };
      keys.add(RemoteKeySpec(key, type, def, f.str('desc')));
    }
    return RemoteConfigSpec(keys);
  }

  final List<RemoteKeySpec> keys;
}

// ───────────────────────── entitlements.yaml ─────────────────────────

class ProductSpec {
  new(this.m);

  final Map<String, Object?> m;
  String get id => m['id']! as String;
  String get type => m['type']! as String;
}

class EntitlementsSpec {
  new(this.entitlements, this.products);

  factory parse(Map<String, Object?> y, List<String> errors) {
    final root = Fields('entitlements.yaml', y, errors)..onlyKeys({'entitlements', 'products'});
    final ents = [
      for (final e in root.objects('entitlements'))
        (Fields('entitlements.yaml.entitlements', e, errors)..onlyKeys({'id', 'desc'})).str('id'),
    ];
    final products = <ProductSpec>[];
    for (final m in root.objects('products')) {
      final id = m['id'] is String ? m['id']! as String : '?';
      final f = Fields('entitlements.yaml[$id]', m, errors)
        ..onlyKeys({
          'id',
          'type',
          'period',
          'trial',
          'entitlement',
          'app_store',
          'play',
          'suggested_krw',
          'primary',
          'remote_flag',
          'grants',
          'tier',
        })
        ..str('id', pattern: RegExp(r'^[a-z][a-z0-9_]*$'))
        ..str('app_store', pattern: RegExp(r'^com\.beautychange\.app\.[a-z0-9.]+$'))
        ..integer('suggested_krw', min: 100);
      final type = f.oneOf('type', const ['subscription', 'non_consumable', 'consumable']);
      final play = Fields('entitlements.yaml[$id].play', f.obj('play'), errors)
        ..onlyKeys({'product', 'base_plan'})
        ..str('product');
      if (type == 'subscription') {
        f.str('period', pattern: RegExp(r'^P\d+[DWMY]$'));
        play.str('base_plan');
      }
      if (m['trial'] != null) f.str('trial', pattern: RegExp(r'^P\d+[DW]$'));
      if (m['entitlement'] != null) f.oneOf('entitlement', ents);
      if (m['tier'] != null) {
        f.oneOf('tier', const ['pro', 'plus']);
        if (m['entitlement'] == null) {
          errors.add('entitlements.yaml[$id]: tier 는 이용 권한이 있는 상품에만 써요');
        }
      }
      // 그림 묶음(credits)은 팔지 않는다 (ADR 0077). 소모품은 grants(주는 이용 권한)가 있어야 한다.
      if (type == 'consumable' && m['grants'] == null) {
        errors.add('entitlements.yaml[$id]: 소모품은 grants 가 필요해요 (그림 묶음은 팔지 않음, ADR 0077)');
      }
      products.add(ProductSpec(m));
    }
    if (products.where((p) => p.m['primary'] == true).length != 1) {
      errors.add('entitlements.yaml: primary 상품은 정확히 1개여야 해요');
    }
    return EntitlementsSpec(ents, products);
  }

  final List<String> entitlements;
  final List<ProductSpec> products;
}

// ───────────────────────── design_tokens.json ─────────────────────────

class TokensSpec {
  new(this.json);

  factory parse(Map<String, Object?> json, List<String> errors) {
    final colors = json['color'];
    if (colors is! Map<String, Object?> || colors['dark'] is! Map || colors['light'] is! Map) {
      if (json.isNotEmpty) errors.add('design_tokens.json: color.dark / color.light 가 필요해요');
    } else {
      final dark = (colors['dark']! as Map).keys.toSet();
      final light = (colors['light']! as Map).keys.toSet();
      if (dark.length != light.length || !dark.containsAll(light)) {
        errors.add('design_tokens.json: dark 와 light 의 색 이름이 같아야 해요');
      }
      for (final mode in ['dark', 'light']) {
        for (final e in (colors[mode]! as Map).entries) {
          if (e.value is! String ||
              !RegExp(r'^#([0-9A-Fa-f]{6}|[0-9A-Fa-f]{8})$').hasMatch(e.value as String)) {
            errors.add('design_tokens.json.color.$mode.${e.key}: #RRGGBB 또는 #AARRGGBB 여야 해요');
          }
        }
      }
    }
    return TokensSpec(json);
  }

  final Map<String, Object?> json;

  Map<String, String> colors(String mode) => {
    for (final e in ((json['color']! as Map)[mode]! as Map).entries)
      e.key as String: e.value as String,
  };

  Map<String, num> group(String name) => {
    for (final e in (json[name]! as Map).entries) e.key as String: e.value as num,
  };
}

// ───────────────────────── face_effects.yaml ─────────────────────────

class FaceEffectSpec {
  new({
    required this.id,
    required this.group,
    required this.glitter,
    required this.tier,
    required this.label,
    required this.recipe,
  });

  final String id;
  final String group;
  final int glitter;
  final String tier;
  final String label;

  /// `design/effects/<id>.json` 의 값 (줄바꿈 없는 JSON).
  final String recipe;
}

class FaceEffectsSpec {
  new(this.groups, this.effects, this.colors, this.words);

  factory parse(
    Map<String, Object?> y,
    List<String> errors,
    String Function(String id) readRecipe,
  ) {
    final root = Fields('face_effects.yaml', y, errors)
      ..onlyKeys({'groups', 'effects', 'colors', 'words'});
    final w = Fields('face_effects.yaml.words', root.obj('words'), errors)
      ..onlyKeys({'model', 'max_chars', 'daily'});
    final words = (
      model: w.str('model', pattern: RegExp(r'^[a-z0-9.-]+$')),
      maxChars: w.integer('max_chars', min: 10, max: 300),
      daily: w.integer('daily', min: 1, max: 1000),
    );
    final colors = [for (final c in (y['colors'] as List<Object?>?) ?? const []) '$c'];
    for (final c in colors) {
      if (!RegExp(r'^#[0-9A-F]{6}$').hasMatch(c)) {
        errors.add('face_effects.yaml.colors: #RRGGBB 가 아니에요 ($c)');
      }
    }
    if (colors.toSet().length != colors.length) {
      errors.add('face_effects.yaml.colors: 같은 색이 두 번 있어요');
    }
    final groups = <CategorySpec>[];
    for (final g in root.objects('groups')) {
      final f = Fields('face_effects.yaml.groups', g, errors)..onlyKeys({'id', 'label'});
      groups.add(
        CategorySpec(
          f.str('id', pattern: RegExp(r'^[a-z]+$')),
          f.str('label', pattern: RegExp(r'^faceEffectGroup[A-Z][A-Za-z]*$')),
        ),
      );
    }
    final groupIds = {for (final g in groups) g.id};
    final effects = <FaceEffectSpec>[];
    final seen = <String>{};
    for (final m in root.objects('effects')) {
      final id = m['id'] is String ? m['id']! as String : '?';
      final f = Fields('face_effects.yaml[$id]', m, errors)
        ..onlyKeys({'id', 'group', 'glitter', 'tier', 'label'})
        ..str('id', pattern: RegExp(r'^[a-z][a-z0-9_]*$'));
      if (!seen.add(id)) errors.add('face_effects.yaml[$id]: id 가 겹쳐요');
      effects.add(
        FaceEffectSpec(
          id: id,
          group: f.oneOf('group', groupIds.isEmpty ? ['?'] : groupIds),
          glitter: f.integer('glitter', min: 0, max: 100),
          tier: f.oneOf('tier', const ['free', 'pro']),
          label: f.str('label', pattern: RegExp(r'^faceEffect[A-Z][A-Za-z0-9]*$')),
          recipe: _recipe(id, readRecipe, errors),
        ),
      );
    }
    return FaceEffectsSpec(groups, effects, colors, words);
  }

  /// 값 파일이 쓸 수 있는 재료. 앱의 `FxRecipe` 와 같아야 한다.
  static const materials = {'scatter', 'gems', 'tint', 'art', 'glasses'};

  static String _recipe(String id, String Function(String id) read, List<String> errors) {
    final where = 'design/effects/$id.json';
    try {
      final json = jsonDecode(read(id));
      final layers = json is Map<String, Object?> ? json['layers'] : null;
      if (layers is! List<Object?> || layers.isEmpty) {
        errors.add('$where: layers 가 비었어요');
        return '{}';
      }
      for (final l in layers) {
        if (l is! Map<String, Object?> || l.length != 1 || !materials.contains(l.keys.first)) {
          errors.add('$where: 모르는 재료 $l');
        }
      }
      json as Map<String, Object?>;
      final eyes = json['eyes'] ?? 0;
      if (eyes is! int || eyes < 0 || eyes > 40) {
        errors.add('$where: eyes(눈 크기)는 0~40 정수예요 (그보다 크면 다른 사람 눈이 돼요)');
      }
      if (json['skin'] case final skin?) {
        final ok =
            skin is Map<String, Object?> &&
            skin.keys.every(const {'smooth', 'texture'}.contains) &&
            skin.values.every((v) => v is int && v >= 0 && v <= 60);
        if (!ok) errors.add('$where: skin 은 smooth·texture 0~60 정수예요 (그보다 세면 도자기 피부가 돼요)');
      }
      return jsonEncode(json);
    } on Object catch (e) {
      errors.add('$where: 읽을 수 없어요 ($e)');
      return '{}';
    }
  }

  final List<CategorySpec> groups;
  final List<FaceEffectSpec> effects;

  /// 내 효과 만들기에서 고르는 색 `#RRGGBB`.
  final List<String> colors;

  /// 말로 만들기 (ADR 0068).
  final ({String model, int maxChars, int daily}) words;
}
