import 'package:meta/meta.dart';

/// 결과 사진 비율.
/// 결과 크기. match = 첫 사진 비율 그대로 (서버가 정한다).
enum AiTemplateSize { portrait, square, landscape, match }

/// AI 템플릿 묶음 (프로필·커플·친구·무드·계절).
@immutable
class AiTemplateCategory {
  const new({required this.id, required this.label});

  final String id;

  /// ARB 키.
  final String label;
}

/// 템플릿의 사진 칸 하나.
@immutable
class AiSlotDef {
  const new({required this.slot, required this.label, required this.otherPerson});

  final String slot;

  /// ARB 키.
  final String label;

  /// 다른 사람 사진. 쓰기 전에 그 사람의 동의를 받았는지 확인한다 (AI 기능 이용 정책 제4조).
  final bool otherPerson;
}

/// 고르기 단추 한 묶음 (옷·배경…). 단추에 적힌 말이 그대로 프롬프트 칸에 들어간다.
@immutable
class AiOptionDef {
  const new({required this.id, required this.label, required this.choices});

  final String id;

  /// ARB 키.
  final String label;

  /// ARB 키. 첫 번째가 처음에 골라져 있다.
  final List<String> choices;
}

/// AI 템플릿 하나. 원본은 ssot/ai_templates.yaml. 프롬프트는 서버에만 있다.
@immutable
class AiTemplateDef {
  const new({
    required this.id,
    required this.category,
    required this.label,
    required this.desc,
    required this.inputs,
    required this.credits,
    required this.size,
    required this.customPrompt,
    this.promptRequired = false,
    this.listed = true,
    this.mask = false,
    this.agent = false,
    this.cover,
    this.options = const [],
  });

  final String id;
  final String category;
  final String label;
  final String desc;
  final List<AiSlotDef> inputs;

  /// 결과 한 장에 드는 크레딧.
  final int credits;
  final AiTemplateSize size;

  /// '원하는 내용 더 적기' 칸을 열지.
  final bool customPrompt;

  /// '더 적기' 말이 꼭 있어야 하는지 (말로 고치기).
  final bool promptRequired;

  /// 템플릿 목록에 보이는지. false 면 AI 탭 같은 다른 화면에서만 쓴다.
  final bool listed;

  /// 붓으로 칠한 곳만 고친다 (지우기). 마스크가 꼭 있어야 하고 사진 칸은 하나.
  final bool mask;

  /// 소담(AI 에이전트)이 받는 대화 템플릿 (ADR 0075). 사진 0~`aiAgentMaxPhotos` 장 + 말.
  /// 소담이 그릴지 말로 답할지 정하고, 안 그리면 크레딧을 돌려준다.
  final bool agent;

  /// 표지(예시) 사진의 앱 에셋 경로. 없으면 null.
  final String? cover;

  /// 프롬프트를 대신 적어 주는 고르기 단추들. 비어 있으면 글 칸만 있다.
  final List<AiOptionDef> options;

  bool get needsOtherConsent => inputs.any((i) => i.otherPerson);

  /// [variants] 장을 만들 때 드는 크레딧.
  int costFor(int variants) => credits * variants;
}
