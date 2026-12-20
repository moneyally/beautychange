import 'dart:convert';
import 'dart:io';

import 'package:beautychange/features/projects/project.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

abstract interface class ProjectRepository {
  Future<List<Project>> list();
  Future<Project?> find(String id);
  Future<void> save(Project project);
  Future<void> delete(String id);
}

/// 앱 문서 폴더의 projects/{id}.json. 설계서 14.1 의 Drift 스키마로 옮기기 전까지 쓰는 저장소다.
/// 쓰기는 임시 파일 → rename 으로 해서 중간에 꺼져도 파일이 깨지지 않게 한다.
/// 삭제는 projects/.trash 로 옮기고 [trashDays] 일이 지나면 목록을 읽을 때 지운다 (projectsDeleteBody).
/// 그때 원본 사진도 지운다. 단, 복제한 프로젝트가 같은 사진을 쓰고 있으면 남긴다.
class FileProjectRepository implements ProjectRepository {
  new([Future<Directory> Function()? root, Future<Directory> Function()? sources])
    : _root = root ?? _defaultRoot,
      _sources = sources ?? _defaultSources;

  final Future<Directory> Function() _root;

  /// 앱이 복사해 둔 원본 사진 폴더 (AppDirs.sources). 이 안의 파일만 지운다.
  final Future<Directory> Function() _sources;

  static const trashDays = 30;

  static Future<Directory> _defaultRoot() async =>
      Directory('${(await getApplicationDocumentsDirectory()).path}/projects');

  static Future<Directory> _defaultSources() async =>
      Directory('${(await getApplicationSupportDirectory()).path}/sources');

  Future<Directory> _dir() async => await (await _root()).create(recursive: true);

  Future<Directory> _trash() async => await Directory('${(await _dir()).path}/.trash').create();

  Future<void> _purgeTrash() async {
    final cutoff = DateTime.now().subtract(const Duration(days: trashDays));
    final orphans = <String>{};
    await for (final f in (await _trash()).list()) {
      if (f is File && f.statSync().modified.isBefore(cutoff)) {
        if (await _sourceOf(f) case final src?) orphans.add(src);
        await f.delete();
      }
    }
    if (orphans.isEmpty) return;
    // 아직 남은 프로젝트(휴지통 포함)가 쓰는 사진은 지우지 않는다.
    for (final dir in [await _dir(), await _trash()]) {
      await for (final f in dir.list()) {
        if (f is File && f.path.endsWith('.json')) orphans.remove(await _sourceOf(f));
      }
    }
    final root = (await _sources()).absolute.path;
    for (final src in orphans) {
      final file = File(src).absolute;
      if (!file.path.startsWith('$root/')) continue;
      try {
        if (file.existsSync()) await file.delete();
      } on FileSystemException {
        // 다음 정리 때 다시 시도하지 않는다. 남은 파일은 앱 저장 공간에서만 차지한다.
      }
    }
  }

  static Future<String?> _sourceOf(File f) async {
    try {
      final j = jsonDecode(await f.readAsString()) as Map<String, Object?>;
      return j['sourcePath'] as String?;
    } on Object {
      return null;
    }
  }

  @override
  Future<List<Project>> list() async {
    await _purgeTrash();
    final dir = await _dir();
    final out = <Project>[];
    await for (final f in dir.list()) {
      if (f is! File || !f.path.endsWith('.json')) continue;
      try {
        out.add(Project.fromJson(jsonDecode(await f.readAsString()) as Map<String, Object?>));
      } on Object {
        // 읽지 못하는 파일은 건너뛴다. 지우지 않고 남겨 두어 나중에 복구할 수 있게 한다.
      }
    }
    return out..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  }

  @override
  Future<Project?> find(String id) async {
    final f = File('${(await _dir()).path}/$id.json');
    if (!f.existsSync()) return null;
    return Project.fromJson(jsonDecode(await f.readAsString()) as Map<String, Object?>);
  }

  @override
  Future<void> save(Project project) async {
    final dir = await _dir();
    final tmp = File('${dir.path}/${project.id}.json.tmp');
    await tmp.writeAsString(jsonEncode(project.toJson()), flush: true);
    await tmp.rename('${dir.path}/${project.id}.json');
  }

  @override
  Future<void> delete(String id) async {
    final f = File('${(await _dir()).path}/$id.json');
    if (!f.existsSync()) return;
    final moved = await f.rename('${(await _trash()).path}/$id.json');
    // 수정 시각이 휴지통에 들어간 날이 되도록 갱신한다 (30일 계산 기준).
    await moved.setLastModified(DateTime.now());
  }
}

class InMemoryProjectRepository implements ProjectRepository {
  final Map<String, Project> _items = {};

  @override
  Future<List<Project>> list() async =>
      _items.values.toList()..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

  @override
  Future<Project?> find(String id) async => _items[id];

  @override
  Future<void> save(Project project) async => _items[project.id] = project;

  @override
  Future<void> delete(String id) async => _items.remove(id);
}

final projectRepositoryProvider = Provider<ProjectRepository>((ref) => FileProjectRepository());

class ProjectsNotifier extends AsyncNotifier<List<Project>> {
  @override
  Future<List<Project>> build() => ref.watch(projectRepositoryProvider).list();

  Future<void> save(Project p) async {
    await ref.read(projectRepositoryProvider).save(p);
    ref.invalidateSelf();
  }

  Future<void> delete(String id) async {
    await ref.read(projectRepositoryProvider).delete(id);
    ref.invalidateSelf();
  }
}

final projectsProvider = AsyncNotifierProvider<ProjectsNotifier, List<Project>>(
  ProjectsNotifier.new,
);
