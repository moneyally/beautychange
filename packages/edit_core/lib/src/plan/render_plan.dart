import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:edit_core/src/catalog/filter_def.dart';
import 'package:edit_core/src/gen/filters.g.dart';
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
    this.baked = const [],
    Map<String, FilterDef>? filters,
  }) : _catalog = filters;

  /// [stack] 에서 렌더 계획을 만든다.
  factory build(
    EditStack stack, {
    ToolRegistry? registry,
    PolicyContext policy = PolicyContext.standard,
    String? sourceId,
    Iterable<FilterDef>? filters,
  }) {
    final reg = registry ?? ToolRegistry.builtIn;
    final catalog = filters == null ? _builtInFilters : {for (final f in filters) f.id: f};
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
    final baked = <RenderStep>[];
    for (var i = 0; i < active.length; i++) {
      final op = active[i];
      final tool = reg[op.type];
      if (i < baseIndex) {
        dropped[op.id] = DropReason.bakedIntoAiResult;
        // 그리지는 않지만 AI 입력에 들어간 효과다. 이용 권한 판정은 이것까지 본다.
        if (op.enabled && tool != null && !tool.macro && !tool.isCloud) {
          if (!(policy.isUnder14 && tool.minorHidden)) {
            baked.add(RenderStep(tool: tool, op: op, params: _normalize(tool, op, policy)));
          }
        }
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
      hash: _hash(sourceId, baseRef, steps, catalog),
      baked: List.unmodifiable(baked),
      filters: catalog,
    );
  }

  /// AI 결과가 기준 이미지면 그 GeneratedAsset id, 아니면 null (작업 원본).
  final String? baseImageRef;
  final List<RenderStep> steps;
  final Map<String, DropReason> dropped;

  /// 결과를 기다리는 AI op.
  final List<String> pendingAiOpIds;

  /// AI 결과에 구워진 단계. 그리지 않지만 그 효과는 결과 사진에 들어 있다.
  final List<RenderStep> baked;

  /// 실제로 그리는 내용만으로 만든 해시. 같은 입력 + 같은 계획 = 같은 해시.
  final String hash;

  bool get isEmpty => steps.isEmpty && baseImageRef == null;

  /// 한 얼굴에만 건 단계가 있는 얼굴들 (`OpTarget.faceId`, ADR 0037).
  Set<int> get faceIds => {
    for (final s in steps)
      if (s.op.target.faceId case final id?) id,
  };

  /// 이 얼굴에 보이는 단계: 모두에게 건 것 + 이 얼굴에만 건 것. [faceId] 가 null 이면 모두에게 건 것만.
  /// 같은 도구가 둘 다 있으면 나중에 적용한 것이 뒤에 온다 (단계 안 정렬이 적용 순서) → 읽는 쪽은 뒤의 값을 쓴다.
  Iterable<RenderStep> stepsFor(int? faceId) => steps.where((s) {
    final id = s.op.target.faceId;
    return id == null || id == faceId;
  });

  /// 계획에 쓰인 PRO 도구 id. AI 결과에 구워진 도구도 포함한다
  /// (AI 를 한 번 돌리면 PRO 효과가 결제 검사에서 빠지던 버그).
  Set<String> get proToolIds => {
    for (final s in [...baked, ...steps])
      if (s.tool.tier == ToolTier.pro) s.tool.id,
  };

  /// 계획에 쓰인 PRO 필터 id (AI 결과에 구워진 것 포함).
  Set<String> get proFilterIds => {
    for (final s in [...baked, ...steps])
      if (_filterOf(s)?.isPro ?? false) _filterOf(s)!.id,
  };

  final Map<String, FilterDef>? _catalog;

  FilterDef? _filterOf(RenderStep s) => _lookup(_catalog ?? _builtInFilters, s);

  static final Map<String, FilterDef> _builtInFilters = {for (final f in builtInFilters) f.id: f};

  static FilterDef? _lookup(Map<String, FilterDef> catalog, RenderStep s) =>
      s.tool.id == 'filter.lut' ? catalog[s.params['filter']] : null;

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

  static String _hash(
    String? sourceId,
    String? baseRef,
    List<RenderStep> steps,
    Map<String, FilterDef> catalog,
  ) {
    // v3: 필터 색 버전 + LUT 파일 지문(sha256). 같은 id·같은 버전이라도 다시 구워 색이 바뀌면 다른 결과다
    // (버전 올리기를 잊어도 '이미 저장됨'으로 착각하지 않게).
    final payload = canonicalJson({
      'v': 3,
      'src': sourceId,
      'base': baseRef,
      'steps': [for (final s in steps) s.toEngineJson()],
      'luts': {
        for (final s in steps)
          if (_lookup(catalog, s) case final f?) f.id: [f.version, f.sha256],
      },
    });
    return sha256.convert(utf8.encode(payload)).toString();
  }
}
