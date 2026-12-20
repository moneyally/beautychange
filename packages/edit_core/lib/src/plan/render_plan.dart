import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:edit_core/src/gen/tools.g.dart';
import 'package:edit_core/src/model/edit_op.dart';
import 'package:edit_core/src/model/edit_stack.dart';
import 'package:edit_core/src/policy/policy_context.dart';
import 'package:edit_core/src/registry/tool_def.dart';
import 'package:edit_core/src/registry/tool_registry.dart';
import 'package:edit_core/src/util/canonical_json.dart';
import 'package:meta/meta.dart';

/// op 가 렌더 계획에서 빠진 이유.
enum DropReason {
  disabled,
  unknownTool,
  macroOp,
  bakedIntoAiResult,
  aiResultPending,
  superseded,
  hiddenByPolicy,
}

/// 엔진이 그릴 한 단계.
@immutable
class RenderStep {
  const new({required this.tool, required this.op, required this.params});

  final ToolDef tool;
  final EditOp op;

  /// 기본값을 채우고 범위·정책에 맞춘 값.
  final Map<String, Object?> params;

  RenderStage get stage => tool.stage;

  Map<String, Object?> toEngineJson() => {
    'type': tool.id,
    'params': params,
    if (op.target != OpTarget.none) 'target': op.target.toJson(),
  };
}

/// 편집 스택에서 만든, 엔진이 실제로 그릴 내용.
///
/// 사용자 적용 순서와 상관없이 고정 단계 순서(ssot/tools.yaml stages)로 정렬한다.
/// 프리뷰·내보내기·해시·이용 권한 판정이 모두 이 계획 하나를 본다.
@immutable
class RenderPlan {
  const new _({
    required this.baseImageRef,
    required this.steps,
    required this.dropped,
    required this.pendingAiOpIds,
    required this.hash,
  });

  /// [stack] 에서 렌더 계획을 만든다.
  factory build(
    EditStack stack, {
    ToolRegistry? registry,
    PolicyContext policy = PolicyContext.standard,
    String? sourceId,
  }) {
    final reg = registry ?? ToolRegistry.builtIn;
    final dropped = <String, DropReason>{};
    final pending = <String>[];
    final active = stack.active;

    // 1. 마지막 AI 결과가 새 기준 이미지가 된다. 그 앞의 op 는 AI 입력에 구워져 있다.
    var baseIndex = -1;
    String? baseRef;
    for (var i = active.length - 1; i >= 0; i--) {
      final op = active[i];
      final tool = reg[op.type];
      if (op.enabled && tool != null && tool.isCloud && op.resultRef != null) {
        baseIndex = i;
        baseRef = op.resultRef;
        break;
      }
    }

    // 2. 그릴 후보 고르기.
    final candidates = <({int order, ToolDef tool, EditOp op})>[];
    for (var i = 0; i < active.length; i++) {
      final op = active[i];
      final tool = reg[op.type];
      if (i < baseIndex) {
        dropped[op.id] = DropReason.bakedIntoAiResult;
      } else if (!op.enabled) {
        dropped[op.id] = DropReason.disabled;
      } else if (tool == null) {
        dropped[op.id] = DropReason.unknownTool;
      } else if (tool.macro) {
        dropped[op.id] = DropReason.macroOp;
      } else if (tool.isCloud) {
        if (op.resultRef == null) {
          dropped[op.id] = DropReason.aiResultPending;
          pending.add(op.id);
        }
        // 결과가 있는 cloud op 는 기준 이미지로 쓰였으므로 단계로 그리지 않는다.
      } else if (policy.isUnder14 && tool.minorHidden) {
        dropped[op.id] = DropReason.hiddenByPolicy;
      } else {
        candidates.add((order: i, tool: tool, op: op));
      }
    }

    // 3. 슬라이더 도구는 같은 도구·같은 대상의 마지막 값만, 쌓이는 도구는 모두.
    final lastOrderByKey = <String, int>{
      for (final c in candidates)
        if (!c.tool.accumulate) '${c.tool.id}#${c.op.target.key}': c.order,
    };
    final kept = <({int order, ToolDef tool, EditOp op})>[];
    for (final c in candidates) {
      final latest =
          c.tool.accumulate || lastOrderByKey['${c.tool.id}#${c.op.target.key}'] == c.order;
      if (latest) {
        kept.add(c);
      } else {
        dropped[c.op.id] = DropReason.superseded;
      }
    }

    // 4. 단계 → 단계 안 순서 → 적용 순서.
    kept.sort((a, b) {
      final byStage = a.tool.stage.index.compareTo(b.tool.stage.index);
      if (byStage != 0) return byStage;
      final bySub = a.tool.sub.compareTo(b.tool.sub);
      if (bySub != 0) return bySub;
      return a.order.compareTo(b.order);
    });

    final steps = [
      for (final c in kept)
        RenderStep(tool: c.tool, op: c.op, params: _normalize(c.tool, c.op, policy)),
    ];

    return RenderPlan._(
      baseImageRef: baseRef,
      steps: List.unmodifiable(steps),
      dropped: Map.unmodifiable(dropped),
      pendingAiOpIds: List.unmodifiable(pending),
      hash: _hash(sourceId, baseRef, steps),
    );
  }

  /// AI 결과가 기준 이미지면 그 GeneratedAsset id, 아니면 null (작업 원본).
  final String? baseImageRef;
  final List<RenderStep> steps;
  final Map<String, DropReason> dropped;

  /// 결과를 기다리는 AI op.
  final List<String> pendingAiOpIds;

  /// 실제로 그리는 내용만으로 만든 해시. 같은 입력 + 같은 계획 = 같은 해시.
  final String hash;

  bool get isEmpty => steps.isEmpty && baseImageRef == null;

  /// 계획에 쓰인 PRO 도구 id.
  Set<String> get proToolIds => {
    for (final s in steps)
      if (s.tool.tier == ToolTier.pro) s.tool.id,
  };

  /// AI 결과에 구워진 op 인지. 이런 op 는 끄거나 고쳐도 화면이 바뀌지 않으므로
  /// 에디터는 'AI 다시 실행' 안내를 띄운다 (설계서 6장 규칙).
  bool isBakedIntoAi(String opId) => dropped[opId] == DropReason.bakedIntoAiResult;

  Map<String, Object?> toEngineJson() => {
    'base': baseImageRef,
    'steps': [for (final s in steps) s.toEngineJson()],
  };

  static Map<String, Object?> _normalize(ToolDef tool, EditOp op, PolicyContext policy) {
    final out = <String, Object?>{};
    for (final p in tool.params) {
      var v = p.normalize(op.params[p.name]);
      if (v is int && p.type == ParamType.int) {
        v = _applyCaps(tool, p, v, op.target, policy);
      }
      if (v != null) out[p.name] = v;
    }
    return out;
  }

  static int _applyCaps(ToolDef tool, ParamDef p, int v, OpTarget target, PolicyContext policy) {
    var capPct = 100;
    if (policy.isUnder14 && tool.category == ToolCategory.reshape) {
      capPct = toolPolicy.minorReshapeCap;
    }
    if (tool.id == 'face.eyes.size' &&
        target.faceId != null &&
        policy.glassesFaceIds.contains(target.faceId)) {
      capPct = capPct < toolPolicy.glassesEyeCap ? capPct : toolPolicy.glassesEyeCap;
    }
    if (capPct >= 100) return v;
    final reach = (p.max ?? 0).abs() > (p.min ?? 0).abs() ? (p.max ?? 0).abs() : (p.min ?? 0).abs();
    final limit = (reach * capPct / 100).floor();
    return v.clamp(-limit, limit);
  }

  static String _hash(String? sourceId, String? baseRef, List<RenderStep> steps) {
    final payload = canonicalJson({
      'v': 1,
      'src': sourceId,
      'base': baseRef,
      'steps': [for (final s in steps) s.toEngineJson()],
    });
    return sha256.convert(utf8.encode(payload)).toString();
  }
}
