import 'dart:convert';

import 'package:bc_tool/src/gen/output.dart';
import 'package:bc_tool/src/yaml_util.dart';

/// scene 부품. 이 순서대로 프롬프트를 짠다.
const scenePartOrder = ['subject', 'place', 'light', 'look', 'camera', 'wardrobe', 'layout'];
const aiTemplateSizes = ['portrait', 'square', 'landscape'];

/// 템플릿 size 값: 정해진 셋 + match (서버가 첫 사진 비율에 맞춰 크기를 정한다 — 말로 고치기처럼 원본을 그대로 두는 것).
const List<String> aiTemplateSizeChoices = [...aiTemplateSizes, 'match'];

class AiSlotSpec {
  const new(this.slot, this.label, {required this.otherPerson});
  final String slot;
  final String label;
  final bool otherPerson;
}

/// 고르기 단추 한 묶음 (옷·배경…). [choices] 는 ARB 키이고, 그 말이 그대로 프롬프트 칸에 들어간다.
class AiOptionSpec {
  const new(this.id, this.label, this.choices);
  final String id;
  final String label;
  final List<String> choices;
}

class AiTemplateSpec {
  const new({
    required this.id,
    required this.category,
    required this.label,
    required this.desc,
    required this.inputs,
    required this.credits,
    required this.size,
    required this.customPrompt,
    required this.scene,
    this.cover,
    this.listed = true,
    this.promptRequired = false,
    this.mask = false,
    this.agent = false,
    this.options = const [],
  });

  final String id;
  final String category;
  final String label;
  final String desc;
  final List<AiSlotSpec> inputs;
  final int credits;
  final String size;
  final bool customPrompt;
  final Map<String, String> scene;

  /// 표지(예시) 사진. apps/mobile 기준 경로. 없으면 앱이 묶음 색 카드로 그린다.
  final String? cover;

  /// false 면 템플릿 목록에 안 보이고 다른 화면(AI 탭)에서만 쓴다.
  final bool listed;

  /// true 면 '더 적기' 말이 꼭 있어야 한다 (말로 고치기 — 말이 없으면 할 일이 없다).
  final bool promptRequired;

  /// true 면 붓으로 칠한 마스크(PNG, 알파 0 = 고칠 곳)가 꼭 있어야 한다 (지우기). 사진 칸은 하나만.
  final bool mask;

  /// true 면 소담(AI 에이전트)이 받는다 (ADR 0075): 사진 0~[AiTemplatesSpec.agentMaxPhotos] 장 + 말 →
  /// 소담이 한 줄씩 알려 주며 그릴지 말로 답할지 정한다. 그림을 안 그리면 크레딧을 돌려준다.
  final bool agent;

  final List<AiOptionSpec> options;
}

class AiTemplatesSpec {
  const new({
    required this.model,
    required this.quality,
    required this.rules,
    required this.promptMaxChars,
    required this.maxVariants,
    required this.maxInputBytes,
    required this.sizes,
    required this.categories,
    required this.templates,
    this.agentModel = '',
    this.agentHelper = '',
    this.agentMaxPhotos = 0,
    this.agentDaily = 0,
    this.memoryMax = 0,
    this.memoryDays = 0,
    this.prices = const {},
    this.cacheWriteMult = 1,
    this.dailyUsd = 0,
    this.userDailyUsd = 0,
  });

  factory empty() => const AiTemplatesSpec(
    model: '',
    quality: 'medium',
    rules: [],
    promptMaxChars: 0,
    maxVariants: 1,
    maxInputBytes: 0,
    sizes: {},
    categories: [],
    templates: [],
  );

  factory parse(Map<String, Object?> y, List<String> errors) {
    const where = 'ai_templates.yaml';
    final root = Fields(where, y, errors)
      ..onlyKeys({'defaults', 'limits', 'sizes', 'categories', 'templates', 'agent', 'costs'});
    final d = Fields('$where.defaults', root.obj('defaults'), errors)
      ..onlyKeys({'model', 'quality', 'rules'});
    final lim = Fields('$where.limits', root.obj('limits'), errors)
      ..onlyKeys({'prompt_max_chars', 'max_variants', 'max_input_bytes'});
    // 소담 묶음은 소담 템플릿(agent: true)이 있을 때만 꼭 있어야 한다.
    final hasAgent = y.containsKey('agent');
    final ag = hasAgent
        ? (Fields('$where.agent', root.obj('agent'), errors)
            ..onlyKeys({'model', 'helper', 'max_photos', 'daily', 'memory_max', 'memory_days'}))
        : null;
    // 요금·하루 달러 한도 (소담 costs.py). 소담·템플릿이 쓰는 모델은 다 요금이 있어야 한다.
    final c = Fields('$where.costs', root.obj('costs'), errors)
      ..onlyKeys({'cache_write_mult', 'daily_usd', 'user_daily_usd', 'prices'});
    final prices = <String, List<double>>{};
    final pricesRaw = c.obj('prices');
    for (final MapEntry(:key, :value) in pricesRaw.entries) {
      final ok =
          value is List && value.length == 3 && value.every((n) => n is num && n >= 0 && n < 1000);
      if (!ok) {
        errors.add('$where.costs.prices.$key: [입력, 캐시 입력, 출력] 세 숫자 (\$ / 1M 토큰)');
        continue;
      }
      prices[key] = [for (final n in value) (n as num).toDouble()];
      if (prices[key]![1] > prices[key]![0]) {
        errors.add('$where.costs.prices.$key: 캐시 입력이 입력보다 비싸요');
      }
    }
    final cacheWriteMult = c.number('cache_write_mult');
    if (cacheWriteMult < 1 || cacheWriteMult > 3) {
      errors.add('$where.costs.cache_write_mult: 1~3');
    }
    final dailyUsd = c.number('daily_usd');
    final userDailyUsd = c.number('user_daily_usd');
    if (dailyUsd <= 0 || userDailyUsd <= 0 || userDailyUsd > dailyUsd) {
      errors.add('$where.costs: 하루 한도는 0보다 크고, 한 사람 값이 서버 전체보다 크면 안 돼요');
    }
    final sizesRaw = root.obj('sizes');
    final sizes = <String, String>{};
    for (final k in aiTemplateSizes) {
      final v = sizesRaw[k];
      if (v is! String || !RegExp(r'^\d{3,4}x\d{3,4}$').hasMatch(v)) {
        errors.add('$where.sizes.$k: 1024x1536 같은 모양이어야 해요');
      } else {
        sizes[k] = v;
      }
    }
    final categories = <({String id, String label})>[];
    for (final c in root.objects('categories')) {
      final f = Fields('$where.categories', c, errors)..onlyKeys({'id', 'label'});
      categories.add((
        id: f.str('id', pattern: RegExp(r'^[a-z]+$')),
        label: f.str('label', pattern: RegExp(r'^aiTplCat[A-Z][A-Za-z0-9]*$')),
      ));
    }
    final catIds = {for (final c in categories) c.id};
    final templates = <AiTemplateSpec>[];
    final seen = <String>{};
    for (final m in root.objects('templates')) {
      final id = m['id'] is String ? m['id']! as String : '?';
      final w = '$where[$id]';
      final f = Fields(w, m, errors)
        ..onlyKeys({
          'id',
          'category',
          'label',
          'desc',
          'inputs',
          'credits',
          'size',
          'custom_prompt',
          'scene',
          'cover',
          'listed',
          'prompt_required',
          'mask',
          'agent',
          'options',
        })
        ..str('id', pattern: RegExp(r'^[a-z][a-z0-9_]*$'));
      if (!seen.add(id)) errors.add('$w: id 가 겹쳐요');
      final category = f.str('category');
      if (!catIds.contains(category)) errors.add('$w.category: categories 에 없는 묶음이에요');
      final inputs = <AiSlotSpec>[];
      final slots = <String>{};
      for (final i in f.objects('inputs')) {
        final s = Fields('$w.inputs', i, errors)..onlyKeys({'slot', 'label', 'other_person'});
        final slot = s.str('slot', pattern: RegExp(r'^[a-z]+$'));
        if (!slots.add(slot)) errors.add('$w.inputs: slot $slot 이 겹쳐요');
        inputs.add(
          AiSlotSpec(
            slot,
            s.str('label', pattern: RegExp(r'^aiTplSlot[A-Z][A-Za-z0-9]*$')),
            otherPerson: s.flag('other_person', fallback: false),
          ),
        );
      }
      if (inputs.isEmpty || inputs.length > 2) errors.add('$w.inputs: 사진 칸은 1~2개예요');
      if (inputs.isNotEmpty && inputs.first.otherPerson) {
        errors.add('$w.inputs: 첫 칸은 본인 사진이어야 해요 (other_person 은 둘째 칸부터)');
      }
      final scene = <String, String>{};
      final sceneRaw = f.obj('scene');
      for (final e in sceneRaw.entries) {
        if (!scenePartOrder.contains(e.key)) {
          errors.add('$w.scene.${e.key}: 모르는 부품이에요 (${scenePartOrder.join(', ')})');
        } else if (e.value is! String || (e.value! as String).trim().isEmpty) {
          errors.add('$w.scene.${e.key}: 영어 문장이어야 해요');
        } else {
          scene[e.key] = (e.value! as String).trim();
        }
      }
      final subject = scene['subject'] ?? '';
      if (subject.isEmpty) errors.add('$w.scene.subject: 꼭 있어야 해요');
      for (var n = 1; n <= inputs.length; n++) {
        if (!subject.contains('image $n')) {
          errors.add('$w.scene.subject: 사진 칸 $n 을 "image $n" 으로 가리켜야 해요');
        }
      }
      if (subject.contains('image ${inputs.length + 1}')) {
        errors.add('$w.scene.subject: 없는 사진 칸(image ${inputs.length + 1})을 가리켜요');
      }
      final customPrompt = f.flag('custom_prompt', fallback: false);
      final promptRequired = f.flag('prompt_required', fallback: false);
      if (promptRequired && !customPrompt) {
        errors.add('$w.prompt_required: custom_prompt 가 true 여야 해요');
      }
      final mask = f.flag('mask', fallback: false);
      if (mask && inputs.length != 1) {
        errors.add('$w.mask: 마스크 템플릿은 사진 칸이 하나여야 해요 (마스크는 첫 사진에만 걸린다)');
      }
      if (mask && customPrompt) {
        errors.add('$w.mask: 마스크 템플릿은 더 적는 말을 받지 않아요 (칠한 곳이 할 일이다)');
      }
      final agent = f.flag('agent', fallback: false);
      if (agent && (!promptRequired || mask || inputs.length != 1)) {
        errors.add('$w.agent: 소담 템플릿은 말이 꼭 있고(prompt_required) 마스크 없이 사진 칸 하나로 적어요');
      }
      final options = <AiOptionSpec>[];
      if (m.containsKey('options')) {
        for (final o in f.objects('options')) {
          final s = Fields('$w.options', o, errors)..onlyKeys({'id', 'label', 'choices'});
          final key = RegExp(r'^aiOpt[A-Z][A-Za-z0-9]*$');
          final choices = s.strings('choices');
          final option = AiOptionSpec(
            s.str('id', pattern: RegExp(r'^[a-z][a-z0-9_]*$')),
            s.str('label', pattern: key),
            choices,
          );
          if (options.any((x) => x.id == option.id)) {
            errors.add('$w.options: id ${option.id} 가 겹쳐요');
          }
          if (choices.length < 2) errors.add('$w.options[${option.id}]: 고를 것이 둘 이상이어야 해요');
          if (choices.any((c) => !key.hasMatch(c)) || choices.toSet().length != choices.length) {
            errors.add('$w.options[${option.id}].choices: 겹치지 않는 aiOpt… ARB 키여야 해요');
          }
          options.add(option);
        }
        if (!customPrompt) errors.add('$w.options: custom_prompt 가 true 여야 해요');
      }
      templates.add(
        AiTemplateSpec(
          id: id,
          category: category,
          label: f.str('label', pattern: RegExp(r'^aiTpl[A-Z][A-Za-z0-9]*$')),
          desc: f.str('desc', pattern: RegExp(r'^aiTpl[A-Z][A-Za-z0-9]*Desc$')),
          inputs: inputs,
          credits: f.integer('credits', min: 1, max: 10),
          size: f.oneOf('size', aiTemplateSizeChoices),
          customPrompt: customPrompt,
          scene: scene,
          cover: _cover(w, id, m['cover'], errors),
          listed: f.flag('listed', fallback: true),
          promptRequired: promptRequired,
          mask: mask,
          agent: agent,
          options: options,
        ),
      );
    }
    if (templates.where((t) => t.agent).length > 1) errors.add('$where: 소담 템플릿은 하나만 둬요');
    if (ag == null && templates.any((t) => t.agent)) {
      errors.add('$where.agent: 소담 템플릿이 있으면 agent 묶음(model·helper·max_photos·daily)이 있어야 해요');
    }
    final model = d.str('model');
    for (final m in [
      model,
      if (ag != null) ...[ag.str('model'), ag.str('helper')],
    ]) {
      if (m.isNotEmpty && !prices.containsKey(m)) {
        errors.add('$where.costs.prices: 쓰는 모델 $m 의 요금이 없어요');
      }
    }
    final rules = d.strings('rules');
    if (rules.isEmpty) errors.add('$where.defaults.rules: 얼굴을 지키는 규칙이 있어야 해요');
    return AiTemplatesSpec(
      model: model,
      quality: d.oneOf('quality', ['low', 'medium', 'high']),
      rules: rules,
      promptMaxChars: lim.integer('prompt_max_chars', min: 10, max: 500),
      maxVariants: lim.integer('max_variants', min: 1, max: 8),
      maxInputBytes: lim.integer('max_input_bytes', min: 100000, max: 50000000),
      sizes: sizes,
      categories: categories,
      templates: templates,
      agentModel: ag?.str('model') ?? '',
      agentHelper: ag?.str('helper') ?? '',
      agentMaxPhotos: ag?.integer('max_photos', min: 1, max: 8) ?? 0,
      agentDaily: ag?.integer('daily', min: 1, max: 500) ?? 0,
      memoryMax: ag?.integer('memory_max', min: 1, max: 30) ?? 0,
      memoryDays: ag?.integer('memory_days', min: 7, max: 365) ?? 0,
      prices: prices,
      cacheWriteMult: cacheWriteMult,
      dailyUsd: dailyUsd,
      userDailyUsd: userDailyUsd,
    );
  }

  final String model;
  final String quality;
  final List<String> rules;
  final int promptMaxChars;
  final int maxVariants;
  final int maxInputBytes;
  final Map<String, String> sizes;
  final List<({String id, String label})> categories;
  final List<AiTemplateSpec> templates;

  /// 소담(에이전트)의 글 모델·한 번에 넣는 사진 수·한 사람 하루 횟수.
  final String agentModel;
  final String agentHelper;
  final int agentMaxPhotos;
  final int agentDaily;

  /// 취향 기억: 최대 줄 수, 대화에 안 쓰고 지나면 지우는 날 수.
  final int memoryMax;
  final int memoryDays;

  /// 모델 → [입력, 캐시 입력, 출력] $ / 1M 토큰. 캐시 쓰기 배수, 서버·한 사람 하루 달러 상한.
  final Map<String, List<double>> prices;
  final double cacheWriteMult;
  final double dailyUsd;
  final double userDailyUsd;

  /// 서버가 그대로 OpenAI 에 보내는 프롬프트. 사용자가 더 적은 말은 서버가 맨 끝에 덧붙인다.
  String promptOf(AiTemplateSpec t) {
    String sentence(String s) => s.endsWith('.') ? s : '$s.';
    final s = t.scene;
    final lines = <String>[
      sentence(s['subject']!.replaceFirstMapped(RegExp('^.'), (m) => m[0]!.toUpperCase())),
      if (s['place'] case final v?) sentence('Setting: $v'),
      if (s['light'] case final v?) sentence('Lighting: $v'),
      if (s['look'] case final v?) sentence('Look: $v'),
      if (s['camera'] case final v?) sentence('Camera: $v'),
      if (s['wardrobe'] case final v?) sentence('Wardrobe: $v'),
      if (s['layout'] case final v?) sentence('Layout: $v'),
      ...rules.map(sentence),
    ];
    return lines.join('\n');
  }
}

/// 표지 경로 규칙: `assets/ai_covers/<id>.webp` 하나만 (다른 템플릿 사진을 잘못 붙이지 않게).
String? _cover(String w, String id, Object? v, List<String> errors) {
  if (v == null) return null;
  final want = '$aiCoverDir$id.webp';
  if (v != want) {
    errors.add('$w.cover: "$want" 이어야 해요');
    return null;
  }
  return want;
}

/// 표지 사진 폴더 (apps/mobile 기준). pubspec assets 에 이 폴더가 있어야 한다.
const aiCoverDir = 'assets/ai_covers/';

/// 표지 한 장 상한. 목록에 여러 장이 한꺼번에 뜨므로 작게 둔다.
const aiCoverMaxBytes = 200000;

const _editCoreGen = 'packages/edit_core/lib/src/gen';

List<GenFile> aiTemplateFiles(AiTemplatesSpec spec) {
  if (spec.templates.isEmpty) return const [];
  return [
    GenFile('$_editCoreGen/ai_templates.g.dart', _dart(spec), sources: ['ssot/ai_templates.yaml']),
    GenFile(
      'apps/mobile/lib/core/l10n/ai_labels.g.dart',
      _labels(spec),
      sources: ['ssot/ai_templates.yaml'],
    ),
    GenFile('server/crates/bc_api/src/ai/templates.g.json', serverJson(spec)),
  ];
}

String _dart(AiTemplatesSpec s) {
  final b = StringBuffer(dartHeader(['ssot/ai_templates.yaml']))
    ..writeln("import 'package:edit_core/src/catalog/ai_template_def.dart';")
    ..writeln()
    ..writeln('/// 사용자가 더 적을 수 있는 글자 수.')
    ..writeln('const aiPromptMaxChars = ${s.promptMaxChars};')
    ..writeln()
    ..writeln('/// 한 번에 만들 수 있는 결과 장 수.')
    ..writeln('const aiMaxVariants = ${s.maxVariants};')
    ..writeln()
    ..writeln('/// 사진 한 장 업로드 상한 (바이트).')
    ..writeln('const aiMaxInputBytes = ${s.maxInputBytes};')
    ..writeln()
    ..writeln('/// 소담에게 한 번에 보낼 수 있는 사진 수.')
    ..writeln('const aiAgentMaxPhotos = ${s.agentMaxPhotos};')
    ..writeln()
    ..writeln('/// 소담 취향 기억: 최대 줄 수, 대화에 안 쓰고 이만큼 지나면 지우는 날 수 (폰에만 둔다).')
    ..writeln('const aiMemoryMax = ${s.memoryMax};')
    ..writeln('const aiMemoryDays = ${s.memoryDays};')
    ..writeln()
    ..writeln('const aiTemplateCategories = <AiTemplateCategory>[');
  for (final c in s.categories) {
    b.writeln('  AiTemplateCategory(id: ${dartStr(c.id)}, label: ${dartStr(c.label)}),');
  }
  b
    ..writeln('];')
    ..writeln()
    ..writeln('const builtInAiTemplates = <AiTemplateDef>[');
  for (final t in s.templates) {
    b
      ..writeln('  AiTemplateDef(')
      ..writeln('    id: ${dartStr(t.id)},')
      ..writeln('    category: ${dartStr(t.category)},')
      ..writeln('    label: ${dartStr(t.label)},')
      ..writeln('    desc: ${dartStr(t.desc)},')
      ..writeln('    inputs: [');
    for (final i in t.inputs) {
      b.writeln(
        '      AiSlotDef(slot: ${dartStr(i.slot)}, label: ${dartStr(i.label)}, otherPerson: ${i.otherPerson}),',
      );
    }
    b
      ..writeln('    ],')
      ..writeln('    credits: ${t.credits},')
      ..writeln('    size: AiTemplateSize.${t.size},')
      ..writeln('    customPrompt: ${t.customPrompt},')
      ..writeln('    promptRequired: ${t.promptRequired},')
      ..writeln('    listed: ${t.listed},')
      ..writeln('    mask: ${t.mask},')
      ..writeln('    agent: ${t.agent},');
    if (t.options.isNotEmpty) {
      b.writeln('    options: [');
      for (final o in t.options) {
        b.writeln(
          '      AiOptionDef(id: ${dartStr(o.id)}, label: ${dartStr(o.label)}, '
          'choices: [${o.choices.map(dartStr).join(', ')}]),',
        );
      }
      b.writeln('    ],');
    }
    b
      ..writeln('    cover: ${t.cover == null ? 'null' : dartStr(t.cover!)},')
      ..writeln('  ),');
  }
  b.writeln('];');
  return b.toString();
}

String _labels(AiTemplatesSpec s) {
  final b = StringBuffer(dartHeader(['ssot/ai_templates.yaml']))
    ..writeln("import 'package:beautychange/l10n/gen/app_localizations.dart';")
    ..writeln()
    ..writeln('String aiTemplateLabel(AppLocalizations l, String id) => switch (id) {');
  for (final t in s.templates) {
    b.writeln('  ${dartStr(t.id)} => l.${t.label},');
  }
  b
    ..writeln('  _ => id,')
    ..writeln('};')
    ..writeln()
    ..writeln('String aiTemplateDesc(AppLocalizations l, String id) => switch (id) {');
  for (final t in s.templates) {
    b.writeln('  ${dartStr(t.id)} => l.${t.desc},');
  }
  b
    ..writeln("  _ => '',")
    ..writeln('};')
    ..writeln()
    ..writeln('String aiSlotLabel(AppLocalizations l, String labelKey) => switch (labelKey) {');
  for (final k in {for (final t in s.templates) ...t.inputs.map((i) => i.label)}) {
    b.writeln('  ${dartStr(k)} => l.$k,');
  }
  b
    ..writeln('  _ => labelKey,')
    ..writeln('};')
    ..writeln()
    ..writeln('/// 고르기 단추의 묶음 이름과 말.')
    ..writeln('String aiOptionLabel(AppLocalizations l, String labelKey) => switch (labelKey) {');
  for (final k in {
    for (final t in s.templates)
      for (final o in t.options) ...[o.label, ...o.choices],
  }) {
    b.writeln('  ${dartStr(k)} => l.$k,');
  }
  b
    ..writeln('  _ => labelKey,')
    ..writeln('};')
    ..writeln()
    ..writeln('String aiCategoryLabel(AppLocalizations l, String id) => switch (id) {');
  for (final c in s.categories) {
    b.writeln('  ${dartStr(c.id)} => l.${c.label},');
  }
  b
    ..writeln('  _ => id,')
    ..writeln('};');
  return b.toString();
}

/// 서버용. 프롬프트는 여기서 한 번 짜서 넣는다 (서버·앱이 따로 짜지 않게).
String serverJson(AiTemplatesSpec s) {
  final out = {
    'generated_from': 'ssot/ai_templates.yaml',
    'note': generatedNote,
    'model': s.model,
    'quality': s.quality,
    'prompt_max_chars': s.promptMaxChars,
    'max_variants': s.maxVariants,
    'max_input_bytes': s.maxInputBytes,
    'agent': {
      'model': s.agentModel,
      'helper': s.agentHelper,
      'max_photos': s.agentMaxPhotos,
      'daily': s.agentDaily,
      'memory_max': s.memoryMax,
      'rules': s.rules.map((r) => r.endsWith('.') ? r : '$r.').join('\n'),
    },
    'costs': {
      'cache_write_mult': s.cacheWriteMult,
      'daily_usd': s.dailyUsd,
      'user_daily_usd': s.userDailyUsd,
      'prices': s.prices,
    },
    'templates': {
      for (final t in s.templates)
        t.id: {
          'inputs': t.inputs.length,
          'other_person': [for (final i in t.inputs) i.otherPerson],
          'credits': t.credits,
          'size': s.sizes[t.size] ?? t.size,
          'custom_prompt': t.customPrompt,
          'prompt_required': t.promptRequired,
          'mask': t.mask,
          'agent': t.agent,
          'options': t.options.isNotEmpty,
          'prompt': s.promptOf(t),
        },
    },
  };
  return '${const JsonEncoder.withIndent('  ').convert(out)}\n';
}
