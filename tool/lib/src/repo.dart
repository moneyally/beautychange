import 'dart:io';

import 'package:path/path.dart' as p;

/// 저장소 루트와 파일 입출력. 모든 경로는 루트 기준 상대 경로로 다룬다.
class Repo {
  new(this.root);

  /// [start] 에서 위로 올라가며 ssot/tools.yaml 이 있는 폴더를 찾는다.
  factory find([String? start]) {
    var dir = Directory(start ?? Directory.current.path).absolute;
    while (true) {
      if (File(p.join(dir.path, 'ssot', 'tools.yaml')).existsSync()) return Repo(dir.path);
      final parent = dir.parent;
      if (parent.path == dir.path) {
        throw StateError('저장소 루트를 찾지 못했어요 (ssot/tools.yaml 이 있는 폴더에서 실행하세요)');
      }
      dir = parent;
    }
  }

  final String root;

  String abs(String rel) => p.join(root, rel);

  bool exists(String rel) => File(abs(rel)).existsSync();

  String read(String rel) => File(abs(rel)).readAsStringSync();

  String? readOrNull(String rel) => exists(rel) ? read(rel) : null;

  List<int> readBytes(String rel) => File(abs(rel)).readAsBytesSync();

  void write(String rel, String content) {
    final f = File(abs(rel));
    f.parent.createSync(recursive: true);
    f.writeAsStringSync(content);
  }

  void writeBytes(String rel, List<int> bytes) {
    final f = File(abs(rel));
    f.parent.createSync(recursive: true);
    f.writeAsBytesSync(bytes);
  }

  List<String> list(String relDir, {String? extension}) {
    final d = Directory(abs(relDir));
    if (!d.existsSync()) return const [];
    return [
      for (final e in d.listSync())
        if (e is File && (extension == null || e.path.endsWith(extension)))
          p.relative(e.path, from: root),
    ]..sort();
  }
}

/// 검사 결과 모음. error 가 하나라도 있으면 종료 코드 1.
class Issues {
  final List<String> errors = [];
  final List<String> warnings = [];

  void error(String where, String message) => errors.add('$where: $message');
  void warn(String where, String message) => warnings.add('$where: $message');

  bool get ok => errors.isEmpty;
}
