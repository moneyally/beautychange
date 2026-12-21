import 'dart:io';
import 'dart:typed_data';

import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_history.dart';
import 'package:beautychange/features/ai/ai_upload.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// AI 기능 사진 전송 동의 (AI 기능 이용 정책 제1조). 설정에서 언제든 끌 수 있다.
class AiConsent extends Notifier<bool> {
  static const _key = 'ai.consent.v1';

  @override
  bool build() => ref.watch(sharedPreferencesProvider).getBool(_key) ?? false;

  Future<void> set({required bool on}) async {
    state = on;
    await ref.read(sharedPreferencesProvider).setBool(_key, on);
  }
}

final aiConsentProvider = NotifierProvider<AiConsent, bool>(AiConsent.new);

/// 이 사용자에게 쓸 수 있는 템플릿 전부 (목록에 안 보이는 말로 고치기 포함).
/// 만 14세 미만에게는 옷을 바꾸거나 자유롭게 고치는 템플릿을 숨긴다 (서버도 막는다).
final aiUsableTemplatesProvider = Provider<List<AiTemplateDef>>((ref) {
  final minor =
      ref.watch(appSettingsProvider.select((s) => s.ageBand(DateTime.now()))) == AgeBand.under14;
  return [
    for (final t in builtInAiTemplates)
      if (!(minor && t.minorHidden)) t,
  ];
});

/// 템플릿 목록에 보이는 것.
final aiTemplatesProvider = Provider<List<AiTemplateDef>>(
  (ref) => [
    for (final t in ref.watch(aiUsableTemplatesProvider))
      if (t.listed) t,
  ],
);

/// AI 탭의 말로 고치기 (말이 꼭 있어야 하는 목록 밖 템플릿). 쓸 수 없으면 null — 입력줄을 숨긴다.
final aiFreeEditProvider = Provider<AiTemplateDef?>(
  (ref) =>
      ref.watch(aiUsableTemplatesProvider).where((t) => !t.listed && t.promptRequired).firstOrNull,
);

/// 남은 크레딧. 기기 토큰이 없으면 먼저 만든다.
final FutureProvider<int> aiCreditsProvider = FutureProvider.autoDispose<int>((ref) async {
  final api = ref.watch(aiApiProvider);
  if (api == null) throw const AiApiException('ai_unavailable');
  await api.ensureDevice(birthYear: ref.read(appSettingsProvider).birthYear);
  return await api.credits();
});

/// 만들기 한 번: 사진 줄이기 → 서버에 보내기 → 보관함에 '만드는 중' 넣기.
Future<AiJob> startAiJob(
  WidgetRef ref, {
  required AiTemplateDef template,
  required List<String> photoPaths,
  required int variants,
  required String? prompt,
  required bool consentOther,
  required String clientKey,
}) async {
  final api = ref.read(aiApiProvider);
  if (api == null) throw const AiApiException('ai_unavailable');
  await api.ensureDevice(birthYear: ref.read(appSettingsProvider).birthYear);
  final images = <Uint8List>[];
  for (final p in photoPaths) {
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
    ),
  );
  await ref.read(aiHistoryProvider.notifier).started(job.id, template.id);
  ref.invalidate(aiCreditsProvider);
  return job;
}

/// 끝난 작업의 결과를 받아 보관함에 넣는다. 아직 안 끝났으면 null.
Future<AiHistoryEntry?> collectAiJob(AiApi api, AiHistory history, AiJob job) async {
  if (!job.finished) return null;
  if (job.status == 'failed') {
    return await history.markStatus(job.id, job.error == 'blocked' ? 'blocked' : 'failed');
  }
  if (job.expired) return await history.markStatus(job.id, 'expired');
  final images = [for (var i = 0; i < job.results; i++) await api.result(job.id, i)];
  return await history.finished(job.id, images);
}

/// 서버 오류 코드 → 화면 문구 고르기용 종류.
enum AiProblem { network, credits, guardian, minor, unavailable, photo, consent, prompt, other }

AiProblem aiProblemOf(Object e) => switch (e) {
  AiApiException(code: 'network') => AiProblem.network,
  AiApiException(code: 'insufficient_credits') => AiProblem.credits,
  AiApiException(code: 'guardian_required') => AiProblem.guardian,
  AiApiException(code: 'minor_restricted') => AiProblem.minor,
  AiApiException(code: 'ai_unavailable') => AiProblem.unavailable,
  AiApiException(
    code: 'unsupported_media' || 'too_large' || 'missing_image' || 'too_many_images',
  ) =>
    AiProblem.photo,
  AiApiException(code: 'consent_required') => AiProblem.consent,
  AiApiException(code: 'prompt_required') => AiProblem.prompt,
  _ => AiProblem.other,
};
