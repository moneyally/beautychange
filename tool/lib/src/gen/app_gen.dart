import 'dart:convert';

import 'package:bc_tool/src/gen/output.dart';
import 'package:bc_tool/src/ssot.dart';
import 'package:bc_tool/src/yaml_util.dart';
import 'package:edit_core/mix_parts.dart';

const appLib = 'apps/mobile/lib';
const _l10nImport = "import 'package:beautychange/l10n/gen/app_localizations.dart';";

List<GenFile> appFiles(Ssot s) => [
  GenFile(
    '$appLib/core/l10n/labels.g.dart',
    labelsDart(s),
    sources: ['ssot/tools.yaml', 'ssot/filters.yaml', 'ssot/face_effects.yaml'],
  ),
  GenFile(
    '$appLib/features/camera/fx/recipes.g.dart',
    faceEffectRecipesDart(s.faceEffects),
    sources: ['ssot/face_effects.yaml', 'design/effects/*.json'],
  ),
  GenFile(
    '$appLib/core/permissions/permission_copy.g.dart',
    permissionCopyDart(s.permissions),
    sources: ['ssot/permissions.yaml'],
  ),
  GenFile(
    '$appLib/core/analytics/events.g.dart',
    eventsDart(s.tracking),
    sources: ['ssot/tracking_plan.yaml'],
  ),
  GenFile(
    '$appLib/core/config/remote_config.g.dart',
    remoteConfigDart(s.remoteConfig),
    sources: ['ssot/remote_config.yaml'],
  ),
  GenFile(
    '$appLib/core/billing/products.g.dart',
    productsDart(s.entitlements),
    sources: ['ssot/entitlements.yaml'],
  ),
  // 서버도 같은 상품표를 본다 — RevenueCat 웹훅의 product_id → 크레딧·이용 권한 (ADR 0025).
  GenFile(
    'server/crates/bc_api/src/products.g.json',
    serverProductsJson(s.entitlements),
    sources: ['ssot/entitlements.yaml'],
  ),
  // 말로 효과 만들기가 고를 수 있는 조각 (ADR 0068).
  GenFile(
    'server/crates/bc_api/src/ai/effect_words.g.json',
    serverEffectWordsJson(s),
    sources: ['ssot/face_effects.yaml', 'design/effects/*.json'],
  ),
  // 서버는 추적 계획에 있는 이벤트만 받는다 (ADR 0047).
  GenFile(
    'server/crates/bc_api/src/events.g.json',
    serverEventsJson(s.tracking),
    sources: ['ssot/tracking_plan.yaml'],
  ),
  // 서버 원격 설정도 같은 키·형식만 받는다 (모르는 키·형식이 틀린 값은 내려주지 않음).
  GenFile(
    'server/crates/bc_api/src/remote_config.g.json',
    serverRemoteConfigJson(s.remoteConfig),
    sources: ['ssot/remote_config.yaml'],
  ),
  GenFile('$appLib/core/config/app_links.g.dart', appLinksDart(s.app), sources: ['ssot/app.yaml']),
  GenFile(
    '$appLib/core/design/tokens.g.dart',
    tokensDart(s.tokens),
    sources: ['ssot/design_tokens.json'],
  ),
];

String labelsDart(Ssot s) {
  final b =
      StringBuffer(dartHeader(['ssot/tools.yaml', 'ssot/filters.yaml', 'ssot/face_effects.yaml']))
        ..writeln(_l10nImport)
        ..writeln("import 'package:edit_core/edit_core.dart';")
        ..writeln()
        ..writeln('/// 도구 이름. 모르는 id(새 버전에서 만든 스택)는 id 를 그대로 돌려준다.')
        ..writeln('String toolLabel(AppLocalizations l, String toolId) => switch (toolId) {');
  for (final t in s.tools.tools) {
    b.writeln('  ${dartStr(t.id)} => l.${t.label},');
  }
  b
    ..writeln('  _ => toolId,')
    ..writeln('};')
    ..writeln()
    ..writeln('String toolCategoryLabel(AppLocalizations l, ToolCategory c) => switch (c) {');
  for (final c in s.tools.categories) {
    b.writeln('  ToolCategory.${safeIdent(c.id)} => l.${c.label},');
  }
  b
    ..writeln('};')
    ..writeln()
    ..writeln('/// 묶음 안 작은 탭 이름.')
    ..writeln('String toolPartLabel(AppLocalizations l, ToolPart p) => switch (p) {');
  for (final p in s.tools.parts) {
    b.writeln('  ToolPart.${safeIdent(p.id)} => l.${p.label},');
  }
  b
    ..writeln('};')
    ..writeln()
    ..writeln('/// 필터 이름. null 은 원본.')
    ..writeln('String filterLabel(AppLocalizations l, String? filterId) => switch (filterId) {')
    ..writeln('  null => l.filterOriginal,');
  for (final f in s.filters.filters.where((f) => !f.server)) {
    b.writeln('  ${dartStr(f.id)} => l.${f.label},');
  }
  b
    // 서버에서 받은 필터는 받은 목록의 이름 (ADR 0071).
    ..writeln('  _ => FilterShelf.nameOf(filterId, l.localeName) ?? filterId,')
    ..writeln('};')
    ..writeln()
    ..writeln(
      'String filterCategoryLabel(AppLocalizations l, String categoryId) => switch (categoryId) {',
    );
  for (final c in s.filters.categories) {
    b.writeln('  ${dartStr(c.id)} => l.${c.label},');
  }
  b
    ..writeln('  _ => categoryId,')
    ..writeln('};')
    ..writeln()
    ..writeln("/// 얼굴 효과 이름. null 은 '없음'.")
    ..writeln('String faceEffectLabel(AppLocalizations l, String? effectId) => switch (effectId) {')
    ..writeln('  null => l.faceEffectNone,');
  for (final e in s.faceEffects.effects) {
    b.writeln('  ${dartStr(e.id)} => l.${e.label},');
  }
  b
    ..writeln('  _ => effectId,')
    ..writeln('};')
    ..writeln()
    ..writeln(
      'String faceEffectGroupLabel(AppLocalizations l, String groupId) => switch (groupId) {',
    );
  for (final g in s.faceEffects.groups) {
    b.writeln('  ${dartStr(g.id)} => l.${g.label},');
  }
  b
    ..writeln('  _ => groupId,')
    ..writeln('};')
    ..writeln()
    ..writeln('/// 도구 값 이름 (슬라이더·선택 라벨). ARB 키는 param<Name>.')
    ..writeln('String paramLabel(AppLocalizations l, String name) => switch (name) {');
  for (final name in paramNames(s)) {
    b.writeln('  ${dartStr(name)} => l.${paramLabelKey(name)},');
  }
  b
    ..writeln('  _ => name,')
    ..writeln('};')
    ..writeln()
    ..writeln('/// 선택형 값 이름. ARB 키는 paramValue<Value>.')
    ..writeln('String paramValueLabel(AppLocalizations l, String value) => switch (value) {');
  for (final v in paramValues(s)) {
    b.writeln('  ${dartStr(v)} => l.${paramValueLabelKey(v)},');
  }
  b
    ..writeln('  _ => value,')
    ..writeln('};');
  return b.toString();
}

/// tools.yaml 에 나오는 모든 값 이름 (처음 나온 순서).
List<String> paramNames(Ssot s) => {
  for (final t in s.tools.tools)
    for (final p in t.params) p.name,
}.toList();

/// tools.yaml 선택형(enum) 값 전체.
List<String> paramValues(Ssot s) => {
  for (final t in s.tools.tools)
    for (final p in t.params)
      if (p.type == 'enum') ...p.values,
}.toList();

String paramLabelKey(String name) => 'param${pascal(name)}';
String paramValueLabelKey(String value) => 'paramValue${pascal(value)}';

String permissionCopyDart(PermissionsSpec p) {
  final b = StringBuffer(dartHeader(['ssot/permissions.yaml']))
    ..writeln(_l10nImport)
    ..writeln("import 'package:edit_core/edit_core.dart';")
    ..writeln()
    ..writeln('/// 시스템 창 전에 보여주는 사전 안내 문구.')
    ..writeln('class PermissionRationaleCopy {')
    ..writeln(
      '  const PermissionRationaleCopy({required this.title, required this.body, required this.allow});',
    )
    ..writeln()
    ..writeln('  final String title;')
    ..writeln('  final String body;')
    ..writeln('  final String allow;')
    ..writeln('}')
    ..writeln()
    ..writeln('/// null 이면 사전 안내 없이 시스템 창만 띄운다.')
    ..writeln(
      'PermissionRationaleCopy? permissionRationale(AppLocalizations l, PermissionKind kind) =>',
    )
    ..writeln('    switch (kind) {');
  for (final k in p.kinds) {
    final r = k.rationale;
    b.writeln(
      r == null
          ? '      PermissionKind.${safeIdent(k.id)} => null,'
          : '      PermissionKind.${safeIdent(k.id)} => PermissionRationaleCopy( '
                'title: l.${r['title']}, body: l.${r['body']}, allow: l.${r['allow']}),',
    );
  }
  b
    ..writeln('    };')
    ..writeln()
    ..writeln('/// 영구 거부 뒤 설정 이동 안내 본문. null 이면 안내하지 않는다.')
    ..writeln(
      'String? permissionDeniedBody(AppLocalizations l, PermissionKind kind) => switch (kind) {',
    );
  for (final k in p.kinds) {
    b.writeln(
      '  PermissionKind.${safeIdent(k.id)} => ${k.deniedBody == null ? 'null' : 'l.${k.deniedBody}'},',
    );
  }
  b
    ..writeln('};')
    ..writeln()
    ..writeln('/// 권한 이름 (설정 화면의 권한 상태 목록). ARB 키는 permKind<Id>.')
    ..writeln(
      'String permissionKindLabel(AppLocalizations l, PermissionKind kind) => switch (kind) {',
    );
  for (final k in p.kinds) {
    b.writeln('  PermissionKind.${safeIdent(k.id)} => l.${permissionKindLabelKey(k.id)},');
  }
  b.writeln('};');
  return b.toString();
}

String permissionKindLabelKey(String id) => 'permKind${pascal(id)}';

/// 같은 이름·같은 값의 enum 속성은 하나의 Dart enum 을 나눠 쓴다.
Map<String, String> eventEnumNames(TrackingSpec t) {
  final byProp = <String, Set<String>>{};
  for (final e in t.events) {
    for (final p in e.props) {
      if (p.type == 'enum') (byProp[p.name] ??= {}).add(p.values.join('|'));
    }
  }
  return {
    for (final e in t.events)
      for (final p in e.props)
        if (p.type == 'enum')
          '${e.name}.${p.name}': byProp[p.name]!.length == 1
              ? 'Ev${pascal(p.name)}'
              : 'Ev${pascal(e.name)}${pascal(p.name)}',
  };
}

String eventsDart(TrackingSpec t) {
  final names = eventEnumNames(t);
  final b = StringBuffer(dartHeader(['ssot/tracking_plan.yaml']))
    ..writeln('/// 이벤트를 실제로 보내는 곳 (Firebase 등). 앱 시작 시 하나를 꽂는다.')
    ..writeln('abstract interface class AnalyticsSink {')
    ..writeln('  void track(String event, Map<String, Object> props);')
    ..writeln('}')
    ..writeln();
  final emitted = <String>{};
  for (final e in t.events) {
    for (final p in e.props) {
      if (p.type != 'enum') continue;
      final name = names['${e.name}.${p.name}']!;
      if (!emitted.add(name)) continue;
      b.writeln('enum $name {');
      for (final v in p.values) {
        b.writeln('  ${safeIdent(v)}(${dartStr(v)}),');
      }
      b
        ..writeln('  ;')
        ..writeln()
        ..writeln('  const $name(this.wire);')
        ..writeln()
        ..writeln('  final String wire;')
        ..writeln('}')
        ..writeln();
    }
  }
  b
    ..writeln('/// 타입 있는 이벤트 함수. 문자열로 이벤트 이름을 쓰지 않는다.')
    ..writeln('class Analytics {')
    ..writeln('  const Analytics(this._sink);')
    ..writeln()
    ..writeln('  final AnalyticsSink _sink;');
  for (final e in t.events) {
    final params = <String>[];
    final props = <String>[];
    for (final p in e.props) {
      final id = safeIdent(p.name);
      final type = switch (p.type) {
        'int' => 'int',
        'bool' => 'bool',
        'string' => 'String',
        'string_list' => 'List<String>',
        _ => names['${e.name}.${p.name}']!,
      };
      params.add('required $type $id');
      final value = switch (p.type) {
        'enum' => '$id.wire',
        'string_list' => "$id.join(',')",
        _ => id,
      };
      props.add('${dartStr(p.name)}: $value');
    }
    b
      ..writeln()
      ..writeln(
        '  void ${safeIdent(e.name)}(${params.isEmpty ? '' : '{${params.join(', ')}}'}) => '
        "_sink.track(${dartStr(e.name)}, {${props.join(', ')}});",
      );
  }
  b.writeln('}');
  return b.toString();
}

String remoteConfigDart(RemoteConfigSpec r) {
  Object lit(RemoteKeySpec k) =>
      k.type == 'double' ? (k.defaultValue as num).toDouble() : k.defaultValue;
  final b = StringBuffer(dartHeader(['ssot/remote_config.yaml']))
    ..writeln('/// 오프라인·첫 실행 기본값. 서버에도 이 키만 둔다.')
    ..writeln('const remoteConfigDefaults = <String, Object>{');
  for (final k in r.keys) {
    b.writeln('  ${dartStr(k.key)}: ${dartLit(lit(k))},');
  }
  b
    ..writeln('};')
    ..writeln()
    ..writeln('/// 원격 값 읽기. [_read] 가 null 이나 다른 타입을 주면 기본값을 쓴다.')
    ..writeln('class RemoteConfigValues {')
    ..writeln('  const RemoteConfigValues(this._read);')
    ..writeln()
    ..writeln('  /// 기본값만 쓰는 인스턴스 (테스트·오프라인).')
    ..writeln('  static final defaults = RemoteConfigValues((_) => null);')
    ..writeln()
    ..writeln('  final Object? Function(String key) _read;')
    ..writeln()
    ..writeln('  T? _typed<T>(String key) {')
    ..writeln('    final v = _read(key);')
    ..writeln('    return v is T ? v : null;')
    ..writeln('  }');
  for (final k in r.keys) {
    final id = safeIdent(k.key);
    final key = dartStr(k.key);
    final def = dartLit(lit(k));
    final getter = switch (k.type) {
      'bool' => 'bool get $id => _typed<bool>($key) ?? $def;',
      'int' => 'int get $id => _typed<num>($key)?.toInt() ?? $def;',
      'double' => 'double get $id => _typed<num>($key)?.toDouble() ?? $def;',
      _ => 'String get $id => _typed<String>($key) ?? $def;',
    };
    b
      ..writeln()
      ..writeln('  /// ${k.desc}')
      ..writeln('  $getter');
  }
  b.writeln('}');
  return b.toString();
}

String productsDart(EntitlementsSpec e) {
  final b = StringBuffer(dartHeader(['ssot/entitlements.yaml']))
    ..writeln('enum ProductKind { subscription, nonConsumable, consumable }')
    ..writeln()
    ..writeln('/// 스토어 상품 정의. 가격은 스토어가 준 현지화 문자열만 쓴다.')
    ..writeln('class ProductDef {')
    ..writeln('  const ProductDef({')
    ..writeln('    required this.id,')
    ..writeln('    required this.kind,')
    ..writeln('    required this.appStoreId,')
    ..writeln('    required this.playProductId,')
    ..writeln('    this.playBasePlan,')
    ..writeln('    this.period,')
    ..writeln('    this.trial,')
    ..writeln('    this.entitlement,')
    ..writeln('    this.grants,')
    ..writeln('    this.remoteFlag,')
    ..writeln('    this.primary = false,')
    ..writeln("    this.tier = 'pro',")
    ..writeln('  });')
    ..writeln()
    ..writeln('  final String id;')
    ..writeln('  final ProductKind kind;')
    ..writeln('  final String appStoreId;')
    ..writeln('  final String playProductId;')
    ..writeln('  final String? playBasePlan;')
    ..writeln()
    ..writeln('  /// ISO 8601 기간 (P1W, P1M, P1Y).')
    ..writeln('  final String? period;')
    ..writeln('  final String? trial;')
    ..writeln('  final String? entitlement;')
    ..writeln('  final String? grants;')
    ..writeln()
    ..writeln('  /// 이 원격 설정이 true 일 때만 보여준다.')
    ..writeln('  final String? remoteFlag;')
    ..writeln('  final bool primary;')
    ..writeln()
    ..writeln('  /// 같은 이용 권한 안의 등급: pro = PRO, plus = PRO+ (ADR 0077).')
    ..writeln('  final String tier;')
    ..writeln()
    ..writeln('  /// 스토어 상품 id (Play 구독은 product:basePlan).')
    ..writeln('  String storeId({required bool ios}) =>')
    ..writeln(
      r"      ios ? appStoreId : (playBasePlan == null ? playProductId : '$playProductId:$playBasePlan');",
    )
    ..writeln('}')
    ..writeln();
  for (final ent in e.entitlements) {
    b.writeln('const entitlement${pascal(ent)} = ${dartStr(ent)};');
  }
  b
    ..writeln()
    ..writeln('abstract final class Products {');
  for (final p in e.products) {
    b.writeln('  static const ${safeIdent(p.id)} = ${dartStr(p.id)};');
  }
  b
    ..writeln('}')
    ..writeln()
    ..writeln('const builtInProducts = <ProductDef>[');
  for (final p in e.products) {
    final m = p.m;
    final play = m['play']! as Map<String, Object?>;
    final kind = camel(p.type);
    b
      ..writeln('  ProductDef(')
      ..writeln('    id: ${dartStr(p.id)},')
      ..writeln('    kind: ProductKind.$kind,')
      ..writeln('    appStoreId: ${dartStr(m['app_store']! as String)},')
      ..writeln('    playProductId: ${dartStr(play['product']! as String)},');
    if (play['base_plan'] != null) {
      b.writeln('    playBasePlan: ${dartStr(play['base_plan']! as String)},');
    }
    for (final f in ['period', 'trial', 'entitlement', 'grants']) {
      if (m[f] != null) b.writeln('    $f: ${dartStr(m[f]! as String)},');
    }
    if (m['remote_flag'] != null) {
      b.writeln('    remoteFlag: ${dartStr(m['remote_flag']! as String)},');
    }
    if (m['primary'] == true) b.writeln('    primary: true,');
    if (m['tier'] != null && m['tier'] != 'pro') b.writeln('    tier: ${dartStr(m['tier']! as String)},');
    b.writeln('  ),');
  }
  b.writeln('];');
  return b.toString();
}

String _color(String hex) {
  final h = hex.substring(1).toUpperCase();
  return 'Color(0x${h.length == 6 ? 'FF$h' : h})';
}

String tokensDart(TokensSpec t) {
  final dark = t.colors('dark');
  final light = t.colors('light');
  final b = StringBuffer(dartHeader(['ssot/design_tokens.json']))
    ..writeln("import 'dart:ui' show Color, FontWeight;")
    ..writeln()
    ..writeln('/// 색 한 벌 (dark / light).')
    ..writeln('class BcPalette {')
    ..writeln('  const BcPalette({${dark.keys.map((k) => 'required this.$k').join(', ')}});')
    ..writeln();
  for (final k in dark.keys) {
    b.writeln('  final Color $k;');
  }
  b
    ..writeln('}')
    ..writeln()
    ..writeln('abstract final class BcColors {');
  for (final (name, set) in [('dark', dark), ('light', light)]) {
    b.writeln('  static const $name = BcPalette(');
    for (final e in set.entries) {
      b.writeln('    ${e.key}: ${_color(e.value)},');
    }
    b.writeln('  );');
  }
  b.writeln('}');
  for (final (cls, group) in [('BcSpace', 'space'), ('BcRadius', 'radius'), ('BcSize', 'size')]) {
    b
      ..writeln()
      ..writeln('abstract final class $cls {');
    for (final e in t.group(group).entries) {
      b.writeln('  static const double ${safeIdent(e.key)} = ${e.value};');
    }
    b.writeln('}');
  }
  b
    ..writeln()
    ..writeln('abstract final class BcMotion {');
  for (final e in t.group('motion').entries) {
    b.writeln('  static const ${safeIdent(e.key)} = Duration(milliseconds: ${e.value});');
  }
  b
    ..writeln('}')
    ..writeln()
    ..writeln('/// 글자 크기·줄 높이(논리 픽셀)·굵기·자간(논리 픽셀, 음수 = 좁게).')
    ..writeln('class BcTypeSpec {')
    ..writeln('  const BcTypeSpec(this.size, this.lineHeightPx, this.weight, {this.tracking = 0});')
    ..writeln()
    ..writeln('  final double size;')
    ..writeln('  final double lineHeightPx;')
    ..writeln('  final FontWeight weight;')
    ..writeln('  final double tracking;')
    ..writeln()
    ..writeln('  /// TextStyle.height 에 넣는 비율.')
    ..writeln('  double get height => lineHeightPx / size;')
    ..writeln('}')
    ..writeln()
    ..writeln('abstract final class BcType {');
  final type = t.json['type']! as Map<String, Object?>;
  for (final e in type.entries) {
    final v = e.value! as Map<String, Object?>;
    final tracking = v['tracking'];
    final tail = tracking is num && tracking != 0 ? ', tracking: $tracking' : '';
    b.writeln(
      '  static const ${safeIdent(e.key)} = BcTypeSpec(${v['size']}, ${v['height']}, FontWeight.w${v['weight']}$tail);',
    );
  }
  b.writeln('}');
  final font = t.json['font'] as Map<String, Object?>?;
  if (font != null) {
    b
      ..writeln()
      ..writeln('/// 앱 글꼴 (pubspec.yaml fonts 와 같은 이름).')
      ..writeln('abstract final class BcFont {')
      ..writeln('  static const family = ${dartStr(font['family']! as String)};')
      ..writeln('  static const license = ${dartStr(font['license']! as String)};');
    final heading = font['heading'] as Map<String, Object?>?;
    if (heading != null) {
      b
        ..writeln()
        ..writeln('  /// 큰 제목 글꼴 (type.display 만).')
        ..writeln('  static const heading = ${dartStr(heading['family']! as String)};')
        ..writeln('  static const headingWeight = FontWeight.w${heading['weight']};');
    }
    b.writeln('}');
  }
  return b.toString();
}

String appLinksDart(AppSpec app) {
  final b = StringBuffer(dartHeader(['ssot/app.yaml']))
    ..writeln('/// 앱 안에서 여는 주소. 빈 문자열이면 아직 정하지 않은 것이라 화면이 버튼을 숨긴다.')
    ..writeln('abstract final class AppLinks {');
  for (final k in AppSpec.linkKeys) {
    b.writeln('  static const ${camel(k)} = ${dartStr(app.links[k] ?? '')};');
  }
  b
    ..writeln('}')
    ..writeln()
    ..writeln('/// 로그인 공개값 (Google 클라이언트 ID·카카오 앱 키). 빈 문자열이면 그 로그인을 숨긴다 (ADR 0026·0027).')
    ..writeln('abstract final class LoginConfig {');
  for (final k in AppSpec.loginKeys) {
    b.writeln('  static const ${camel(k)} = ${dartStr(app.login[k] ?? '')};');
  }
  b.writeln('}');
  return b.toString();
}

/// 서버용 상품표. 스토어 상품 id 는 RevenueCat 이 웹훅 product_id 로 보내는 모양 그대로:
/// App Store = 상품 id, Play 소모품·평생 = 상품 id, Play 구독 = '상품:기본 요금제' (RevenueCat 문서).
String serverEventsJson(TrackingSpec t) {
  final out = {
    'generated_from': 'ssot/tracking_plan.yaml',
    'note': generatedNote,
    'events': {
      for (final e in t.events)
        e.name: {
          for (final p in e.props)
            p.name: {'type': p.type, if (p.values.isNotEmpty) 'values': p.values},
        },
    },
  };
  return '${const JsonEncoder.withIndent('  ').convert(out)}\n';
}

String serverRemoteConfigJson(RemoteConfigSpec r) {
  final out = {
    'generated_from': 'ssot/remote_config.yaml',
    'note': generatedNote,
    'keys': [
      for (final k in r.keys)
        {
          'key': k.key,
          'type': k.type,
          'default': k.type == 'double' ? (k.defaultValue as num).toDouble() : k.defaultValue,
        },
    ],
  };
  return '${const JsonEncoder.withIndent('  ').convert(out)}\n';
}

String serverProductsJson(EntitlementsSpec e) {
  final out = {
    'generated_from': 'ssot/entitlements.yaml',
    'note': generatedNote,
    'products': [
      for (final p in e.products)
        {
          'id': p.id,
          'type': p.type,
          'entitlement': p.m['entitlement'],
          'grants': p.m['grants'],
          'tier': p.m['tier'] ?? (p.m['entitlement'] == null ? null : 'pro'),
          'store_ids': [
            p.m['app_store'],
            // Play 구독은 상품 하나에 요금제가 여럿이라 '상품:요금제'만 (상품 id 만으론 어느 것인지 모름).
            if ((p.m['play']! as Map)['base_plan'] case final String plan)
              '${(p.m['play']! as Map)['product']}:$plan'
            else
              (p.m['play']! as Map)['product'],
          ],
        },
    ],
  };
  return '${const JsonEncoder.withIndent('  ').convert(out)}\n';
}

/// 얼굴 효과 값 (`design/effects/<id>.json`). 앱은 쓸 때 읽는다 — 나중에 서버에서 받은 효과도 같은 모양이다.
String faceEffectRecipesDart(FaceEffectsSpec f) {
  final b = StringBuffer(dartHeader(['ssot/face_effects.yaml', 'design/effects/*.json']))
    ..writeln('const Map<String, String> faceEffectRecipes = {');
  for (final e in f.effects) {
    b.writeln("  ${dartStr(e.id)}: r'${e.recipe}',");
  }
  b.writeln('};');
  return b.toString();
}

/// 서버가 글 모델에게 보여 줄 조각 목록. 조각을 나누는 규칙은 앱의 만들기 판과 같은 것(`MixParts`)을 쓴다.
String serverEffectWordsJson(Ssot s) {
  final f = s.faceEffects;
  final names = jsonDecode(s.repo.read('apps/mobile/lib/l10n/app_ko.arb')) as Map<String, Object?>;
  final split = {
    for (final e in f.effects) e.id: MixParts.split(jsonDecode(e.recipe) as Map<String, Object?>),
  };
  final byId = {for (final e in f.effects) e.id: e};
  final out = {
    'generated_from': 'ssot/face_effects.yaml',
    'note': generatedNote,
    'model': f.words.model,
    'max_chars': f.words.maxChars,
    'daily': f.words.daily,
    'colors': f.colors,
    'slots': {
      for (final slot in MixSlot.values)
        slot.name: [
          for (final id in MixParts.choices(slot, split))
            {'id': id, 'name': names[byId[id]!.label], if (byId[id]!.tier == 'pro') 'pro': true},
        ],
    },
  };
  return '${const JsonEncoder.withIndent('  ').convert(out)}\n';
}
