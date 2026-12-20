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
  });

  factory fromJson(Map<String, Object?> j) => Project(
    id: j['id']! as String,
    name: j['name'] as String?,
    sourcePath: j['sourcePath']! as String,
    stack: EditStack.fromJson(j['stack']! as Map<String, Object?>),
    createdAt: DateTime.fromMillisecondsSinceEpoch(j['createdAt']! as int, isUtc: true),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(j['updatedAt']! as int, isUtc: true),
    exportedHash: j['exportedHash'] as String?,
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

  bool isSaved(String currentHash) => exportedHash == currentHash;

  Project copyWith({String? name, EditStack? stack, DateTime? updatedAt, String? exportedHash}) =>
      Project(
        id: id,
        name: name ?? this.name,
        sourcePath: sourcePath,
        stack: stack ?? this.stack,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        exportedHash: exportedHash ?? this.exportedHash,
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
  };
}
