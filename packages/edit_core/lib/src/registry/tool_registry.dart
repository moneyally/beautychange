import 'package:edit_core/src/gen/tools.g.dart';
import 'package:edit_core/src/registry/tool_def.dart';

/// 도구 레지스트리. 기본값은 ssot/tools.yaml 에서 생성한 [builtInTools].
class ToolRegistry {
  new(Iterable<ToolDef> tools) : _byId = {for (final t in tools) t.id: t};

  /// 생성된 기본 레지스트리.
  static final ToolRegistry builtIn = ToolRegistry(builtInTools);

  final Map<String, ToolDef> _byId;

  Iterable<ToolDef> get all => _byId.values;

  ToolDef? operator [](String id) => _byId[id];

  bool contains(String id) => _byId.containsKey(id);

  /// 카테고리별 도구 (레지스트리 순서 유지).
  List<ToolDef> byCategory(ToolCategory category) => [
    for (final t in _byId.values)
      if (t.category == category) t,
  ];
}
