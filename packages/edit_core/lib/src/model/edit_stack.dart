import 'package:edit_core/src/model/edit_op.dart';
import 'package:meta/meta.dart';

/// 편집 스택을 읽을 수 없을 때.
class EditStackFormatException implements Exception {
  new(this.message);

  final String message;

  @override
  String toString() => 'EditStackFormatException: $message';
}

/// 비파괴 편집 스택: 원본에 적용할 명령 목록 + 커서.
///
/// [ops] 중 앞의 [cursor] 개가 적용된 상태이고, 나머지는 다시 실행(redo) 후보다.
/// 모든 변경은 새 인스턴스를 돌려준다.
@immutable
class EditStack {
  new({List<EditOp> ops = const [], int? cursor})
    : ops = List.unmodifiable(ops),
      cursor = cursor ?? ops.length {
    if (this.cursor < 0 || this.cursor > ops.length) {
      throw RangeError.range(this.cursor, 0, ops.length, 'cursor');
    }
  }
  factory fromJson(Map<String, Object?> json) {
    var data = json;
    var version = data['schemaVersion'] as int? ?? 0;
    if (version > schemaVersion) {
      throw EditStackFormatException('schemaVersion $version is newer than $schemaVersion');
    }
    while (version < schemaVersion) {
      final migrate = _migrations[version];
      if (migrate == null) {
        throw EditStackFormatException('no migration from schemaVersion $version');
      }
      data = migrate(data);
      version = data['schemaVersion']! as int;
    }
    final ops = [
      for (final o in data['ops']! as List) EditOp.fromJson(Map<String, Object?>.from(o as Map)),
    ];
    return EditStack(ops: ops, cursor: data['cursor'] as int? ?? ops.length);
  }

  /// 저장 형식 버전. 올리면 [_migrations] 에 이전 버전 변환을 추가한다.
  /// 2: 인물·배경 빛(light.split) → 부분 보정(adjust.region) (ADR 0079).
  static const schemaVersion = 2;

  static final Map<int, Map<String, Object?> Function(Map<String, Object?>)> _migrations = {
    1: _lightSplitToRegion,
  };

  static Map<String, Object?> _lightSplitToRegion(Map<String, Object?> data) {
    Object? move(Object? o) {
      if (o is! Map || o['type'] != 'light.split') return o;
      final old = (o['params'] as Map?) ?? const {};
      final params = <String, Object?>{
        for (final (from, to) in [
          ('subject', 'personBrightness'),
          ('background', 'backgroundBrightness'),
        ])
          if (old[from] case final num v when v != 0) to: v,
      };
      return {
        ...Map<String, Object?>.from(o),
        'type': 'adjust.region',
        if (params.isEmpty) 'params': null else 'params': params,
      }..removeWhere((k, v) => k == 'params' && v == null);
    }

    return {
      ...data,
      'schemaVersion': 2,
      'ops': [for (final o in (data['ops'] as List? ?? const [])) move(o)],
    };
  }

  static final EditStack empty = EditStack();

  final List<EditOp> ops;
  final int cursor;

  /// 지금 적용된 op (끈 op 포함).
  List<EditOp> get active => ops.sublist(0, cursor);

  bool get canUndo => cursor > 0;
  bool get canRedo => cursor < ops.length;

  /// op 를 적용한다. 커서 뒤의 op 는 버린다.
  /// 마지막 적용 op 와 같은 세션·같은 도구·같은 대상이면 새 op 로 바꿔 넣는다 (한 번의 언두 단위).
  EditStack apply(EditOp op) {
    final kept = active;
    if (kept.isNotEmpty && op.sessionId != null) {
      final last = kept.last;
      if (last.sessionId == op.sessionId && last.type == op.type && last.target == op.target) {
        return EditStack(ops: [...kept.sublist(0, kept.length - 1), op]);
      }
    }
    return EditStack(ops: [...kept, op]);
  }

  /// 한 번의 조작을 되돌린다. 같은 [EditOp.sessionId] 로 이어진 op 들(내 보정 한 번 입히기)은 통째로 한 단위다.
  EditStack undo() {
    if (!canUndo) return this;
    final session = ops[cursor - 1].sessionId;
    var to = cursor - 1;
    while (session != null && to > 0 && ops[to - 1].sessionId == session) {
      to--;
    }
    return EditStack(ops: ops, cursor: to);
  }

  EditStack redo() {
    if (!canRedo) return this;
    final session = ops[cursor].sessionId;
    var to = cursor + 1;
    while (session != null && to < ops.length && ops[to].sessionId == session) {
      to++;
    }
    return EditStack(ops: ops, cursor: to);
  }

  /// 적용된 op 하나를 켜거나 끈다. 다시 실행 목록은 유지한다.
  EditStack toggle(String opId) => _replaceActive(opId, (op) => op.copyWith(enabled: !op.enabled));

  /// 적용된 op 의 값을 다시 조절한다 (편집 기록에서 길게 누르기).
  EditStack updateParams(String opId, Map<String, Object?> params) =>
      _replaceActive(opId, (op) => op.copyWith(params: params));

  /// cloud op 에 결과 이미지를 붙인다.
  EditStack attachResult(String opId, String resultRef) =>
      _replaceActive(opId, (op) => op.copyWith(resultRef: resultRef));

  /// 적용된 op 하나를 지운다. 다시 실행 목록은 유지한다.
  EditStack remove(String opId) {
    final index = _activeIndex(opId);
    final next = [...ops]..removeAt(index);
    return EditStack(ops: next, cursor: cursor - 1);
  }

  EditStack _replaceActive(String opId, EditOp Function(EditOp) change) {
    final index = _activeIndex(opId);
    final next = [...ops];
    next[index] = change(ops[index]);
    return EditStack(ops: next, cursor: cursor);
  }

  int _activeIndex(String opId) {
    final index = active.indexWhere((op) => op.id == opId);
    if (index < 0) throw ArgumentError.value(opId, 'opId', 'not an applied op');
    return index;
  }

  Map<String, Object?> toJson() => {
    'schemaVersion': schemaVersion,
    'cursor': cursor,
    'ops': [for (final op in ops) op.toJson()],
  };
}
