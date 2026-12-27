import 'package:beautychange/features/ai/ai_state.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';

/// 무엇이 안 됐는지 + 할 수 있는 일 (문구 규칙 20장).
String aiProblemText(AppLocalizations l, AiProblem p) => switch (p) {
  AiProblem.network => l.aiErrorNetwork,
  AiProblem.credits => l.aiOutOfCredits,
  AiProblem.minor => l.aiErrorMinor,
  AiProblem.paused => l.aiErrorPaused,
  AiProblem.unavailable => l.aiErrorUnavailable,
  AiProblem.photo => l.aiErrorPhoto,
  AiProblem.consent => l.aiConsentOther,
  AiProblem.prompt => l.aiErrorPrompt,
  AiProblem.mask => l.aiErrorMask,
  AiProblem.missing => l.aiMissing,
  AiProblem.expired => l.aiExpired,
  AiProblem.dailyLimit => l.aiErrorDailyLimit,
  AiProblem.other => l.aiErrorUnavailable,
};
