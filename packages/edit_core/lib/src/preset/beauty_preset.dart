import 'package:edit_core/src/model/edit_op.dart';
import 'package:edit_core/src/model/edit_stack.dart';
import 'package:edit_core/src/plan/render_plan.dart';
import 'package:edit_core/src/policy/policy_context.dart';
import 'package:edit_core/src/registry/tool_def.dart';
import 'package:edit_core/src/registry/tool_registry.dart';
import 'package:meta/meta.dart';

/// '내 얼굴' 프리셋 (설계서 7.6). 사진 위치에 종속되지 않는 도구 값만 담는다.
@immutable
class BeautyPreset {
  new({required this.id, required this.name, required Map<String, Map<String, Object?>> values})
    : values = Map.unmodifiable({
        for (final e in values.entries) e.key: Map<String, Object?>.unmodifiable(e.value),
      });

  /// 편집 스택의 실제 적용 결과에서 프리셋을 만든다.
  /// 얼굴 도구는 [faceId] 얼굴에 보이는 값(모두에게 건 것 + 그 얼굴에만 건 것), 이미지 도구는 그대로 담는다.
  /// [faceId] 가 null 이면 모두에게 건 값만. [withImage] 가 false 면 얼굴 도구만 (필터·색은 사진마다 달라서).
  /// 세기가 0 이라 그림이 안 바뀌는 도구는 담지 않는다.
  factory fromStack(
    EditStack stack, {
    required String id,
    required String name,
    int? faceId,
    bool withImage = true,
    ToolRegistry? registry,
  }) {
    final plan = RenderPlan.build(stack, registry: registry);
    final values = <String, Map<String, Object?>>{};
    for (final step in plan.stepsFor(faceId)) {
      final tool = step.tool;
      if (!tool.presetable || tool.macro || tool.isCloud || tool.accumulate) continue;
      if (!withImage && tool.scope != ToolScope.face) continue;
      if (step.params['amount'] == 0) {
        // 이 사람만 0 으로 내린 값 = 모두에게 건 앞의 값도 없앤다.
        values.remove(tool.id);
      } else {
        values[tool.id] = step.params;
      }
    }
    return BeautyPreset(id: id, name: name, values: values);
  }

  factory fromJson(Map<String, Object?> json) => BeautyPreset(
    id: json['id']! as String,
    name: json['name']! as String,
    values: {
      for (final e in (json['values']! as Map).entries)
        e.key as String: Map<String, Object?>.from(e.value as Map),
    },
  );

  static const formatVersion = 1;

  final String id;
  final String name;

  /// 도구 id → 파라미터.
  final Map<String, Map<String, Object?>> values;

  bool get isEmpty => values.isEmpty;

  /// 담긴 것 중 얼굴에 거는 도구가 있나 / 사진 전체에 거는 도구가 있나.
  bool hasFaceTools([ToolRegistry? registry]) => _has(registry, face: true);
  bool hasImageTools([ToolRegistry? registry]) => _has(registry, face: false);

  bool _has(ToolRegistry? registry, {required bool face}) => values.keys.any((id) {
    final tool = (registry ?? ToolRegistry.builtIn)[id];
    return tool != null && (tool.scope == ToolScope.face) == face;
  });

  /// 프리셋을 스택에 적용한다. 얼굴 도구는 [faceIds] 의 얼굴마다 하나씩 만든다.
  /// null 이면 모두에게(대상 없이 하나), 빈 목록이면 얼굴 도구를 걸지 않는다 (얼굴이 없는 사진).
  /// [sessionId] 를 주면 만든 op 들이 되돌리기 한 번에 같이 빠진다.
  /// 레지스트리에 없거나 더는 프리셋에 담을 수 없는 도구는 건너뛴다 (예전 버전 프리셋).
  EditStack applyTo(
    EditStack stack, {
    required List<int>? faceIds,
    required String Function() newId,
    required DateTime now,
    String? sessionId,
    ToolRegistry? registry,
  }) {
    final reg = registry ?? ToolRegistry.builtIn;
    var next = stack;
    for (final entry in values.entries) {
      final tool = reg[entry.key];
      if (tool == null || !tool.presetable || tool.macro || tool.isCloud) continue;
      final targets = tool.scope == ToolScope.face
          ? (faceIds == null ? [OpTarget.none] : [for (final f in faceIds) OpTarget(faceId: f)])
          : [OpTarget.none];
      for (final target in targets) {
        next = next.apply(
          EditOp(
            id: newId(),
            type: tool.id,
            params: entry.value,
            target: target,
            sessionId: sessionId,
            createdAt: now,
          ),
        );
      }
    }
    return next;
  }

  /// 카메라 실시간 뷰티에 넘길 값. [tier] 에서 그릴 수 있는 도구만, 정책 상한을 적용해서.
  Map<String, Map<String, Object?>> cameraParams(
    QualityTier tier, {
    PolicyContext policy = PolicyContext.standard,
    ToolRegistry? registry,
  }) {
    final reg = registry ?? ToolRegistry.builtIn;
    final ops = <EditOp>[];
    final epoch = DateTime.utc(2020);
    for (final entry in values.entries) {
      final tool = reg[entry.key];
      final cameraTier = tool?.cameraTier;
      if (tool == null || cameraTier == null || !tier.allows(cameraTier)) continue;
      ops.add(
        EditOp(
          id: 'camera:${tool.id}',
          type: tool.id,
          params: entry.value,
          target: tool.scope == ToolScope.face ? const OpTarget(faceId: 0) : OpTarget.none,
          createdAt: epoch,
        ),
      );
    }
    final plan = RenderPlan.build(
      EditStack(ops: ops),
      registry: reg,
      policy: policy,
    );
    return {for (final s in plan.steps) s.tool.id: s.params};
  }

  Map<String, Object?> toJson() => {'v': formatVersion, 'id': id, 'name': name, 'values': values};
}
