import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_history.dart';
import 'package:beautychange/features/ai/ai_upload.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// AI 기능 사진 전송 동의 (AI 기능 이용 정책 제1조). 설정에서 언제든 끌 수 있다.
class AiConsent extends Notifier<bool> {
  new() : _key = 'ai.consent.v1';
  new words() : _key = 'ai.words_consent.v1';

  final String _key;

  @override
  bool build() => ref.watch(sharedPreferencesProvider).getBool(_key) ?? false;

  Future<void> set({required bool on}) async {
    state = on;
    await ref.read(sharedPreferencesProvider).setBool(_key, on);
  }
}

final aiConsentProvider = NotifierProvider<AiConsent, bool>(AiConsent.new);

/// 적은 말만 보내는 기능의 동의 (ADR 0068). 사진 동의와 따로 — 말에 동의했다고 사진까지 보내면 안 된다. 사진에 동의했으면 말도 된다.
final aiWordsConsentProvider = NotifierProvider<AiConsent, bool>(AiConsent.words);

/// 템플릿 목록에 보이는 것. 신고가 쌓여 멈춘 것은 뺀다 (ADR 0058).
final aiTemplatesProvider = Provider<List<AiTemplateDef>>((ref) {
  final paused = ref.watch(aiTemplateStatsProvider).value?.paused ?? const {};
  final shown = builtInAiTemplates.where((t) => t.listed && !paused.contains(t.id));
  return [
    // 표지 사진이 있는 것부터 (같은 묶음 안 차례는 그대로).
    ...shown.where((t) => t.cover != null),
    ...shown.where((t) => t.cover == null),
  ];
});

/// AI 탭의 말로 고치기 (말이 꼭 있어야 하는 목록 밖 템플릿). 없으면 null — 입력줄을 숨긴다.
final aiFreeEditProvider = Provider<AiTemplateDef?>(
  (ref) => builtInAiTemplates.where((t) => !t.listed && t.promptRequired).firstOrNull,
);

/// 지우기 (붓으로 칠한 곳만). 없으면 null → AI 탭에 단추가 없다.
final aiEraseProvider = Provider<AiTemplateDef?>(
  (ref) => builtInAiTemplates.where((t) => t.mask).firstOrNull,
);

/// 앱에 돌아오거나 가려졌던 화면이 다시 보이면 새로 읽는다. 탭은 한 번 열면 계속 살아 있어서,
/// 이게 없으면 오프라인으로 켰을 때의 오류나 옛 숫자가 앱을 끌 때까지 남는다.
void refreshOnReturn(Ref ref) {
  var on = true;
  // 화면을 짓는 중에 불릴 수 있어 한 박자 늦춘다.
  void again() => scheduleMicrotask(() {
    if (on) ref.invalidateSelf();
  });
  final life = AppLifecycleListener(onShow: again);
  ref
    ..onResume(again)
    ..onDispose(() {
      on = false;
      life.dispose();
    });
}

/// 남은 크레딧. 기기 토큰이 없으면 먼저 만든다.
final FutureProvider<int> aiCreditsProvider = FutureProvider.autoDispose<int>((ref) async {
  refreshOnReturn(ref);
  final api = ref.watch(aiApiProvider);
  if (api == null) throw const AiApiException('ai_unavailable');
  await api.ensureDevice(birthYear: ref.read(appSettingsProvider).birthYear);
  return await api.credits();
});

/// 만들기 시작·멈추기 (화면과 대화 기록이 같이 쓴다).
class AiJobs {
  const new(this._ref);

  final Ref _ref;

  /// 만들기 한 번: 사진 줄이기 → 서버에 보내기 → 보관함에 '만드는 중' 넣기.
  Future<AiJob> start({
    required AiTemplateDef template,
    required List<String> photoPaths,
    required int variants,
    required String? prompt,
    required bool consentOther,
    required String clientKey,
    List<Uint8List>? prepared,
    Uint8List? mask,
    bool answer = false,
    List<String> context = const [],
    List<String> memory = const [],
  }) async {
    final api = _ref.read(aiApiProvider);
    if (api == null) throw const AiApiException('ai_unavailable');
    await api.ensureDevice(birthYear: _ref.read(appSettingsProvider).birthYear);
    final images = <Uint8List>[...?prepared];
    for (final p in prepared == null ? photoPaths : const <String>[]) {
      try {
        images.add(await prepareForUpload(await File(p).readAsBytes()));
      } on Object {
        throw const AiApiException('unsupported_media');
      }
    }
    final job = await api.create(
      AiJobRequest(
        template: template.id,
        images: images,
        variants: variants,
        prompt: template.customPrompt ? prompt : null,
        consentOther: consentOther,
        clientKey: clientKey,
        mask: mask,
        answer: answer,
        context: context,
        memory: memory,
      ),
    );
    await _ref.read(aiHistoryProvider.notifier).started(job.id, template.id);
    _ref.invalidate(aiCreditsProvider);
    return job;
  }

  /// 멈추기. 멈췄으면 보관함에서도 뺀다. 그 사이 다 됐으면(status done) 그대로 둔다 — 부른 쪽이 결과를 연다.
  Future<AiJob> stop(String jobId) async {
    final api = _ref.read(aiApiProvider);
    if (api == null) throw const AiApiException('ai_unavailable');
    final job = await api.cancel(jobId);
    if (job.status == 'failed') await _ref.read(aiHistoryProvider.notifier).remove(jobId);
    _ref.invalidate(aiCreditsProvider);
    return job;
  }

  /// 서버에 묻고, 끝났으면 결과를 받아 보관함에 넣는다. 아직 안 끝났으면 null.
  /// 못 만들었으면 크레딧을 돌려받았으니 남은 크레딧도 새로 읽는다.
  ///
  /// [seen] 은 서버 답을 본 직후 불린다. 그 사이 멈췄으면 false 를 돌려줘 아무것도 적지 않게 한다.
  Future<AiHistoryEntry?> collect(String jobId, {bool Function(AiJob job)? seen}) async {
    final api = _ref.read(aiApiProvider);
    if (api == null) throw const AiApiException('ai_unavailable');
    final history = _ref.read(aiHistoryProvider.notifier);
    final AiJob job;
    try {
      // 로그아웃해서 출입증이 없으면 새로 받는다 (그러면 아래에서 '못 찾음'이 된다).
      await api.ensureDevice(birthYear: _ref.read(appSettingsProvider).birthYear);
      job = await api.job(jobId);
    } on AiApiException catch (e) {
      if (e.code != 'not_found') rethrow;
      return await history.markMissing(jobId);
    }
    if (seen != null && !seen(job)) return null;
    if (!job.finished) return null;
    if (job.status == 'failed') {
      final e = await history.markStatus(jobId, job.error == 'blocked' ? 'blocked' : 'failed');
      _ref.invalidate(aiCreditsProvider);
      return e;
    }
    if (job.expired) return await history.markStatus(jobId, 'expired');
    if (job.results == 0) {
      // 소담이 그림 없이 말로만 답했다 (ADR 0075): 보관함에 남길 사진이 없고, 크레딧은 돌려받았다.
      await history.remove(jobId);
      _ref.invalidate(aiCreditsProvider);
      return AiHistoryEntry(
        jobId: jobId,
        template: job.template,
        createdAt: DateTime.now(),
        status: 'done',
      );
    }
    final images = [for (var i = 0; i < job.results; i++) await api.result(jobId, i)];
    return await history.finished(jobId, images);
  }
}

final aiJobsProvider = Provider<AiJobs>(AiJobs.new);

/// 화면에서 만들기 한 번.
Future<AiJob> startAiJob(
  WidgetRef ref, {
  required AiTemplateDef template,
  required List<String> photoPaths,
  required int variants,
  required String? prompt,
  required bool consentOther,
  required String clientKey,

  /// 이미 줄여 둔 PNG (붓 화면처럼 사진 크기를 미리 알아야 할 때). 있으면 사진 경로는 안 읽는다.
  List<Uint8List>? prepared,
  Uint8List? mask,
}) => ref
    .read(aiJobsProvider)
    .start(
      template: template,
      photoPaths: photoPaths,
      variants: variants,
      prompt: prompt,
      consentOther: consentOther,
      clientKey: clientKey,
      prepared: prepared,
      mask: mask,
    );

/// 서버 오류 코드 → 화면 문구 고르기용 종류.
enum AiProblem {
  network,
  credits,
  minor,
  unavailable,
  photo,
  consent,
  prompt,
  mask,
  paused,

  /// 지금 계정으로는 서버에서 못 찾는 작업.
  missing,

  /// 보관 시간이 지나 서버에서 지운 작업.
  expired,

  /// 소담 하루 횟수를 다 썼다.
  dailyLimit,
  other,
}

AiProblem aiProblemOf(Object e) => switch (e) {
  AiApiException(code: 'network') => AiProblem.network,
  AiApiException(code: 'insufficient_credits') => AiProblem.credits,
  AiApiException(code: 'minor_restricted') => AiProblem.minor,
  AiApiException(code: 'ai_unavailable') => AiProblem.unavailable,
  AiApiException(
    code: 'unsupported_media' || 'too_large' || 'missing_image' || 'too_many_images',
  ) =>
    AiProblem.photo,
  AiApiException(code: 'template_paused') => AiProblem.paused,
  AiApiException(code: 'not_found') => AiProblem.missing,
  AiApiException(code: 'daily_limit') => AiProblem.dailyLimit,
  AiApiException(code: 'consent_required') => AiProblem.consent,
  AiApiException(code: 'prompt_required') => AiProblem.prompt,
  AiApiException(code: 'mask_required' || 'bad_mask' || 'mask_not_allowed') => AiProblem.mask,
  _ => AiProblem.other,
};

/// 실패한 AI 작업을 다시 만들 곳. 목록에 있는 템플릿은 그 템플릿 화면, 목록 밖(말로 고치기·지우기)은
/// 그 화면들이 있는 AI 탭 — 템플릿 화면은 지우기 마스크·필수 말을 받지 못해 서버가 막는다. 모르는 id 면 null.
String? aiRetryLocation(String templateId) {
  final t = builtInAiTemplates.where((t) => t.id == templateId).firstOrNull;
  if (t == null) return null;
  return t.listed ? Routes.aiTemplateWith(t.id) : Routes.ai;
}
