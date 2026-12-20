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
class FileProjectRepository implements ProjectRepository {
  new([Future<Directory> Function()? root]) : _root = root ?? _defaultRoot;

  final Future<Directory> Function() _root;

  static const trashDays = 30;

  static Future<Directory> _defaultRoot() async =>
      Directory('${(await getApplicationDocumentsDirectory()).path}/projects');

  Future<Directory> _dir() async => await (await _root()).create(recursive: true);

  Future<Directory> _trash() async => await Directory('${(await _dir()).path}/.trash').create();

  Future<void> _purgeTrash() async {
    final cutoff = DateTime.now().subtract(const Duration(days: trashDays));
    await for (final f in (await _trash()).list()) {
      if (f is File && f.statSync().modified.isBefore(cutoff)) await f.delete();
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
