import 'package:edit_core/edit_core.dart';

/// PRO 도구이거나 PRO 필터를 고른 단계.
bool isProStep(RenderPlan plan, RenderStep s) =>
    s.tool.tier == ToolTier.pro ||
    (s.params['filter'] is String && plan.proFilterIds.contains(s.params['filter']));

/// PRO 단계만 뺀 편집 기록 (적용한 순서 그대로). '빼고 저장'(ADR 0019)에서만 쓰고, 프로젝트 기록은 건드리지 않는다.
EditStack dropPro(EditStack stack, RenderPlan plan) {
  final drop = {
    for (final s in plan.steps)
      if (isProStep(plan, s)) s.op.id,
  };
  final keep = [
    for (final op in stack.active)
      if (!drop.contains(op.id)) op,
  ];
  return EditStack(ops: keep, cursor: keep.length);
}
