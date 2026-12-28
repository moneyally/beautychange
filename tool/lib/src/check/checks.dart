import 'dart:convert';
import 'dart:math' as math;

import 'package:bc_tool/src/ai_templates.dart';
import 'package:bc_tool/src/cameras.dart';
import 'package:bc_tool/src/decor.dart';
import 'package:bc_tool/src/gen/app_gen.dart';
import 'package:bc_tool/src/gen/legal_gen.dart';
import 'package:bc_tool/src/gen/output.dart';
import 'package:bc_tool/src/lut/lut_commands.dart';
import 'package:bc_tool/src/lut/verify.dart';
import 'package:bc_tool/src/promises.dart';
import 'package:bc_tool/src/repo.dart';
import 'package:bc_tool/src/samples.dart';
import 'package:bc_tool/src/ssot.dart';
import 'package:crypto/crypto.dart';
import 'package:edit_core/lut.dart';

const arbDir = 'apps/mobile/lib/l10n';

/// ARB 한 언어. 값과 메타데이터.
class Arb {
  new(this.locale, this.values, this.meta);

  factory load(Repo repo, String locale) {
    final json = jsonDecode(repo.read('$arbDir/app_$locale.arb')) as Map<String, Object?>;
    final values = <String, String>{};
    final meta = <String, Map<String, Object?>>{};
    for (final e in json.entries) {
      if (e.key.startsWith('@@')) continue;
      if (e.key.startsWith('@')) {
        meta[e.key.substring(1)] = (e.value as Map<String, Object?>?) ?? const {};
      } else {
        values[e.key] = e.value! as String;
      }
    }
    return Arb(locale, values, meta);
  }

  final String locale;
  final Map<String, String> values;
  final Map<String, Map<String, Object?>> meta;
}

/// `{name}` 과 `{name, plural, ...}` 의 이름.
Set<String> placeholdersIn(String s) => {
  for (final m in RegExp(r'\{(\w+)\s*[,}]').allMatches(s)) m.group(1)!,
};

/// 문구 규칙 검사에서 자리 표시자와 ICU 구문은 빼고 본다.
String visibleText(String s) {
  var out = s;
  // 복수형 등 ICU: 가장 안쪽 {...} 를 반복해서 걷어 낸다.
  for (var i = 0; i < 5; i++) {
    out = out.replaceAllMapped(RegExp(r'\{(\w+)\s*,\s*\w+\s*,((?:[^{}]|\{[^{}]*\})*)\}'), (m) {
      final branch = RegExp(r'\{([^{}]*)\}').firstMatch(m.group(2)!);
      return branch?.group(1) ?? '';
    });
  }
  return out.replaceAll(RegExp(r'\{\w+\}'), '');
}

final _emoji = RegExp(
  r'[\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}\u{2B00}-\u{2BFF}\u{FE0F}\u{1F900}-\u{1F9FF}]',
  unicode: true,
);

/// 모든 검사. [release] 면 출시 전 검사(LUT 해시·승인 기준)도 한다.
void runChecks(Ssot s, Issues issues, {required bool release, required List<GenFile> generated}) {
  for (final e in s.schemaErrors) {
    issues.error('schema', e);
  }
  final ko = Arb.load(s.repo, s.app.defaultLocale);
  final others = [
    for (final l in s.app.locales)
      if (l != s.app.defaultLocale) Arb.load(s.repo, l),
  ];
  brokenPromises(s.promises, tiersNow(s)).forEach((e) => issues.error('약속', e));
  _checkArb(ko, others, issues);
  _checkLabels(s, ko, issues);
  _checkCopy(s, ko, others, issues);
  _checkTracking(s, issues);
  _checkPermissions(s, issues);
  backupErrors(s.repo).forEach((e) => issues.error('백업', e));
  shareInErrors(s.repo).forEach((e) => issues.error('공유 받기', e));
  _checkContrast(s, issues);
  _checkFont(s, issues);
  decorAssetErrors(s.decor, s.repo).forEach((e) => issues.error('꾸미기', e));
  cameraErrors(s.cameras, s.tools, s.filters, s.samples).forEach((e) => issues.error('카메라', e));
  sampleErrors(
    s.samples,
    s.repo,
    filterIds: {for (final f in s.filters.filters) f.id},
    categories: {for (final c in s.filters.categories) c.id},
  ).forEach((e) => issues.error('견본', e));
  _checkAiCovers(s, issues, release: release);
  _checkGenerated(s, issues, generated);
  _checkFilters(s, issues, release: release);
  _checkLinks(s, issues, release: release);
  _checkLegal(s, issues, release: release);
}

/// 결제 화면 법적 고지 주소. 개발 중에는 경고, 출시 검사에서는 오류.
void _checkLinks(Ssot s, Issues issues, {required bool release}) {
  for (final k in AppSpec.linkKeys) {
    if ((s.app.links[k] ?? '').isNotEmpty) continue;
    (release ? issues.error : issues.warn)('app.yaml.links.$k', '주소가 비어 있어요');
  }
  // 로그인은 출시 기능 (이용약관 '회원' 정의·계정 삭제 안내). 비어 있으면 앱이 Google 로그인을 숨긴다.
  for (final k in AppSpec.loginKeys) {
    if ((s.app.login[k] ?? '').isNotEmpty) continue;
    (release ? issues.error : issues.warn)(
      'app.yaml.login.$k',
      '로그인 공개값(Google 클라이언트 ID·카카오 앱 키)이 비어 있어요',
    );
  }
}

/// 정책 문서에 아직 채우지 않은 칸({{운영자}} 같은 것)이 남았는지. 개발 중엔 경고, 출시 검사에선 오류.
void _checkLegal(Ssot s, Issues issues, {required bool release}) {
  for (final d in legalDocs) {
    final text = s.repo.readOrNull(d.source);
    if (text == null) {
      (release ? issues.error : issues.warn)(d.source, '정책 문서가 없어요');
      continue;
    }
    final left = {for (final m in fillPattern.allMatches(text)) m[1]!};
    if (left.isEmpty) continue;
    (release ? issues.error : issues.warn)(
      d.source,
      '채우지 않은 칸 ${left.length}개: ${left.take(6).join(', ')}',
    );
  }
}

void _checkArb(Arb template, List<Arb> others, Issues issues) {
  for (final k in template.values.keys) {
    final meta = template.meta[k];
    if (meta == null || (meta['description'] as String? ?? '').trim().isEmpty) {
      issues.error('app_${template.locale}.arb', '$k 에 @$k.description 이 없어요 (번역가가 맥락을 알아야 해요)');
    }
    final declared = ((meta?['placeholders'] as Map<String, Object?>?) ?? const {}).keys.toSet();
    final used = placeholdersIn(template.values[k]!);
    if (declared.length != used.length || !declared.containsAll(used)) {
      issues.error('app_${template.locale}.arb', '$k 자리 표시자 선언 $declared 와 사용 $used 가 달라요');
    }
    for (final o in others) {
      final v = o.values[k];
      if (v == null) {
        issues.error('app_${o.locale}.arb', '$k 가 없어요');
        continue;
      }
      final ou = placeholdersIn(v);
      if (ou.length != used.length || !ou.containsAll(used)) {
        issues.error('app_${o.locale}.arb', '$k 자리 표시자 $ou 가 원본 $used 와 달라요');
      }
    }
  }
  for (final o in others) {
    for (final k in o.values.keys) {
      if (!template.values.containsKey(k)) {
        issues.error('app_${o.locale}.arb', '$k 는 원본(app_${template.locale}.arb)에 없는 키예요');
      }
    }
  }
}

void _checkLabels(Ssot s, Arb arb, Issues issues) {
  void need(String where, String key) {
    if (!arb.values.containsKey(key)) issues.error(where, 'ARB 에 $key 가 없어요');
  }

  for (final t in s.tools.tools) {
    need('tools.yaml[${t.id}]', t.label);
  }
  for (final c in s.tools.categories) {
    need('tools.yaml.categories[${c.id}]', c.label);
  }
  for (final p in s.tools.parts) {
    need('tools.yaml.parts[${p.id}]', p.label);
  }
  for (final f in s.filters.filters.where((f) => !f.server)) {
    need('filters.yaml[${f.id}]', f.label);
  }
  for (final c in s.filters.categories) {
    need('filters.yaml.categories[${c.id}]', c.label);
  }
  need('filters.yaml', 'filterOriginal');
  for (final name in paramNames(s)) {
    need('tools.yaml params.$name', paramLabelKey(name));
  }
  for (final v in paramValues(s)) {
    need('tools.yaml enum value $v', paramValueLabelKey(v));
  }
  for (final e in s.faceEffects.effects) {
    need('face_effects.yaml[${e.id}]', e.label);
  }
  for (final g in s.faceEffects.groups) {
    need('face_effects.yaml.groups[${g.id}]', g.label);
  }
  need('face_effects.yaml', 'faceEffectNone');
  for (final t in s.aiTemplates.templates) {
    need('ai_templates.yaml[${t.id}]', t.label);
    need('ai_templates.yaml[${t.id}]', t.desc);
    for (final i in t.inputs) {
      need('ai_templates.yaml[${t.id}].inputs', i.label);
    }
    for (final o in t.options) {
      for (final k in [o.label, ...o.choices]) {
        need('ai_templates.yaml[${t.id}].options', k);
      }
    }
  }
  for (final c in s.aiTemplates.categories) {
    need('ai_templates.yaml.categories[${c.id}]', c.label);
  }
  for (final r in s.idPhotos.specs) {
    need('id_photos.yaml[${r.id}]', r.label);
  }
  for (final c in s.collages.layouts) {
    if (c.strip case final p?) need('collages.yaml[${c.id}]', p.label);
  }
  for (final f in s.decor.fonts) {
    need('decor.yaml.fonts[${f.id}]', f.label);
  }
  for (final c in s.cameras) {
    need('cameras.yaml.cameras[${c.id}].label', c.label);
    need('cameras.yaml.cameras[${c.id}].note', c.note);
  }
  for (final k in s.decor.looks) {
    need('decor.yaml.looks[${k.id}]', k.label);
  }
  for (final g in s.decor.groups) {
    need('decor.yaml.groups[${g.id}]', g.label);
  }
  for (final k in s.permissions.kinds) {
    need('permissions.yaml.kinds[${k.id}]', permissionKindLabelKey(k.id));
    for (final key in [...?k.rationale?.values, ?k.deniedBody]) {
      need('permissions.yaml.kinds[${k.id}]', key);
    }
  }
  final toolLabels = {
    for (final t in s.tools.tools) t.label,
    for (final p in s.tools.parts) p.label,
  };
  for (final k in arb.values.keys) {
    if (k.startsWith('tool') && !toolLabels.contains(k)) {
      issues.warn('app_${arb.locale}.arb', '$k 를 쓰는 도구가 없어요');
    }
  }
}

void _checkCopy(Ssot s, Arb ko, List<Arb> others, Issues issues) {
  final copy = (s.gates['copy'] as Map<String, Object?>?) ?? const {};
  final maxChars = {
    for (final e in ((copy['max_chars'] as Map<String, Object?>?) ?? const {}).entries)
      e.key: e.value! as int,
  };
  final bannedKo = [...?(copy['banned_ko'] as List<Object?>?)?.cast<String>()];
  final bannedBrand = [...?(copy['banned_brand'] as List<Object?>?)?.cast<String>()];
  final placeholders = [...?(copy['placeholder_words'] as List<Object?>?)?.cast<String>()];
  final noBang = copy['forbid_exclamation'] == true;
  final noEmoji = copy['forbid_emoji'] == true;

  void rules(String where, String key, String text, {required bool korean}) {
    final v = visibleText(text);
    if (korean) {
      for (final w in bannedKo) {
        if (v.contains(w)) issues.error(where, '$key: 쓰지 않는 말 "$w" → "$v"');
      }
    }
    if (!key.startsWith('share')) {
      for (final w in bannedBrand) {
        if (v.toLowerCase().contains(w.toLowerCase())) issues.error(where, '$key: 다른 서비스 이름 "$w"');
      }
    }
    for (final w in placeholders) {
      if (v.contains(w)) issues.error(where, '$key: 자리 표시자 문구 "$w"');
    }
    if (noBang && (v.contains('!') || v.contains('！'))) issues.error(where, '$key: 느낌표를 쓰지 않아요');
    if (noEmoji && _emoji.hasMatch(v)) issues.error(where, '$key: 이모지를 쓰지 않아요');
    if (text.contains('  ')) issues.error(where, '$key: 공백이 두 칸이에요');
    if (text != text.trim()) issues.error(where, '$key: 앞뒤 공백');
  }

  for (final e in ko.values.entries) {
    rules('app_ko.arb', e.key, e.value, korean: true);
    for (final m in maxChars.entries) {
      if (e.key.endsWith(m.key)) {
        final len = visibleText(e.value).runes.length;
        if (len > m.value) {
          issues.error('app_ko.arb', '${e.key}: ${m.key} 는 ${m.value}자 이하 (지금 $len자)');
        }
      }
    }
  }
  for (final o in others) {
    for (final e in o.values.entries) {
      rules('app_${o.locale}.arb', e.key, e.value, korean: false);
    }
  }
  // 서버 필터 이름도 화면에 그대로 나가니 같은 문구 규칙을 지킨다 (ADR 0071).
  for (final f in s.filters.filters.where((f) => f.server)) {
    for (final n in f.names.entries) {
      rules('filters.yaml[${f.id}].name', n.key, n.value, korean: n.key == 'ko');
    }
  }
  for (final u in s.permissions.iosUsage) {
    for (final t in u.text.entries) {
      final where = 'permissions.yaml.ios.usage[${u.key}].${t.key}';
      rules(where, u.key, t.value, korean: t.key == 'ko');
      if (!t.value.trim().endsWith('.')) issues.error(where, '완결된 문장으로 마침표를 찍어요 (App Store 5.1.1)');
      if (t.value.runes.length < 20) issues.error(where, '이유와 예가 들어가게 더 구체적으로 써요');
    }
    for (final l in s.app.locales) {
      if (u.enabled && !u.text.containsKey(l)) {
        issues.error('permissions.yaml.ios.usage[${u.key}]', '$l 문구가 없어요');
      }
    }
  }
}

void _checkTracking(Ssot s, Issues issues) {
  for (final e in s.tracking.events) {
    for (final p in e.props) {
      final tokens = p.name.split('_');
      for (final f in s.tracking.forbidden) {
        final hit = p.name == f || tokens.contains(f) || (f.contains('_') && p.name.contains(f));
        if (hit) issues.error('tracking_plan.yaml[${e.name}]', '${p.name}: 개인·사진 데이터 속성은 금지 ($f)');
      }
    }
  }
}

void _checkPermissions(Ssot s, Issues issues) {
  final p = s.permissions;
  final kinds = {for (final k in p.kinds) k.id: k};
  for (final a in p.android) {
    if (p.androidNever.contains(a.name)) {
      issues.error('permissions.yaml', '${a.name} 는 never 목록에 있어요');
    }
    if (a.enabled && a.strip) {
      issues.error('permissions.yaml', '${a.name}: 쓰는 권한은 strip 할 수 없어요');
    }
    final kind = kinds[a.kind];
    if (kind != null && !kind.enabled && a.enabled) {
      issues.error('permissions.yaml', '${a.name}: 꺼진 종류(${kind.id})의 권한은 enabled: false 로 둬요');
    }
  }
  for (final u in p.iosUsage) {
    if (p.iosNever.contains(u.key)) issues.error('permissions.yaml', '${u.key} 는 never 목록에 있어요');
    final kind = kinds[u.kind];
    if (kind != null && !kind.enabled && u.enabled) {
      issues.error('permissions.yaml', '${u.key}: 꺼진 종류(${kind.id})의 문구는 enabled: false 로 둬요');
    }
  }
  final manifest = s.repo.readOrNull('apps/mobile/android/app/src/main/AndroidManifest.xml');
  if (manifest != null) {
    for (final n in p.androidNever) {
      if (manifest.contains('"$n"')) issues.error('AndroidManifest.xml', '$n 을 선언하면 안 돼요');
    }
  }
  final plist = s.repo.readOrNull('apps/mobile/ios/Runner/Info.plist');
  if (plist != null) {
    for (final n in p.iosNever) {
      if (plist.contains('<key>$n</key>')) issues.error('Info.plist', '$n 을 선언하면 안 돼요');
    }
  }
}

const _androidMain = 'apps/mobile/android/app/src/main';

/// 백업에서 빼야 하는 자리 전부 (developer.android.com/identity/data/autobackup 의 domain 목록).
const _backupDomains = [
  'root',
  'file',
  'database',
  'sharedpref',
  'external',
  'device_root',
  'device_file',
  'device_database',
  'device_sharedpref',
];

/// 사진이 시스템 백업으로 폰 밖에 나가지 않는지 (개인정보 처리방침 제1조 2항, ADR 0069).
List<String> backupErrors(Repo repo) {
  String bare(String? xml) => (xml ?? '').replaceAll(RegExp(r'<!--[\s\S]*?-->'), '');
  final app =
      RegExp(r'<application\b[^>]*>')
          .firstMatch(bare(repo.readOrNull('$_androidMain/AndroidManifest.xml')))?[0] ??
      '';
  final rules = bare(repo.readOrNull('$_androidMain/res/xml/data_extraction_rules.xml'));
  final ios = repo.readOrNull('apps/mobile/ios/Runner/AppDelegate.swift') ?? '';
  return [
    if (!app.contains('android:allowBackup="false"'))
      'AndroidManifest.xml 에 allowBackup="false" 가 없어요 (기본은 켜짐)',
    if (!app.contains('android:dataExtractionRules="@xml/data_extraction_rules"'))
      'AndroidManifest.xml 에 dataExtractionRules 가 없어요 (Android 12+ 기기 이동)',
    for (final way in ['cloud-backup', 'device-transfer'])
      for (final d in _backupDomains)
        if (!(RegExp('<$way>[\\s\\S]*?</$way>').firstMatch(rules)?[0] ?? '').contains(
          '<exclude domain="$d" path="." />',
        ))
          'data_extraction_rules.xml <$way> 가 $d 를 안 빼요',
    if (!RegExp(r'\bisExcludedFromBackup = true').hasMatch(ios) ||
        !ios.contains('Self.keepOutOfBackup()'))
      'AppDelegate.swift 가 앱 지원 폴더를 백업에서 안 빼요',
  ];
}

/// '공유 → 뷰티체인지'를 받겠다고 적었으면 받은 사진을 읽는 코드도 있어야 한다 (눌러도 아무 일 없는 버튼 금지).
List<String> shareInErrors(Repo repo) {
  final manifest = repo.readOrNull('$_androidMain/AndroidManifest.xml') ?? '';
  final takes = RegExp(r'<intent-filter>[\s\S]*?</intent-filter>')
      .allMatches(manifest)
      .any((m) => m[0]!.contains('android.intent.action.SEND'));
  final activity =
      repo.readOrNull('$_androidMain/kotlin/com/beautychange/app/MainActivity.kt') ?? '';
  return [
    if (takes && !activity.contains('EXTRA_STREAM'))
      'AndroidManifest.xml 이 다른 앱의 사진을 받겠다는데 MainActivity 에 읽는 코드가 없어요',
  ];
}

double _luminance(String hex) {
  final v = int.parse(hex.substring(hex.length - 6), radix: 16);
  double ch(int c) {
    final x = c / 255;
    return x <= 0.04045 ? x / 12.92 : math.pow((x + 0.055) / 1.055, 2.4).toDouble();
  }

  return 0.2126 * ch((v >> 16) & 255) + 0.7152 * ch((v >> 8) & 255) + 0.0722 * ch(v & 255);
}

double contrastRatio(String a, String b) {
  final la = _luminance(a);
  final lb = _luminance(b);
  final hi = math.max(la, lb);
  final lo = math.min(la, lb);
  return (hi + 0.05) / (lo + 0.05);
}

void _checkContrast(Ssot s, Issues issues) {
  final min =
      (((s.gates['accessibility'] as Map<String, Object?>?) ?? const {})['text_contrast_min']
              as num?)
          ?.toDouble() ??
      4.5;
  final pairs = (s.tokens.json['contrast_pairs'] as List<Object?>?) ?? const [];
  for (final pair in pairs) {
    final pr = (pair! as List<Object?>).cast<String>();
    String color(String ref) {
      final parts = ref.split('.');
      return s.tokens.colors(parts[0])[parts[1]] ?? '#000000';
    }

    final ratio = contrastRatio(color(pr[0]), color(pr[1]));
    if (ratio < min) {
      issues.error(
        'design_tokens.json',
        '${pr[0]} / ${pr[1]} 대비 ${ratio.toStringAsFixed(2)} < $min',
      );
    }
  }
}

/// 글꼴: 토큰이 쓰는 굵기마다 파일이 있고, 그 파일이 앱에 있고, pubspec.yaml fonts 에 같은 이름·굵기로 적혀 있는지.
void _checkFont(Ssot s, Issues issues) {
  final font = s.tokens.json['font'] as Map<String, Object?>?;
  if (font == null) return;
  const where = 'design_tokens.json.font';
  final family = font['family'] as String? ?? '';
  final dir = font['dir'] as String? ?? '';
  final weights = (font['weights'] as Map<String, Object?>? ?? const {}).map(
    (k, v) => MapEntry(k, v as String? ?? ''),
  );
  final used = {
    for (final v in ((s.tokens.json['type'] as Map<String, Object?>?) ?? const {}).values)
      '${(v! as Map<String, Object?>)['weight']}',
  };
  for (final w in used) {
    if (!weights.containsKey(w)) issues.error(where, '글자 토큰이 굵기 $w 를 쓰는데 글꼴 파일이 없어요');
  }
  // 자간: 큰 제목만 살짝 좁힌다 (본문은 글꼴 기본 — Pretendard 는 자간 없이 쓰도록 만든 글꼴).
  // 크기의 3% 보다 좁히면 한글 받침이 붙어 보인다.
  for (final e in ((s.tokens.json['type'] as Map<String, Object?>?) ?? const {}).entries) {
    final v = e.value! as Map<String, Object?>;
    final tr = v['tracking'];
    if (tr == null) continue;
    final size = (v['size'] as num?)?.toDouble() ?? 0;
    if (tr is! num || tr > 0.5 || tr < -size * 0.03) {
      issues.error('design_tokens.json.type.${e.key}.tracking', '자간은 -크기×3% ~ 0.5 사이 숫자여야 해요');
    }
  }
  final pubspec = s.repo.readOrNull('apps/mobile/pubspec.yaml') ?? '';
  if (!RegExp('family:\\s*${RegExp.escape(family)}\\s*\$', multiLine: true).hasMatch(pubspec)) {
    issues.error('apps/mobile/pubspec.yaml', 'fonts 에 family: $family 가 없어요');
  }
  for (final e in weights.entries) {
    final asset = '$dir/${e.value}';
    if (!s.repo.exists('apps/mobile/$asset')) {
      issues.error(where, '글꼴 파일이 없어요: apps/mobile/$asset');
    }
    final entry = RegExp('asset:\\s*${RegExp.escape(asset)}\\s*\\n\\s*weight:\\s*${e.key}\\b');
    if (!entry.hasMatch(pubspec)) {
      issues.error('apps/mobile/pubspec.yaml', 'fonts 에 $asset (weight: ${e.key}) 가 없어요');
    }
  }
  // 큰 제목 글꼴: 파일이 앱에 있고 pubspec 에 같은 이름·굵기로 적혀 있는지.
  if (font['heading'] case final Map<String, Object?> h) {
    final asset = '$dir/${h['file']}';
    if (!s.repo.exists('apps/mobile/$asset')) {
      issues.error('$where.heading', '제목 글꼴 파일이 없어요: apps/mobile/$asset');
    }
    final hf = h['family'] as String? ?? '';
    if (!RegExp('family:\\s*${RegExp.escape(hf)}\\s*\$', multiLine: true).hasMatch(pubspec)) {
      issues.error('apps/mobile/pubspec.yaml', 'fonts 에 family: $hf 가 없어요');
    }
    final entry = RegExp(
      'asset:\\s*${RegExp.escape(asset)}\\s*\\n\\s*weight:\\s*${h['weight']}\\b',
    );
    if (!entry.hasMatch(pubspec)) {
      issues.error('apps/mobile/pubspec.yaml', 'fonts 에 $asset (weight: ${h['weight']}) 가 없어요');
    }
  }
  final license = font['license'] as String?;
  if (license != null && !s.repo.exists('apps/mobile/$license')) {
    issues.error(where, '글꼴 사용 허락 파일이 없어요: apps/mobile/$license');
  }
}

/// AI 템플릿 표지: 파일이 있고, WebP 이고, 너무 크지 않고, pubspec assets 에 폴더가 있는지.
/// 표지 없는 템플릿은 개발 중 경고(묶음 색 카드로 보임), 출시 검사에서는 오류.
void _checkAiCovers(Ssot s, Issues issues, {required bool release}) {
  final templates = s.aiTemplates.templates;
  if (templates.isEmpty) return;
  final used = <String>{};
  for (final t in templates) {
    final where = 'ai_templates.yaml[${t.id}].cover';
    final cover = t.cover;
    // 목록에 안 보이는 템플릿(말로 고치기)은 표지 카드가 없다.
    if (cover == null && !t.listed) continue;
    if (cover == null) {
      (release ? issues.error : issues.warn)(where, '표지 사진이 없어요');
      continue;
    }
    used.add(cover);
    final path = 'apps/mobile/$cover';
    if (!s.repo.exists(path)) {
      issues.error(where, '파일이 없어요: $path');
      continue;
    }
    final bytes = s.repo.readBytes(path);
    final webp =
        bytes.length > 12 &&
        ascii.decode(bytes.sublist(0, 4), allowInvalid: true) == 'RIFF' &&
        ascii.decode(bytes.sublist(8, 12), allowInvalid: true) == 'WEBP';
    if (!webp) issues.error(where, 'WebP 파일이어야 해요');
    if (bytes.length > aiCoverMaxBytes) {
      issues.error(where, '${bytes.length} 바이트예요 (상한 $aiCoverMaxBytes)');
    }
  }
  final pubspec = s.repo.readOrNull('apps/mobile/pubspec.yaml') ?? '';
  if (used.isNotEmpty &&
      !RegExp('^\\s*-\\s*${RegExp.escape(aiCoverDir)}\\s*\$', multiLine: true).hasMatch(pubspec)) {
    issues.error('apps/mobile/pubspec.yaml', 'assets 에 $aiCoverDir 가 없어요');
  }
  for (final f in s.repo.list('apps/mobile/$aiCoverDir')) {
    final rel = '$aiCoverDir${f.split('/').last}';
    if (!used.contains(rel)) issues.warn('apps/mobile/$rel', '쓰는 템플릿이 없는 표지예요');
  }
}

void _checkGenerated(Ssot s, Issues issues, List<GenFile> generated) {
  final expected = Materializer(s.repo, issues).materialize(generated);
  for (final e in expected.entries) {
    final current = s.repo.readOrNull(e.key);
    if (current != e.value) {
      issues.error(e.key, current == null ? '생성물이 없어요' : '생성물이 원본과 달라요');
    }
  }
}

void _checkFilters(Ssot s, Issues issues, {required bool release}) {
  final gates = FilterGates.fromYaml(s.gates);
  for (final f in s.filters.filters) {
    final where = 'filters.yaml[${f.id}]';
    for (final l in s.filters.lutsOf(f)) {
      final hasRecipe = s.repo.exists('design/filters/${l.id}.yaml');
      final hasCube = s.repo.exists('design/filters/${l.id}.cube');
      if (!hasRecipe && !hasCube) {
        issues.warn(where, '레시피(design/filters/${l.id}.yaml)나 .cube 원본이 없어요');
      }
      if (!s.repo.exists(l.path)) {
        (release ? issues.error : issues.warn)(where, '${l.path} 이 없어요 (bc_tool lut bake)');
        continue;
      }
      final bytes = s.repo.readBytes(l.path);
      final key = l.id == f.frontLut ? 'front_sha256' : 'sha256';
      if (l.sha256 == null) {
        (release ? issues.error : issues.warn)(where, '$key 이 비어 있어요 (bc_tool lut pack)');
      } else if (l.sha256 != sha256.convert(bytes).toString()) {
        issues.error(where, 'LUT 파일 해시가 $key 과 달라요 (bc_tool lut pack)');
      }
      if (!release) continue;
      final lut = Lut3D.fromPng(bytes);
      if (lut.size != s.filters.lutSize) {
        issues.error(where, 'LUT 크기 ${lut.size} ≠ ${s.filters.lutSize}');
      }
      for (final failure in verifyFilterLut(f, gates, lut, l.intensity).failures) {
        issues.error(where, '승인 기준(${l.id}): $failure');
      }
    }
  }
  if (!release) return;
  for (final id in staleLuts(s)) {
    issues.error('design/filters/$id', '원본과 색표가 달라요 (bc_tool lut bake · pack)');
  }
}
