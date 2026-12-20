import 'package:edit_core/edit_core.dart';
import 'package:flutter/foundation.dart';

/// 편집 프로젝트 하나 (설계서 10장, 14.1). 원본 파일 + 편집 스택이고 픽셀 결과는 저장하지 않는다.
@immutable
class Project {
  const new({
    required this.id,
    required this.sourcePath,
    required this.stack,
    required this.createdAt,
    required this.updatedAt,
    this.name,
    this.exportedHash,
    this.exportedKey,
  });

  factory fromJson(Map<String, Object?> j) => Project(
    id: j['id']! as String,
    name: j['name'] as String?,
    sourcePath: j['sourcePath']! as String,
    stack: EditStack.fromJson(j['stack']! as Map<String, Object?>),
    createdAt: DateTime.fromMillisecondsSinceEpoch(j['createdAt']! as int, isUtc: true),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(j['updatedAt']! as int, isUtc: true),
    exportedHash: j['exportedHash'] as String?,
    exportedKey: j['exportedKey'] as String?,
  );

  final String id;
  final String? name;

  /// 앱 전용 폴더로 복사한 원본.
  final String sourcePath;
  final EditStack stack;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// 마지막으로 저장(내보내기)한 렌더 해시. 지금 계획과 다르면 '저장 안 함'.
  final String? exportedHash;

  /// 마지막 저장의 [exportKey] (계획 해시 + 워터마크 + 해상도).
  final String? exportedKey;

  /// 이 계획을 한 번이라도 보관함에 저장했는지 (목록 '저장됨' 표시).
  bool isSaved(String currentHash) => exportedHash == currentHash;

  /// 지금 조건(워터마크·해상도)과 똑같이 이미 저장했는지.
  bool isSavedAs(String key) => exportedKey == key;

  static String exportKey(String planHash, {required bool watermark, required int? maxLongEdge}) =>
      '$planHash|wm=${watermark ? 1 : 0}|edge=${maxLongEdge ?? 0}';

  Project copyWith({
    String? name,
    EditStack? stack,
    DateTime? updatedAt,
    String? exportedHash,
    String? exportedKey,
  }) => Project(
    id: id,
    name: name ?? this.name,
    sourcePath: sourcePath,
    stack: stack ?? this.stack,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    exportedHash: exportedHash ?? this.exportedHash,
    exportedKey: exportedKey ?? this.exportedKey,
  );

  Map<String, Object?> toJson() => {
    'v': 1,
    'id': id,
    'name': name,
    'sourcePath': sourcePath,
    'stack': stack.toJson(),
    'createdAt': createdAt.toUtc().millisecondsSinceEpoch,
    'updatedAt': updatedAt.toUtc().millisecondsSinceEpoch,
    'exportedHash': exportedHash,
    'exportedKey': exportedKey,
  };
}
