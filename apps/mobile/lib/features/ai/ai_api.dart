import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:beautychange/features/ai/ai_memory.dart';
import 'package:beautychange/features/samples/sample.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 서버 주소. 빌드 때 `--dart-define=BC_API_URL=https://…` 로만 넣는다. 비어 있으면 AI 템플릿을 숨긴다.
const bcApiUrl = String.fromEnvironment('BC_API_URL');

/// 서버가 준 오류 코드 (server/crates/bc_api/src/error.rs). network = 서버에 닿지 못함.
class AiApiException implements Exception {
  const new(this.code, [this.status = 0]);

  final String code;
  final int status;

  @override
  String toString() => 'AiApiException($code, $status)';
}

/// 서버가 켠 로그인 기능 (GET /v1/auth/options).
@immutable
class AuthOptions {
  const new({this.passwordReset = false});

  factory fromJson(Map<String, Object?> j) =>
      AuthOptions(passwordReset: j['password_reset'] as bool? ?? false);

  final bool passwordReset;
}

/// 소담이 되묻는 카드 한 장 (질문 + 고를 것 2~4개). 글은 소담이 이 사용자·사진에 맞춰 쓴 것 — 앱은 그리기만 한다.
@immutable
class AiAsk {
  const new({required this.question, required this.options});

  final String question;
  final List<AiAskOption> options;

  /// 서버 글을 받는다. 틀린 장(질문 없음·고를 것 둘 미만)은 버린다.
  static List<AiAsk> listFrom(Object? v) => [
    if (v case final List<Object?> list)
      for (final q in list)
        if (q case {'question': final String question, 'options': final List<Object?> opts}
            when question.trim().isNotEmpty)
          if ([
                for (final o in opts)
                  if (o case {'label': final String label} when label.trim().isNotEmpty)
                    AiAskOption(
                      label: label.trim(),
                      detail: o['detail'] is String ? (o['detail']! as String).trim() : '',
                    ),
              ]
              case final options when options.length >= 2)
            AiAsk(question: question.trim(), options: options),
  ];

  @override
  bool operator ==(Object other) =>
      other is AiAsk && other.question == question && listEquals(other.options, options);

  @override
  int get hashCode => Object.hash(question, Object.hashAll(options));
}

@immutable
class AiAskOption {
  const new({required this.label, this.detail = ''});

  final String label;

  /// 한 줄 설명. 없으면 빈 글.
  final String detail;

  @override
  bool operator ==(Object other) =>
      other is AiAskOption && other.label == label && other.detail == detail;

  @override
  int get hashCode => Object.hash(label, detail);
}

/// 작업 상태 (GET /v1/ai/jobs/{id}).
class AiJob {
  const new({
    required this.id,
    required this.template,
    required this.status,
    required this.variants,
    required this.credits,
    required this.results,
    required this.error,
    required this.expired,
    this.refunded = false,
    this.notes = const [],
    this.thinking,
    this.reply,
    this.ask = const [],
    this.remember = const [],
    this.forget = const [],
    this.outOfPictures = false,
  });

  factory fromJson(Map<String, Object?> j) => AiJob(
    id: j['id']! as String,
    template: j['template']! as String,
    status: j['status']! as String,
    variants: (j['variants']! as num).toInt(),
    credits: (j['credits']! as num).toInt(),
    results: (j['results']! as num).toInt(),
    error: j['error'] as String?,
    expired: j['expired'] == true,
    refunded: j['refunded'] == true,
    notes: [
      if (j['notes'] case final List<Object?> list)
        for (final n in list)
          if (n case final String t when t.trim().isNotEmpty) t.trim(),
    ],
    thinking: _text(j['thinking']),
    reply: _text(j['reply']),
    ask: AiAsk.listFrom(j['ask']),
    remember: AiRemember.listFrom(j['remember']),
    forget: [
      if (j['forget'] case final List<Object?> list)
        for (final f in list)
          if (f case final String t when t.trim().isNotEmpty) t.trim(),
    ],
    outOfPictures: j['out_of_pictures'] == true,
  );

  static String? _text(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;

  final String id;
  final String template;

  /// queued | running | done | failed
  final String status;
  final int variants;
  final int credits;
  final int results;

  /// blocked | canceled | failed
  final String? error;
  final bool expired;

  /// 끝나지 못했고 크레딧을 돌려받았는지.
  final bool refunded;

  /// 서버(AI)가 단계마다 쓴 한 줄 (오래된 것부터, ADR 0075). 서버가 안 주면 비어 있고,
  /// 그때 앱은 상태(차례 기다림·그리는 중)만 보여 준다 — 앱이 문장을 지어내지 않는다.
  final List<String> notes;

  /// 소담의 생각 요약 (한국어로 옮긴 것, ADR 0075). 만드는 동안 계속 바뀐다.
  final String? thinking;

  /// 소담이 대화 칸에 쓴 답 (마크다운 굵게·목록). 쓰는 중이면 쓰던 데까지.
  final String? reply;

  /// 소담이 되묻는 카드. 있으면 그림 없이 끝났고, 답은 [AiJobRequest.answer] 로 다음 말에 보낸다.
  final List<AiAsk> ask;

  /// 이번 말에서 서버가 뽑은 오래 기억할 취향 (ADR 0075 보탬 3). 저장은 앱이 폰에만.
  final List<AiRemember> remember;

  /// 잊어 달라고 한 앞 기억 (앱이 보낸 글 그대로).
  final List<String> forget;

  /// 그림이 다 떨어져서 소담이 말로만 도왔다 (ADR 0076). 앱이 묶음 카드를 띄운다.
  final bool outOfPictures;

  bool get finished => status == 'done' || status == 'failed';
}

/// 만들기 요청.
class AiJobRequest {
  const new({
    required this.template,
    required this.images,
    required this.clientKey,
    this.variants = 1,
    this.prompt,
    this.consentOther = false,
    this.answer = false,
    this.context = const [],
    this.memory = const [],
    this.mask,
  });

  final String template;

  /// 사진 칸 순서대로 PNG.
  final List<Uint8List> images;
  final int variants;
  final String? prompt;
  final bool consentOther;

  /// 소담 카드에 답해서 보낸 말 (서버가 이 차례엔 다시 묻지 않는다).
  final bool answer;

  /// 같은 대화의 앞 작업 id (오래된 것부터). 소담이 앞에서 오간 말·만든 그림을 이어 본다 — 내용은 서버가 꺼낸다.
  final List<String> context;

  /// 폰에 적어 둔 취향 기억 (켜 둔 사람만). 서버엔 말과 같이 24시간만 남는다.
  final List<String> memory;

  /// 붓으로 칠한 곳 (지우기 템플릿만). PNG, 첫 사진과 같은 크기, 알파 0 = 고칠 곳.
  final Uint8List? mask;

  /// 버튼을 두 번 눌러도 한 번만 만들고 한 번만 결제되게 (서버 client_key).
  final String clientKey;
}

/// 앱 ↔ 서버 AI 약속 (server/openapi.yaml). 테스트는 가짜로 바꾼다.
/// GET /v1/me 와 로그인 응답 (ADR 0026). [provider] 는 'apple'·'google', 로그인 안 했으면 null.
@immutable
class AiMe {
  const new({required this.userId, required this.credits, this.provider, AiWallet? wallet})
    // ignore: prefer_initializing_formals — 밖에서는 [wallet] 게터만 쓴다 (서버가 안 주면 대신 채운 값).
    : _wallet = wallet;

  factory fromJson(Map<String, Object?> j) {
    final id = j['user_id'];
    if (id is! String || id.isEmpty) throw const AiApiException('internal');
    final account = j['account'];
    final credits = (j['credits'] as num?)?.toInt() ?? 0;
    return AiMe(
      userId: id,
      credits: credits,
      provider: account is Map ? account['provider'] as String? : null,
      wallet: AiWallet.fromMe(j, credits),
    );
  }

  final String userId;
  final int credits;
  final String? provider;
  final AiWallet? _wallet;

  /// 남은 그림 나눠 보기 (ADR 0076). 서버가 안 주면 전부 '산 그림'으로 본다.
  AiWallet get wallet => _wallet ?? AiWallet(bought: credits);
}

/// 구독 등급 (ADR 0077). 같은 이용 권한(PRO) 안에서 PRO+ 가 위.
enum AiTier {
  free,
  pro,
  plus;

  /// 지금보다 한 칸 위 (맨 위면 null) — 다 썼을 때 권하는 플랜.
  AiTier? get next => switch (this) {
    AiTier.free => AiTier.pro,
    AiTier.pro => AiTier.plus,
    AiTier.plus => null,
  };

  static AiTier parse(Object? v) =>
      AiTier.values.where((t) => t.name == v).firstOrNull ?? AiTier.free;
}

/// 남은 그림·오늘 말한 횟수 (GET /v1/me `credits_detail`·`plan`·`chat_today`, ADR 0076·0077):
/// 그림 = 구독에 든 이번 기간 몫 + 받은 것(처음 받은 것 등). 쓸 때는 이번 기간 몫부터 빠진다 (ADR 0030).
@immutable
class AiWallet {
  const new({
    this.periodLeft = 0,
    this.periodTotal = 0,
    this.periodEndsAt,
    this.bought = 0,
    this.tier = AiTier.free,
    this.chatUsed,
    this.chatLimit,
  });

  /// `/v1/me` 전체에서 읽는다. 내역이 없는 옛 서버면 전부 받은 그림으로.
  factory fromMe(Map<String, Object?> j, int credits) {
    final v = j['credits_detail'];
    final d = v is Map<String, Object?> ? v : const <String, Object?>{};
    int n(Map<String, Object?> m, String k) => ((m[k] as num?)?.toInt() ?? 0).clamp(0, 1 << 30);
    final ends = d['period_ends_at'];
    final chat = j['chat_today'];
    final c = chat is Map<String, Object?> ? chat : null;
    return AiWallet(
      periodLeft: n(d, 'period_left'),
      periodTotal: n(d, 'period_total'),
      periodEndsAt: ends is String ? DateTime.tryParse(ends)?.toLocal() : null,
      bought: v is Map ? n(d, 'bought') : credits.clamp(0, 1 << 30),
      tier: AiTier.parse(j['plan']),
      chatUsed: c == null ? null : n(c, 'used'),
      chatLimit: c == null ? null : n(c, 'limit'),
    );
  }

  final int periodLeft;
  final int periodTotal;

  /// 이번 기간이 끝나고 다시 채워지는 때. 구독 몫이 없으면 null.
  final DateTime? periodEndsAt;
  final int bought;

  int get total => periodLeft + bought;

  /// 구독에 그림이 들어 있는지 (평생 이용권·무료는 없다).
  bool get hasPeriod => periodTotal > 0;

  final AiTier tier;

  /// 최근 24시간 소담과 말한 횟수·그 플랜의 한도. 서버가 안 주면 null.
  final int? chatUsed;
  final int? chatLimit;

  @override
  bool operator ==(Object other) =>
      other is AiWallet &&
      other.periodLeft == periodLeft &&
      other.periodTotal == periodTotal &&
      other.periodEndsAt == periodEndsAt &&
      other.bought == bought &&
      other.tier == tier &&
      other.chatUsed == chatUsed &&
      other.chatLimit == chatLimit;

  @override
  int get hashCode =>
      Object.hash(periodLeft, periodTotal, periodEndsAt, bought, tier, chatUsed, chatLimit);
}

/// 내 계정의 로그인 방법 하나. provider 는 'apple'·'google'·'kakao'·'password', email 은 가린 이메일(password 만).
typedef AccountLogin = ({String provider, String? email});

/// 내 계정으로 로그인한 기기 하나. platform 은 'ios'·'android', 모르면 null.
typedef AccountDevice = ({String id, String? platform, DateTime lastSeen, bool current});

/// 계정 화면이 보여 줄 것 (GET /v1/account, ADR 0058).
@immutable
class AccountInfo {
  const new({required this.logins, required this.devices});

  factory fromJson(Map<String, Object?> j) => AccountInfo(
    logins: [
      for (final e in j['logins']! as List<Object?>)
        if (e case {'provider': final String p}) (provider: p, email: e['email'] as String?),
    ],
    devices: [
      for (final e in j['devices']! as List<Object?>)
        if (e case {'id': final String id, 'last_seen_at': final String at})
          (
            id: id,
            platform: e['platform'] as String?,
            lastSeen: DateTime.parse(at),
            current: e['current'] == true,
          ),
    ],
  );

  final List<AccountLogin> logins;
  final List<AccountDevice> devices;
}

/// 템플릿 인기 수와, 신고가 쌓여 잠시 멈춘 템플릿 (ADR 0029·0058).
@immutable
class TemplateStats {
  const new({this.popular = const {}, this.paused = const {}});

  final Map<String, int> popular;
  final Set<String> paused;
}

abstract interface class AiApi {
  /// 기기 토큰이 없으면 만든다.
  Future<void> ensureDevice({int? birthYear});
  Future<int> credits();

  /// 서버가 정한 내 사용자 id (GET /v1/me). 결제 사용자와 묶을 때 쓴다 (ADR 0025).
  Future<String> userId();

  /// 내 정보 (크레딧·로그인 상태).
  Future<AiMe> me();

  /// 이 기기를 Google 계정에 묶는다. 틀린 토큰이면 AiApiException('bad_login').
  Future<AiMe> loginGoogle(String idToken);

  /// 이 기기를 Apple 계정에 묶는다 (서버가 1회용 인가 코드를 Apple 에 바꾼다).
  Future<AiMe> loginApple(String authorizationCode);

  /// 이 기기를 카카오 계정에 묶는다 (카카오 OpenID Connect ID 토큰).
  Future<AiMe> loginKakao(String idToken);

  /// 이 서버가 켠 것 (메일 설정이 없으면 비밀번호 찾기를 숨긴다).
  Future<AuthOptions> authOptions();

  /// 원격 설정 (운영자가 바꾼 값만, 출입증 없이). 키 → 값.
  Future<Map<String, Object?>> remoteConfig();

  /// 이용 통계 보내기 (ADR 0047). 출입증 없이 — 누가 보냈는지 서버도 모르게.
  Future<void> sendEvents(String session, List<Map<String, Object>> events);

  /// 필터·카메라 카드에 쓰는 공개 견본 목록 (ADR 0043, 출입증 없이).
  Future<List<Sample>> samples();

  /// 견본 사진 한 장 (WebP). 이름이 곧 내용 확인값이다.
  Future<Uint8List> sampleImage(String sha256);

  /// 서버로 내는 필터 목록 (ADR 0071). 출입증 없이. 모양은 앱이 parseFilterDrop 으로 다시 본다.
  Future<Object?> filters();

  /// 필터 색표 한 장 (PNG). 이름이 곧 내용 확인값이다.
  Future<Uint8List> filterLut(String sha256);

  /// 템플릿별 인기 수 (최근 14일 끝까지 만든 수, 적게 쓰였으면 빈 값)와 멈춘 템플릿. 출입증 없이.
  Future<TemplateStats> templateStats();

  /// 이메일+비밀번호 가입. 이미 있는 이메일이면 AiApiException('email_taken').
  Future<AiMe> passwordSignup({required String email, required String password, int? birthYear});

  /// 이메일+비밀번호 로그인. 틀리면 'bad_login', 너무 많이 틀리면 'too_many_attempts'.
  Future<AiMe> passwordLogin({required String email, required String password});

  /// 비밀번호 찾기 번호를 메일로 (가입한 이메일이 아니어도 똑같이 끝난다).
  Future<void> passwordResetStart(String email);

  /// 번호가 맞으면 비밀번호를 바꾸고 이 기기로 로그인 (다른 기기는 로그아웃).
  Future<AiMe> passwordResetFinish({
    required String email,
    required String code,
    required String newPassword,
  });

  /// 로그인한 채로 비밀번호 바꾸기. 다른 기기는 로그아웃된다. 지금 비밀번호가 틀리면 'bad_login'.
  Future<void> passwordChange({required String current, required String next});

  /// 내 계정의 로그인 방법과 기기. 로그인 안 했으면 AiApiException('not_signed_in').
  Future<AccountInfo> account();

  /// 로그인 방법 더하기. 다른 계정에 붙은 로그인이면 'login_taken'.
  Future<AccountInfo> addLogin(String provider, String credential);

  /// 로그인 방법 빼기. 마지막 하나면 'last_login'.
  Future<AccountInfo> removeLogin(String provider);

  /// 다른 기기 로그아웃. [id] 가 null 이면 이 기기 말고 모두.
  Future<AccountInfo> removeDevice([String? id]);

  /// 이 기기만 로그아웃. 서버에 못 닿아도 기기 토큰은 지운다 (다음 요청이 새 익명 기기로 시작).
  Future<void> logout();

  /// 계정 삭제. 서버가 지운 뒤에만 기기 토큰을 지운다 (실패하면 그대로 — 다시 시도할 수 있게).
  Future<void> deleteAccount();
  Future<AiJob> create(AiJobRequest req);
  Future<AiJob> job(String id);

  /// 만들기 멈추기. 이미 다 됐으면 그 상태(done)를 준다.
  Future<AiJob> cancel(String id);
  Future<Uint8List> result(String id, int n);

  /// 결과 한 장 신고 (ADR 0022). [reason] 은 [aiReportReasons] 중 하나.
  Future<void> report(String id, int n, {required String reason, String? note});

  /// 내 신고 내역 (새것부터, GET /v1/ai/reports).
  Future<List<AiReportEntry>> myReports();

  /// 말로 효과 만들기 (ADR 0068). 적은 말과 지금 만들던 조각만 보낸다 — 사진은 안 보낸다.
  Future<EffectWords> effectFromWords(
    String words, {
    required EffectMix now,
    required bool pro,
    required bool wearsGlasses,
  });
}

/// 말로 만든 효과. leftOut = 말한 것 중 앱에 없는 것이 있어 빼고 만들었다.
typedef EffectWords = ({EffectMix mix, bool leftOut});

/// 내 신고 한 줄. [status] 는 open·reviewed·actioned·dismissed.
class AiReportEntry {
  const new({
    required this.id,
    required this.template,
    required this.reason,
    required this.status,
    required this.createdAt,
  });

  factory fromJson(Map<String, Object?> j) => AiReportEntry(
    id: j['id']! as String,
    template: j['template']! as String,
    reason: j['reason']! as String,
    status: j['status']! as String,
    createdAt: DateTime.parse(j['created_at']! as String),
  );

  final String id;
  final String template;
  final String reason;
  final String status;
  final DateTime createdAt;
}

/// 신고 이유 (서버 reports.rs REASONS 와 같은 순서).
const aiReportReasons = ['sexual', 'violent', 'hateful', 'minor', 'likeness', 'other'];

/// 같은 요청을 다시 보낼 때 쓰는 열쇠. 화면 하나가 '만들기'를 누를 때마다 하나.
String newClientKey() {
  final r = Random.secure();
  return List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}

/// dart:io HttpClient 로 직접 (의존성 없이). 토큰은 기기 설정에 둔다 — 크레딧만 다룰 수 있는 열쇠다.
class HttpAiApi implements AiApi {
  new(this.base, this.prefs, {HttpClient? client, this.timeout = const Duration(seconds: 60)})
    : _http = client ?? HttpClient();

  final Uri base;
  final TokenStore prefs;
  final HttpClient _http;

  /// 답이 없을 때 기다리는 시간. 보낼 것이 크면 [_uploadBytesPerSecond] 만큼 더 기다린다.
  final Duration timeout;

  /// 이보다 느린 통신이면 사진 보내기를 그만둔다 (15MB 에 5분).
  static const _uploadBytesPerSecond = 50000;

  Future<void>? _ensuring;

  /// 여러 화면이 한꺼번에 불러도 기기는 한 번만 등록한다 (늦은 답이 앞 출입증을 덮지 않게).
  @override
  Future<void> ensureDevice({int? birthYear}) async {
    if (prefs.token != null) return;
    await (_ensuring ??= _register(birthYear).whenComplete(() => _ensuring = null));
  }

  Future<void> _register(int? birthYear) async {
    final res = await _send(
      'POST',
      '/v1/devices',
      body: utf8.encode(
        jsonEncode({
          'birth_year': ?birthYear,
          // 기기 목록에 종류만 (이름·모델은 안 보낸다).
          'platform': ?(Platform.isIOS
              ? 'ios'
              : Platform.isAndroid
              ? 'android'
              : null),
        }),
      ),
      contentType: 'application/json',
      auth: false,
    );
    final token = (jsonDecode(utf8.decode(res)) as Map<String, Object?>)['token'];
    if (token is! String || token.isEmpty) throw const AiApiException('internal');
    await prefs.save(token);
  }

  @override
  Future<int> credits() async => (await me()).credits;

  @override
  Future<String> userId() async => (await me()).userId;

  @override
  Future<AiMe> me() async => _me(await _send('GET', '/v1/me'));

  @override
  Future<AiMe> loginGoogle(String idToken) async => _me(
    await _send(
      'POST',
      '/v1/auth/google',
      body: utf8.encode(jsonEncode({'id_token': idToken})),
      contentType: 'application/json',
    ),
  );

  @override
  Future<AiMe> loginApple(String authorizationCode) async => _me(
    await _send(
      'POST',
      '/v1/auth/apple',
      body: utf8.encode(jsonEncode({'authorization_code': authorizationCode})),
      contentType: 'application/json',
    ),
  );

  Future<Uint8List> _postJson(String path, Map<String, Object?> body) =>
      _send('POST', path, body: utf8.encode(jsonEncode(body)), contentType: 'application/json');

  @override
  Future<AiMe> loginKakao(String idToken) async =>
      _me(await _postJson('/v1/auth/kakao', {'id_token': idToken}));

  @override
  Future<AuthOptions> authOptions() async => AuthOptions.fromJson(
    jsonDecode(utf8.decode(await _send('GET', '/v1/auth/options', auth: false)))
        as Map<String, Object?>,
  );

  @override
  Future<TemplateStats> templateStats() async {
    final body = jsonDecode(
      utf8.decode(await _send('GET', '/v1/ai/templates/popular', auth: false)),
    );
    if (body case {'counts': final Map<String, Object?> counts}) {
      final paused = body['paused'];
      return TemplateStats(
        popular: {
          for (final e in counts.entries)
            if (e.value case final int n when n > 0) e.key: n,
        },
        paused: {if (paused is List) ...paused.whereType<String>()},
      );
    }
    throw const FormatException('popular: counts 가 없어요');
  }

  @override
  Future<void> sendEvents(String session, List<Map<String, Object>> events) => _send(
    'POST',
    '/v1/events',
    body: utf8.encode(jsonEncode({'session': session, 'events': events})),
    contentType: 'application/json',
    auth: false,
  );

  @override
  Future<Map<String, Object?>> remoteConfig() async {
    final body = jsonDecode(utf8.decode(await _send('GET', '/v1/config', auth: false)));
    if (body case {'values': final Map<String, Object?> values}) return values;
    throw const FormatException('config: values 가 없어요');
  }

  @override
  Future<List<Sample>> samples() async {
    final body = jsonDecode(utf8.decode(await _send('GET', '/v1/samples', auth: false)));
    if (body case {'items': final List<Object?> items}) {
      return [for (final j in items) ?Sample.fromJson(j)];
    }
    throw const FormatException('samples: items 가 없어요');
  }

  @override
  Future<Uint8List> sampleImage(String sha256) =>
      _send('GET', '/v1/media/$sha256.webp', auth: false);

  @override
  Future<Object?> filters() async =>
      jsonDecode(utf8.decode(await _send('GET', '/v1/filters', auth: false)));

  @override
  Future<Uint8List> filterLut(String sha256) => _send('GET', '/v1/luts/$sha256.png', auth: false);

  @override
  Future<AiMe> passwordSignup({
    required String email,
    required String password,
    int? birthYear,
  }) async => _me(
    await _postJson('/v1/auth/password/signup', {
      'email': email,
      'password': password,
      'birth_year': ?birthYear,
    }),
  );

  @override
  Future<AiMe> passwordLogin({required String email, required String password}) async =>
      _me(await _postJson('/v1/auth/password/login', {'email': email, 'password': password}));

  @override
  Future<void> passwordResetStart(String email) async {
    await _postJson('/v1/auth/password/reset/start', {'email': email});
  }

  @override
  Future<AiMe> passwordResetFinish({
    required String email,
    required String code,
    required String newPassword,
  }) async => _me(
    await _postJson('/v1/auth/password/reset/finish', {
      'email': email,
      'code': code,
      'new_password': newPassword,
    }),
  );

  @override
  Future<void> passwordChange({required String current, required String next}) =>
      _postJson('/v1/auth/password/change', {'current_password': current, 'new_password': next});

  static AccountInfo _account(Uint8List res) =>
      AccountInfo.fromJson(jsonDecode(utf8.decode(res)) as Map<String, Object?>);

  @override
  Future<AccountInfo> account() async => _account(await _send('GET', '/v1/account'));

  @override
  Future<AccountInfo> addLogin(String provider, String credential) async =>
      _account(await _postJson('/v1/account/logins/$provider', {'credential': credential}));

  @override
  Future<AccountInfo> removeLogin(String provider) async =>
      _account(await _send('DELETE', '/v1/account/logins/$provider'));

  @override
  Future<AccountInfo> removeDevice([String? id]) async =>
      _account(await _send('DELETE', '/v1/account/devices${id == null ? '' : '/$id'}'));

  @override
  Future<void> logout() async {
    try {
      if (prefs.token != null) await _send('POST', '/v1/auth/logout');
    } on AiApiException {
      // 서버에 못 닿아도 이 기기는 로그아웃한다 (남은 기기 줄은 아무것도 못 함 — 토큰 원문이 사라짐).
    } finally {
      await prefs.clear();
    }
  }

  @override
  Future<void> deleteAccount() async {
    await _send('DELETE', '/v1/me');
    await prefs.clear();
  }

  static AiMe _me(Uint8List res) =>
      AiMe.fromJson(jsonDecode(utf8.decode(res)) as Map<String, Object?>);

  @override
  Future<AiJob> create(AiJobRequest req) async {
    final boundary = 'bc${newClientKey()}';
    final b = BytesBuilder(copy: false);
    void field(String name, String value) {
      b
        ..add(utf8.encode('--$boundary\r\nContent-Disposition: form-data; name="$name"\r\n\r\n'))
        ..add(utf8.encode(value))
        ..add(utf8.encode('\r\n'));
    }

    field('template', req.template);
    field('variants', '${req.variants}');
    field('client_key', req.clientKey);
    if (req.consentOther) field('consent_other', 'true');
    if (req.answer) field('answer', 'true');
    if (req.context.isNotEmpty) field('context', req.context.join(','));
    if (req.memory.isNotEmpty) field('memory', req.memory.join('\n'));
    if (req.prompt case final p? when p.trim().isNotEmpty) field('prompt', p.trim());
    for (var i = 0; i < req.images.length; i++) {
      b
        ..add(
          utf8.encode(
            '--$boundary\r\nContent-Disposition: form-data; name="image"; filename="photo_$i.png"\r\n'
            'Content-Type: image/png\r\n\r\n',
          ),
        )
        ..add(req.images[i])
        ..add(utf8.encode('\r\n'));
    }
    if (req.mask case final m?) {
      b
        ..add(
          utf8.encode(
            '--$boundary\r\nContent-Disposition: form-data; name="mask"; filename="mask.png"\r\n'
            'Content-Type: image/png\r\n\r\n',
          ),
        )
        ..add(m)
        ..add(utf8.encode('\r\n'));
    }
    b.add(utf8.encode('--$boundary--\r\n'));
    final res = await _send(
      'POST',
      '/v1/ai/jobs',
      body: b.takeBytes(),
      contentType: 'multipart/form-data; boundary=$boundary',
    );
    return AiJob.fromJson(jsonDecode(utf8.decode(res)) as Map<String, Object?>);
  }

  @override
  Future<AiJob> job(String id) async => AiJob.fromJson(
    jsonDecode(utf8.decode(await _send('GET', '/v1/ai/jobs/$id'))) as Map<String, Object?>,
  );

  @override
  Future<AiJob> cancel(String id) async => AiJob.fromJson(
    jsonDecode(utf8.decode(await _send('POST', '/v1/ai/jobs/$id/cancel'))) as Map<String, Object?>,
  );

  @override
  Future<Uint8List> result(String id, int n) => _send('GET', '/v1/ai/jobs/$id/results/$n');

  @override
  Future<void> report(String id, int n, {required String reason, String? note}) => _send(
    'POST',
    '/v1/ai/jobs/$id/results/$n/report',
    body: utf8.encode(jsonEncode({'reason': reason, 'note': ?note})),
    contentType: 'application/json',
  );

  @override
  Future<List<AiReportEntry>> myReports() async {
    final j = jsonDecode(utf8.decode(await _send('GET', '/v1/ai/reports'))) as Map<String, Object?>;
    return [
      for (final e in j['items']! as List<Object?>)
        AiReportEntry.fromJson(e! as Map<String, Object?>),
    ];
  }

  @override
  Future<EffectWords> effectFromWords(
    String words, {
    required EffectMix now,
    required bool pro,
    required bool wearsGlasses,
  }) async {
    final j = jsonDecode(
      utf8.decode(
        await _postJson('/v1/ai/effects', {
          'words': words,
          'now': {for (final MapEntry(key: s, value: p) in now.pieces.entries) s.name: p.toJson()},
          'pro': pro,
          'wears_glasses': wearsGlasses,
        }),
      ),
    ) as Map<String, Object?>;
    final mix = EffectMix.fromPieces(j['pieces']);
    return (mix: mix ?? const EffectMix({}), leftOut: mix == null || j['left_out'] == true);
  }

  Future<Uint8List> _send(
    String method,
    String path, {
    List<int>? body,
    String? contentType,
    bool auth = true,
  }) async {
    final HttpClientResponse res;
    final Uint8List data;
    final token = auth ? prefs.token : null;
    if (auth && token == null) throw const AiApiException('unauthorized', 401);
    HttpClientRequest? req;
    try {
      req = await _http.openUrl(method, base.resolve(path)).timeout(timeout);
      if (token != null) req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      if (contentType != null) req.headers.set(HttpHeaders.contentTypeHeader, contentType);
      if (body != null) req.add(body);
      final upload = Duration(seconds: (body?.length ?? 0) ~/ _uploadBytesPerSecond);
      res = await req.close().timeout(timeout + upload);
      // 답을 받다가 멈춰도 끝없이 기다리지 않는다.
      final bytes = await res
          .timeout(timeout)
          .fold<BytesBuilder>(BytesBuilder(copy: false), (b, c) => b..add(c));
      data = bytes.takeBytes();
    } on Object {
      // 기다리기만 멈추면 뒤에서 계속 보내져 우리가 모르는 작업이 생긴다 → 보내기도 멈춘다.
      req?.abort();
      throw const AiApiException('network');
    }
    if (res.statusCode >= 200 && res.statusCode < 300) return data;
    var code = 'server';
    try {
      final j = jsonDecode(utf8.decode(data)) as Map<String, Object?>;
      code = ((j['error'] as Map<String, Object?>?)?['code'] as String?) ?? code;
    } on Object {
      // 서버가 JSON 이 아닌 오류를 돌려줌 (프록시 등).
    }
    // 기기 토큰이 사라졌을 때만 지운다 (다음에 새로 만든다). 비밀번호가 틀린 401(bad_login)은 토큰과 무관하다.
    // 보내는 사이 새 출입증을 받았으면(로그인·다시 등록) 그것은 건드리지 않는다.
    if (res.statusCode == 401 && code == 'unauthorized' && token != null && token == prefs.token) {
      await prefs.clear();
    }
    throw AiApiException(code, res.statusCode);
  }
}

/// 기기 토큰 저장소.
abstract interface class TokenStore {
  String? get token;
  Future<void> save(String token);
  Future<void> clear();
}

/// 비밀 값 몇 개를 두는 곳 (iOS 키체인, Android 키스토어로 암호화한 저장소). 시험은 메모리 가짜.
abstract interface class SecretBox {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class PlatformSecretBox implements SecretBox {
  const new();

  /// 이 기기에서만, 처음 잠금 해제한 뒤부터 읽힌다 (다른 기기·백업으로 옮겨지지 않음).
  static const _storage = FlutterSecureStorage(
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
  );

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) => _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// 서버 출입증(기기 토큰)을 보안 저장소에 둔다 (ADR 0028). 화면은 메모리 사본을 바로 읽는다.
///
/// iOS 키체인은 앱을 지워도 남는다. 다시 깔았을 때 지운 사람의 출입증이 살아나지 않게,
/// 앱과 함께 지워지는 기기 설정에 '설치 표시'가 없으면 출입증부터 지운다.
class SecureTokenStore implements TokenStore {
  new _(this._box, this._token, {this._unread = false});

  static const key = 'device_token.v1';
  static const installedKey = 'device.installed.v1';

  final SecretBox _box;
  String? _token;

  /// 켤 때 저장소를 못 읽었다 (출입증이 있는지 모른다).
  bool _unread;

  /// 보안 저장소가 말을 안 들어도 앱은 켜진다 — 그때는 출입증이 없는 것으로 시작한다.
  static Future<SecureTokenStore> load(SecretBox box, SharedPreferences prefs) async {
    try {
      if (prefs.getBool(installedKey) != true) {
        await box.delete(key);
        await prefs.setBool(installedKey, true);
      }
      return SecureTokenStore._(box, await box.read(key));
    } on Object {
      return SecureTokenStore._(box, null, unread: true);
    }
  }

  @override
  String? get token => _token;

  @override
  Future<void> save(String token) async {
    if (_unread) {
      // 켤 때만 잠깐 못 읽은 것이면 원래 출입증(크레딧이 달린 것)을 새것으로 덮지 않는다.
      final old = await _box.read(key);
      _unread = false;
      if (old != null) {
        _token = old;
        return;
      }
    }
    await _box.write(key, token);
    _token = token;
  }

  @override
  Future<void> clear() async {
    _token = null;
    await _box.delete(key);
  }
}

/// bootstrap 이 보안 저장소를 읽어서 넣는다.
final tokenStoreProvider = Provider<TokenStore>(
  (ref) => throw StateError('bootstrap 에서 TokenStore 를 override 해야 해요'),
);

/// 템플릿 탭 '인기' 칩과 멈춘 템플릿. 서버가 없거나 못 받으면 빈 값 → 칩을 숨기고 다 보여 준다.
final aiTemplateStatsProvider = FutureProvider<TemplateStats>((ref) async {
  final api = ref.watch(aiApiProvider);
  if (api == null) return const TemplateStats();
  try {
    return await api.templateStats();
  } on Exception {
    return const TemplateStats();
  }
});

/// null 이면 AI 템플릿을 보여주지 않는다 (서버 주소가 없는 빌드).
final aiApiProvider = Provider<AiApi?>((ref) {
  if (bcApiUrl.isEmpty) return null;
  return HttpAiApi(Uri.parse(bcApiUrl), ref.watch(tokenStoreProvider));
});
