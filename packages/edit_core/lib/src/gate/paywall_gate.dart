import 'package:edit_core/src/gate/entitlement.dart';
import 'package:edit_core/src/plan/render_plan.dart';
import 'package:edit_core/src/policy/policy_context.dart';
import 'package:edit_core/src/registry/tool_def.dart';
import 'package:meta/meta.dart';

/// 도구를 눌렀을 때의 판정.
sealed class ToolAccess {
  const new();
}

/// 바로 쓸 수 있다.
class ToolAllowed extends ToolAccess {
  const new();
}

/// 미리보기는 되지만 저장하려면 PRO 가 필요하다 (설계서 11.2: 써 보고 저장할 때 안내).
class ToolPreviewOnly extends ToolAccess {
  const new();
}

/// 크레딧이 모자란다.
class ToolNeedsCredits extends ToolAccess {
  const new({required this.required, required this.balance});

  final int required;
  final int balance;
}

/// 이 사용자에게는 보이지 않는다 (만 14세 미만 정책).
class ToolHidden extends ToolAccess {
  const new();
}

/// 저장 판정 결과.
@immutable
class ExportDecision {
  const new({required this.lockedProTools, required this.maxLongEdge, required this.watermark});

  /// 저장하려면 PRO 가 필요한 도구. 비어 있으면 저장할 수 있다.
  final Set<String> lockedProTools;

  /// 긴 변 최대 픽셀. null 이면 원본 해상도.
  final int? maxLongEdge;
  final bool watermark;

  bool get allowed => lockedProTools.isEmpty;
}

/// 이용 권한 판정 한 곳. 화면은 이 결과만 보고 페이월·크레딧 안내를 띄운다.
class PaywallGate {
  const new({this.freeMaxLongEdge = 2048, this.watermarkEnabled = true});

  /// 무료 저장 긴 변 상한 (설계서 11.2).
  final int freeMaxLongEdge;

  /// 원격 설정 watermark_enabled.
  final bool watermarkEnabled;

  ToolAccess toolAccess(
    ToolDef tool,
    Entitlements e, {
    PolicyContext policy = PolicyContext.standard,
  }) {
    if (policy.isUnder14 && tool.minorHidden) return const ToolHidden();
    switch (tool.tier) {
      case ToolTier.free:
        return const ToolAllowed();
      case ToolTier.pro:
        return e.isPro ? const ToolAllowed() : const ToolPreviewOnly();
      case ToolTier.credit:
        return e.credits >= tool.credits
            ? const ToolAllowed()
            : ToolNeedsCredits(required: tool.credits, balance: e.credits);
    }
  }

  /// 필터는 free/pro 두 가지다. PRO 필터도 스와이프로 미리 볼 수 있다.
  bool canSaveFilter({required bool filterIsPro, required Entitlements e}) =>
      !filterIsPro || e.isPro;

  /// PRO 도구·필터는 계획이 직접 센다 (AI 결과에 구워진 것 포함). 화면이 따로 넘기지 않는다.
  ExportDecision export(RenderPlan plan, Entitlements e) {
    if (e.isPro) {
      return const ExportDecision(lockedProTools: {}, maxLongEdge: null, watermark: false);
    }
    return ExportDecision(
      lockedProTools: {...plan.proToolIds, ...plan.proFilterIds},
      maxLongEdge: freeMaxLongEdge,
      watermark: watermarkEnabled,
    );
  }
}
