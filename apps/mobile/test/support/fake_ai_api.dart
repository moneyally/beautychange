import 'dart:typed_data';

import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_memory.dart';
import 'package:beautychange/features/samples/sample.dart';
import 'package:edit_core/edit_core.dart';

/// 서버 없이 정해진 대답만 하는 AI.
class FakeAiApi implements AiApi {
  new({this.status = 'running', this.error, this.results = 0, this.balance = 10});

  String status;
  String? error;
  int results;
  int balance;
  int jobCalls = 0;
  final List<AiJobRequest> created = [];

  /// 소담(에이전트)이 쓴 것 (ADR 0075): '지금 하는 일' 한 줄들, 생각 요약, 답.
  List<String> notes = const [];
  String? thinking;
  String? reply;

  /// 소담이 되묻는 카드.
  List<AiAsk> ask = const [];

  /// 소담이 이번 말에서 뽑은 취향 · 잊어 달라고 한 것.
  List<AiRemember> remember = const [];
  List<String> forget = const [];

  /// 그림이 다 떨어져서 말로만 도왔다 (ADR 0076).
  bool outOfPictures = false;

  /// 남은 그림 나눠 보기 (없으면 전부 산 그림).
  AiWallet? wallet;

  /// [me] 를 부른 횟수.
  int meCalls = 0;

  AiJob _job(String id) => AiJob(
    id: id,
    template: created.lastOrNull?.template ?? 'studio_profile',
    status: status,
    variants: 1,
    credits: 1,
    results: results,
    error: error,
    expired: false,
    notes: notes,
    thinking: thinking,
    reply: reply,
    ask: ask,
    remember: remember,
    forget: forget,
    refunded: status == 'done' && results == 0,
    outOfPictures: outOfPictures,
  );

  @override
  Future<void> ensureDevice({int? birthYear}) async {}

  /// 말로 만들기: 받은 말과 지금 만들던 것, 돌려줄 답 (없으면 오류).
  final List<(String, EffectMix, bool pro, bool glasses)> words = [];
  Object wordsAnswer = (mix: const EffectMix({}), leftOut: true);

  @override
  Future<EffectWords> effectFromWords(
    String words, {
    required EffectMix now,
    required bool pro,
    required bool wearsGlasses,
  }) async {
    this.words.add((words, now, pro, wearsGlasses));
    if (wordsAnswer case final EffectWords a) return a;
    throw wordsAnswer as AiApiException;
  }

  @override
  Future<int> credits() async => balance;

  /// 서버가 정한 사용자 id. 결제 사용자 묶기 시험용.
  String user = 'u-1';

  /// true 면 사용자 id 를 못 받는다 (오프라인 흉내).
  bool userIdFails = false;

  @override
  Future<String> userId() async {
    if (userIdFails) throw const AiApiException('network');
    return user;
  }

  /// 로그인 상태 ('apple'·'google'·'kakao'·'password'·null). 로그인하면 [user] 가 [accountUser] 로 바뀐다 (계정에 붙음).
  String? provider;
  String accountUser = 'acct-1';

  /// 받은 로그인 (방식, 자격 증명). [loginError] 가 있으면 그 오류로 실패.
  final List<(String, String)> logins = [];
  AiApiException? loginError;
  int logouts = 0;
  int deletes = 0;
  AiApiException? deleteError;

  @override
  Future<AiMe> me() async {
    meCalls++;
    return AiMe(userId: user, credits: balance, provider: provider, wallet: wallet);
  }

  Future<AiMe> _login(String how, String credential) async {
    logins.add((how, credential));
    if (loginError case final e?) throw e;
    provider = how;
    user = accountUser;
    return await me();
  }

  @override
  Future<AiMe> loginGoogle(String idToken) => _login('google', idToken);

  @override
  Future<AiMe> loginApple(String authorizationCode) => _login('apple', authorizationCode);

  @override
  Future<AiMe> loginKakao(String idToken) => _login('kakao', idToken);

  /// 서버가 비밀번호 찾기 메일을 켰는지.
  bool passwordReset = true;

  @override
  Future<AuthOptions> authOptions() async => AuthOptions(passwordReset: passwordReset);

  /// 템플릿별 인기 수 (서버 흉내).
  Map<String, int> popular = {};
  Set<String> paused = {};

  @override
  Future<TemplateStats> templateStats() async => TemplateStats(popular: popular, paused: paused);

  /// 로그인 방법과 기기 (서버 흉내). 안 넣으면 지금 [provider] 하나와 이 기기 하나.
  List<AccountLogin>? accountLogins;
  List<AccountDevice> accountDevices = [
    (id: 'd-1', platform: 'ios', lastSeen: DateTime.utc(2026, 12, 25), current: true),
  ];
  AiApiException? manageError;
  final List<(String, String)> passwordChanges = [];

  List<AccountLogin> get _logins => accountLogins ??= [
    (provider: provider!, email: provider == 'password' ? 'so***@naver.com' : null),
  ];

  @override
  Future<AccountInfo> account() async {
    if (manageError case final e?) throw e;
    if (provider == null) throw const AiApiException('not_signed_in', 403);
    return AccountInfo(logins: [..._logins], devices: [...accountDevices]);
  }

  @override
  Future<AccountInfo> addLogin(String provider, String credential) async {
    logins.add(('+$provider', credential));
    if (manageError case final e?) throw e;
    _logins.add((provider: provider, email: null));
    return await account();
  }

  @override
  Future<AccountInfo> removeLogin(String provider) async {
    if (_logins.length < 2) throw const AiApiException('last_login', 409);
    _logins.removeWhere((l) => l.provider == provider);
    if (this.provider == provider) this.provider = _logins.first.provider;
    return await account();
  }

  @override
  Future<AccountInfo> removeDevice([String? id]) async {
    accountDevices = [
      for (final d in accountDevices)
        if (d.current || (id != null && d.id != id)) d,
    ];
    return await account();
  }

  @override
  Future<void> passwordChange({required String current, required String next}) async {
    passwordChanges.add((current, next));
    if (manageError case final e?) throw e;
  }

  /// 서버 원격 설정 (운영자가 바꾼 값). null 이면 받기 실패.
  Map<String, Object?>? config = {};
  int configFetches = 0;

  /// 서버 견본: 목록과 그 파일들 (없으면 서버에 못 닿은 것).
  List<Sample>? serverSamples;
  final Map<String, Uint8List> sampleFiles = {};
  final List<String> sampleFetches = [];

  @override
  Future<List<Sample>> samples() async => serverSamples ?? (throw const AiApiException('network'));

  @override
  Future<Uint8List> sampleImage(String sha256) async {
    sampleFetches.add(sha256);
    return sampleFiles[sha256] ?? (throw const AiApiException('not_found', 404));
  }

  /// 서버 필터 목록과 색표들 (목록이 없으면 서버에 못 닿은 것).
  Object? serverFilters;
  final Map<String, Uint8List> lutFiles = {};
  final List<String> lutFetches = [];

  @override
  Future<Object?> filters() async => serverFilters ?? (throw const AiApiException('network'));

  @override
  Future<Uint8List> filterLut(String sha256) async {
    lutFetches.add(sha256);
    return lutFiles[sha256] ?? (throw const AiApiException('not_found', 404));
  }

  /// 받은 이용 통계 묶음.
  final List<(String, List<Map<String, Object>>)> sentEvents = [];

  @override
  Future<void> sendEvents(String session, List<Map<String, Object>> events) async =>
      sentEvents.add((session, events));

  @override
  Future<Map<String, Object?>> remoteConfig() async {
    configFetches++;
    final c = config;
    if (c == null) throw const AiApiException('network');
    return c;
  }

  /// 가입한 이메일 → 비밀번호 (서버 흉내). 보낸 찾기 번호는 [resetCodes].
  final Map<String, String> passwords = {};
  final Map<String, String> resetCodes = {};
  final List<String> resetStarts = [];

  /// 가입 요청이 서버까지 온 횟수 (앱이 먼저 막았는지 보려고).
  int signupCalls = 0;

  @override
  Future<AiMe> passwordSignup({
    required String email,
    required String password,
    int? birthYear,
  }) async {
    signupCalls++;
    final e = email.trim().toLowerCase();
    if (loginError case final err?) throw err;
    if (passwords.containsKey(e)) throw const AiApiException('email_taken', 409);
    if (password.length < 8) throw const AiApiException('password_too_short', 400);
    passwords[e] = password;
    return await _login('password', e);
  }

  @override
  Future<AiMe> passwordLogin({required String email, required String password}) async {
    final e = email.trim().toLowerCase();
    if (passwords[e] != password) throw const AiApiException('bad_login', 401);
    return await _login('password', e);
  }

  @override
  Future<void> passwordResetStart(String email) async {
    final e = email.trim().toLowerCase();
    resetStarts.add(e);
    if (passwords.containsKey(e)) resetCodes[e] = '123456';
  }

  @override
  Future<AiMe> passwordResetFinish({
    required String email,
    required String code,
    required String newPassword,
  }) async {
    final e = email.trim().toLowerCase();
    if (resetCodes[e] != code) throw const AiApiException('bad_code', 400);
    resetCodes.remove(e);
    passwords[e] = newPassword;
    return await _login('password', e);
  }

  @override
  Future<void> logout() async {
    logouts++;
    provider = null;
    user = 'u-new';
  }

  @override
  Future<void> deleteAccount() async {
    if (deleteError case final e?) throw e;
    deletes++;
    provider = null;
    balance = 0;
    user = 'u-new';
  }

  @override
  Future<AiJob> create(AiJobRequest req) async {
    created.add(req);
    return _job('job-1');
  }

  /// 멈춘 작업 id. [cancelError] 가 있으면 그 오류로 실패, [refunds] = 크레딧을 돌려주는지.
  final List<String> canceled = [];
  AiApiException? cancelError;
  bool refunds = true;

  @override
  Future<AiJob> cancel(String id) async {
    if (cancelError case final e?) throw e;
    if (status != 'done') {
      canceled.add(id);
      status = 'failed';
      error = 'canceled';
    }
    return AiJob(
      id: id,
      template: created.lastOrNull?.template ?? 'studio_profile',
      status: status,
      variants: 1,
      credits: 1,
      results: results,
      error: error,
      expired: false,
      refunded: status == 'failed' && refunds,
    );
  }

  @override
  Future<AiJob> job(String id) async {
    jobCalls++;
    return _job(id);
  }

  @override
  Future<Uint8List> result(String id, int n) async => Uint8List(0);

  /// 받은 신고 (작업, 장 번호, 이유, 메모).
  final List<(String, int, String, String?)> reports = [];

  /// 다음 신고를 이 오류로 실패시킨다.
  AiApiException? reportError;

  @override
  Future<void> report(String id, int n, {required String reason, String? note}) async {
    if (reportError case final e?) throw e;
    reports.add((id, n, reason, note));
  }

  /// 내 신고 내역 (서버가 돌려줄 목록). [myReportsError] 가 있으면 그 오류로 실패.
  List<AiReportEntry> mine = [];
  AiApiException? myReportsError;

  @override
  Future<List<AiReportEntry>> myReports() async {
    if (myReportsError case final e?) throw e;
    return mine;
  }
}
