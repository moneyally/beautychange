import 'dart:async';

import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_history.dart';
import 'package:beautychange/features/ai/ai_memory.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum AiTurnStatus { sending, making, done, failed, blocked, stopped }

/// 그림을 만든 뒤 답 아래에 한 번 붙이는 장수 알림 (ADR 0076). 한 기간에 한 번씩만.
enum AiWalletNote {
  /// 이번 기간 몫이 원격 설정 `pictures_few_left` 장 남았다.
  fewLeft,

  /// 이번 기간 몫을 다 써서 산 그림에서 쓰기 시작했다.
  switched,
}

/// 대화 한 마디: 내가 보낸 사진(0~여러 장)·말과 소담의 답. 결과 사진은 보관함([aiHistoryProvider])에서 [jobId] 로 찾는다.
@immutable
class AiTurn {
  const new({
    required this.id,
    required this.photos,
    required this.prompt,
    required this.clientKey,
    this.template = '',
    this.status = AiTurnStatus.sending,
    this.jobId,
    this.problem,
    this.refunded = true,
    this.sentAt,
    this.queuedAt,
    this.drawingAt,
    this.endedAt,
    this.notes = const [],
    this.thinking,
    this.reply,
    this.idSpec,
    this.agent = false,
    this.sent,
    this.answer = false,
    this.ask = const [],
    this.askClosed = false,
    this.remember = const [],
    this.forget = const [],
    this.remembered = false,
    this.outOfPictures = false,
    this.walletNote,
  });

  final int id;

  /// 보낸 사진 (보낸 순서 = image 1, image 2 …). 말만 보냈으면 비어 있다.
  final List<String> photos;
  final String prompt;

  /// 서버가 같은 요청을 두 번 만들지 않게 하는 열쇠.
  final String clientKey;

  /// 보낸 템플릿 id (다시 만들 때 같은 곳으로 — 템플릿에서 온 것을 소담에게 보내지 않게).
  final String template;
  final AiTurnStatus status;
  final String? jobId;

  /// 보내지도 못했을 때의 까닭 (네트워크·크레딧 등).
  final AiProblem? problem;

  /// 멈췄을 때 크레딧을 돌려받았는지.
  final bool refunded;

  /// 단계 시각 (ADR 0075 '진행 줄'): 보냄 → 서버가 받음(차례 기다림) → 그리기 시작 → 끝.
  /// 모두 이 기기 시계. 화면은 이것으로만 단계를 그린다 (지어낸 단계 없음).
  final DateTime? sentAt;
  final DateTime? queuedAt;
  final DateTime? drawingAt;
  final DateTime? endedAt;

  /// 서버(소담)가 쓴 '지금 하는 일' 한 줄들 ([AiJob.notes]).
  final List<String> notes;

  /// 소담의 생각 요약 ([AiJob.thinking]).
  final String? thinking;

  /// 소담이 쓴 답 ([AiJob.reply], 마크다운).
  final String? reply;

  /// 증명사진에서 온 마디: 다 되면 그 규격으로 맞추기 단추를 보인다.
  final String? idSpec;

  /// 소담(에이전트)이 받은 마디: 그릴지 말로 답할지 소담이 정한다 (템플릿·지우기는 늘 그린다).
  final bool agent;

  /// 서버에 보낸 말이 화면 말([prompt])과 다를 때 (카드 답: 화면엔 고른 것만, 서버엔 앞 말 + 질문·답).
  final String? sent;

  /// 서버에 실제로 보낸 말.
  String get words => sent ?? prompt;

  /// 소담 카드에 답한 마디 (서버가 이 차례엔 다시 묻지 않는다).
  final bool answer;

  /// 소담이 되묻는 카드 ([AiJob.ask]). 비어 있으면 묻지 않았다.
  final List<AiAsk> ask;

  /// 카드를 닫았거나 답했는지.
  final bool askClosed;

  /// 소담이 이번 말에서 뽑은 취향 ([AiJob.remember]) · 잊어 달라고 한 앞 기억.
  final List<AiRemember> remember;
  final List<String> forget;

  /// 폰에 적었는지 (기억이 켜져 있었거나, 꺼져 있었는데 '기억하기'를 눌렀다).
  final bool remembered;

  /// 그림이 다 떨어져서 말로만 도왔다 ([AiJob.outOfPictures]).
  final bool outOfPictures;

  /// 답 아래 장수 알림 한 줄 (없으면 null).
  final AiWalletNote? walletNote;

  bool get active => status == AiTurnStatus.sending || status == AiTurnStatus.making;

  AiTurn copyWith({
    AiTurnStatus? status,
    String? jobId,
    AiProblem? problem,
    bool? refunded,
    DateTime? queuedAt,
    DateTime? drawingAt,
    DateTime? endedAt,
    List<String>? notes,
    String? thinking,
    String? reply,
    List<AiAsk>? ask,
    bool? askClosed,
    List<AiRemember>? remember,
    List<String>? forget,
    bool? remembered,
    bool? outOfPictures,
    AiWalletNote? walletNote,
  }) => AiTurn(
    id: id,
    photos: photos,
    prompt: prompt,
    clientKey: clientKey,
    template: template,
    status: status ?? this.status,
    jobId: jobId ?? this.jobId,
    problem: problem ?? this.problem,
    refunded: refunded ?? this.refunded,
    sentAt: sentAt,
    queuedAt: queuedAt ?? this.queuedAt,
    drawingAt: drawingAt ?? this.drawingAt,
    endedAt: endedAt ?? this.endedAt,
    notes: notes ?? this.notes,
    thinking: thinking ?? this.thinking,
    reply: reply ?? this.reply,
    idSpec: idSpec,
    agent: agent,
    sent: sent,
    answer: answer,
    ask: ask ?? this.ask,
    askClosed: askClosed ?? this.askClosed,
    remember: remember ?? this.remember,
    forget: forget ?? this.forget,
    remembered: remembered ?? this.remembered,
    outOfPictures: outOfPictures ?? this.outOfPictures,
    walletNote: walletNote ?? this.walletNote,
  );
}

/// AI 탭의 대화 (오너 2026-12-25). 탭을 옮겨 다녀도 이어서 만들고, 앱을 끄면 비워진다 — 만든 사진은 보관함에 남는다.
/// 한 번에 하나만 만든다: 만드는 동안 [send] 는 받지 않고, [stop] 으로 멈춘다.
class AiThread extends Notifier<List<AiTurn>> {
  static const poll = Duration(seconds: 2);

  /// 마디마다 따로 묻는다 — 멈추기 답이 늦게 와도 그 뒤에 보낸 마디를 건드리지 않게.
  final _timers = <int, Timer>{};
  int _next = 0;
  final _checking = <int>{};
  final _clock = Stopwatch();

  @override
  List<AiTurn> build() {
    ref.onDispose(_stopTimers);
    return const [];
  }

  void _stopTimers() {
    for (final t in _timers.values) {
      t.cancel();
    }
    _timers.clear();
  }

  void _poll(int id, String jobId, String template) {
    _timers.remove(id)?.cancel();
    _timers[id] = Timer.periodic(poll, (_) => unawaited(_check(id, jobId, template)));
  }

  /// 같은 사진·같은 말을 보내다 끊겼으면 그때 열쇠를 다시 쓴다: 서버에는 닿았을 수 있어서,
  /// 새 열쇠로 보내면 크레딧이 두 번 나간다.
  String _keyFor(List<String> photos, String prompt) {
    final last = state.where((t) => listEquals(t.photos, photos) && t.words == prompt).lastOrNull;
    return last != null && last.jobId == null && last.problem != null
        ? last.clientKey
        : newClientKey();
  }

  AiTurn? get active => state.where((t) => t.active).firstOrNull;

  void _set(int id, AiTurn Function(AiTurn) f) => state = [
    for (final t in state)
      if (t.id == id) f(t) else t,
  ];

  AiTurn? _find(int id) => state.where((t) => t.id == id).firstOrNull;

  /// 서버 답에서 옮겨 적는다: 시작한 때, 소담이 쓴 한 줄들·생각·답 (흘러오는 중이면 쓰던 데까지).
  void _seen(int id, AiJob job) {
    final t = _find(id);
    if (t == null) return;
    final drawing = job.status != 'queued' && t.drawingAt == null;
    final notes = !listEquals(job.notes, t.notes);
    final thinking = job.thinking != null && job.thinking != t.thinking;
    final reply = job.reply != null && job.reply != t.reply;
    final ask = !listEquals(job.ask, t.ask);
    final remember = !listEquals(job.remember, t.remember) || !listEquals(job.forget, t.forget);
    final out = job.outOfPictures && !t.outOfPictures;
    if (!drawing && !notes && !thinking && !reply && !ask && !remember && !out) return;
    _set(
      id,
      (t) => t.copyWith(
        drawingAt: drawing ? DateTime.now() : null,
        notes: notes ? job.notes : null,
        thinking: thinking ? job.thinking : null,
        reply: reply ? job.reply : null,
        ask: ask ? job.ask : null,
        remember: remember ? job.remember : null,
        forget: remember ? job.forget : null,
        outOfPictures: out ? true : null,
      ),
    );
  }

  /// 다 된 마디의 취향을 폰에 적는다 (기억이 켜져 있을 때만 — 꺼져 있으면 화면이 '기억해 둘까요?'를 묻는다).
  Future<void> _keep(int id) async {
    final t = _find(id);
    if (t == null || t.remembered || (t.remember.isEmpty && t.forget.isEmpty)) return;
    if (!ref.read(aiMemoryProvider).on) return;
    await ref.read(aiMemoryProvider.notifier).apply(t.remember, t.forget);
    if (ref.mounted) _set(id, (t) => t.copyWith(remembered: true));
  }

  /// 그림을 만든 뒤 남은 장수를 보고, 이번 기간에 처음이면 답 아래에 한 줄 (ADR 0076).
  /// 몇 장 남았는지는 알약이 늘 보여 주므로, 넘어가는 때만 한 번씩 알린다. 못 읽으면 조용히 넘어간다.
  Future<void> _walletNote(int id) async {
    final api = ref.read(aiApiProvider);
    if (api == null) return;
    final AiWallet w;
    try {
      w = (await api.me()).wallet;
    } on AiApiException {
      return;
    }
    if (!ref.mounted || !w.hasPeriod) return;
    final note = switch (w) {
      _ when w.periodLeft == ref.read(remoteConfigProvider).picturesFewLeft => AiWalletNote.fewLeft,
      _ when w.periodLeft == 0 && w.bought > 0 => AiWalletNote.switched,
      _ => null,
    };
    if (note == null) return;
    // 한 기간에 한 번: 그 기간이 끝나는 때를 적어 둔다.
    final prefs = ref.read(sharedPreferencesProvider);
    final key = 'ai.walletNote.${note.name}';
    final period = w.periodEndsAt?.toUtc().toIso8601String() ?? '';
    if (prefs.getString(key) == period) return;
    await prefs.setString(key, period);
    if (ref.mounted) _set(id, (t) => t.copyWith(walletNote: note));
  }

  /// '기억하기'를 눌렀다 (켜기 동의는 화면이 먼저 받았다).
  Future<void> rememberNow(int id) => _keep(id);

  /// 소담 카드를 닫는다 (건너뛰기·✕·답 보냄). 다시 열 수 있게 질문은 남긴다.
  void closeAsk(int id, {bool closed = true}) => _set(id, (t) => t.copyWith(askClosed: closed));

  /// 소담에게 보내기. [consentOther] = 사진 두 장부터 (다른 사람이 나올 수 있어) 동의를 받았는지.
  /// 카드 답이면 [answer] 를 켜고 [shown] (말풍선에 보일 고른 것)을 따로 준다 — [prompt] 는 서버에 가는 말.
  Future<void> send({
    required AiTemplateDef template,
    required List<String> photos,
    required String prompt,
    bool consentOther = false,
    String? shown,
    bool answer = false,
  }) async {
    if (active != null) return;
    final id = _next++;
    final key = _keyFor(photos, prompt);
    // 앞 대화 작업 id 전부 (몇 개를 볼지·얼마나 오래된 것까지 볼지는 서버가 정한다). 이번 차례는 아직 id 가 없다.
    final context = [for (final t in state) ?t.jobId];
    final memory = ref.read(aiMemoryProvider).sendable;
    state = [
      ...state,
      AiTurn(
        id: id,
        photos: photos,
        prompt: shown ?? prompt,
        sent: shown == null ? null : prompt,
        answer: answer,
        clientKey: key,
        template: template.id,
        sentAt: DateTime.now(),
        agent: template.agent,
      ),
    ];
    _clock
      ..reset()
      ..start();
    ref.read(analyticsProvider).aiJobStart(typeValue: template.id);
    final jobs = ref.read(aiJobsProvider);
    try {
      final job = await jobs.start(
        template: template,
        photoPaths: photos,
        variants: 1,
        prompt: prompt,
        consentOther: consentOther,
        clientKey: key,
        answer: answer,
        context: context,
        memory: memory,
      );
      if (memory.isNotEmpty) unawaited(ref.read(aiMemoryProvider.notifier).used());
      if (!ref.mounted) return;
      // 보내는 사이에 멈췄다 → 서버에서도 멈춘다.
      final now = _find(id);
      // 대화를 비웠으면 그대로 만들게 둔다 (보관함에서 받는다).
      if (now == null) return;
      if (now.status != AiTurnStatus.sending) {
        await _cancel(id, job.id);
        return;
      }
      _set(
        id,
        (t) => t.copyWith(status: AiTurnStatus.making, jobId: job.id, queuedAt: DateTime.now()),
      );
      _poll(id, job.id, template.id);
      await _check(id, job.id, template.id);
    } on Object catch (e) {
      if (!ref.mounted) return;
      // 보내는 사이에 멈췄으면 멈춘 모습 그대로, 까닭만 남긴다 (다시 보낼 때 같은 열쇠를 쓰게).
      final stopped = _find(id)?.status == AiTurnStatus.stopped;
      _set(
        id,
        (t) => t.copyWith(
          status: stopped ? null : AiTurnStatus.failed,
          problem: aiProblemOf(e),
          endedAt: DateTime.now(),
        ),
      );
    }
  }

  /// 다른 화면(템플릿·지우기)에서 이미 서버에 보낸 작업을 대화로 받아 이어서 그린다
  /// (오너 2026-12-27 '따로 화면 말고 채팅창에서 바로'). 결과는 대화 칸에서 저장·공유한다.
  /// 보관함에서 '만드는 중'을 눌렀을 때도 이것으로 대화에 붙인다 (사진을 모르면 [photos] 는 비운다).
  void adopt({
    required String jobId,
    required String template,
    required List<String> photos,
    required String prompt,
    required DateTime sentAt,
    String? idSpec,
  }) {
    if (state.any((t) => t.jobId == jobId)) return;
    final id = _next++;
    _clock
      ..reset()
      ..start();
    state = [
      ...state,
      AiTurn(
        id: id,
        photos: photos,
        prompt: prompt,
        clientKey: newClientKey(),
        template: template,
        idSpec: idSpec,
        status: AiTurnStatus.making,
        jobId: jobId,
        sentAt: sentAt,
        queuedAt: DateTime.now(),
      ),
    ];
    _poll(id, jobId, template);
    unawaited(_check(id, jobId, template));
  }

  Future<void> _check(int id, String jobId, String template) async {
    if (_find(id)?.status != AiTurnStatus.making || !_checking.add(id)) return;
    try {
      final entry = await ref
          .read(aiJobsProvider)
          .collect(
            jobId,
            seen: (job) {
              if (!ref.mounted || _find(id)?.status != AiTurnStatus.making) return false;
              _seen(id, job);
              return true;
            },
          );
      if (!ref.mounted || entry == null || _find(id)?.status != AiTurnStatus.making) return;
      _timers.remove(id)?.cancel();
      final ms = _clock.elapsedMilliseconds;
      final analytics = ref.read(analyticsProvider);
      final status = switch (entry.status) {
        'done' => AiTurnStatus.done,
        'blocked' => AiTurnStatus.blocked,
        _ => AiTurnStatus.failed,
      };
      if (status == AiTurnStatus.done) {
        analytics.aiJobSuccess(typeValue: template, latencyMs: ms);
      } else {
        analytics.aiJobFail(
          typeValue: template,
          latencyMs: ms,
          reason: status == AiTurnStatus.blocked ? EvReason.safety : EvReason.server,
        );
      }
      final problem = switch (entry.status) {
        'missing' => AiProblem.missing,
        'expired' => AiProblem.expired,
        _ => null,
      };
      _set(id, (t) => t.copyWith(status: status, problem: problem, endedAt: DateTime.now()));
      if (status == AiTurnStatus.done) await _keep(id);
      if (status == AiTurnStatus.done && entry.paths.isNotEmpty) await _walletNote(id);
    } on AiApiException {
      // 잠깐 끊김은 다음 차례에 다시 묻는다.
    } finally {
      _checking.remove(id);
    }
  }

  /// 멈추기. 누르는 순간 화면은 멈추고, 서버 멈추기는 뒤에서. 닿지 않으면 다시 만드는 중으로 되돌리고 false.
  Future<bool> stop() async {
    final turn = active;
    if (turn == null) return true;
    _set(turn.id, (t) => t.copyWith(status: AiTurnStatus.stopped, endedAt: DateTime.now()));
    final job = turn.jobId;
    // 아직 보내는 중이면 send 가 답을 받는 즉시 멈춘다.
    return job == null || await _cancel(turn.id, job);
  }

  Future<bool> _cancel(int id, String jobId) async {
    try {
      final job = await ref.read(aiJobsProvider).stop(jobId);
      if (!ref.mounted) return true;
      if (job.status == 'done') {
        // 멈추기 직전에 다 됐다 → 만든 사진을 버리지 않고 보여 준다.
        _set(id, (t) => t.copyWith(status: AiTurnStatus.making, jobId: jobId));
        await _check(id, jobId, job.template);
      } else {
        _timers.remove(id)?.cancel();
        _set(id, (t) => t.copyWith(jobId: jobId, refunded: job.refunded));
      }
      return true;
    } on AiApiException {
      if (!ref.mounted) return false;
      _set(id, (t) => t.copyWith(status: AiTurnStatus.making, jobId: jobId));
      _resume(id, jobId);
      return false;
    }
  }

  void _resume(int id, String jobId) {
    final template = ref
        .read(aiHistoryProvider)
        .where((e) => e.jobId == jobId)
        .firstOrNull
        ?.template;
    _poll(id, jobId, template ?? '');
  }

  /// 처음부터. 만드는 중이면 그 사진은 보관함에서 이어서 받는다.
  void clear() {
    _stopTimers();
    state = const [];
  }
}

final aiThreadProvider = NotifierProvider<AiThread, List<AiTurn>>(AiThread.new);

/// 한 마디의 결과 사진들 (말로만 답했거나 신고해서 숨겼으면 비어 있다).
List<String> aiTurnResults(AiTurn turn, List<AiHistoryEntry> history) =>
    turn.status != AiTurnStatus.done
    ? const []
    : history.where((e) => e.jobId == turn.jobId).firstOrNull?.paths ?? const [];
