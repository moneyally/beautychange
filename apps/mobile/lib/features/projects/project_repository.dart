import 'dart:convert';
import 'dart:io';

import 'package:beautychange/core/db/app_database.dart';
import 'package:beautychange/core/storage/app_dirs.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:beautychange/features/projects/project_thumbs.dart';
import 'package:drift/drift.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 휴지통의 프로젝트와 완전히 지워지는 시각.
typedef TrashedProject = ({Project project, DateTime purgeAt});

/// 편집 프로젝트 저장소 (설계서 14.1, ADR 0028). 원본은 앱 안 DB 의 projects 표.
/// 지우기 = 휴지통(deleted_at 표시) → [trashDays] 일 안에 되살릴 수 있고, 지나면 목록을 읽을 때 지운다.
/// 그때 원본 사진도 지운다. 단, 다른 프로젝트(휴지통 포함)가 같은 사진을 쓰고 있으면 남긴다. 썸네일은 늘 지운다.
class ProjectRepository {
  new(this._db, this._sources, [this._thumbs]);

  final AppDatabase _db;

  /// 앱이 복사해 둔 원본 사진 폴더 (AppDirs.sources). 이 안의 파일만 지운다.
  final Future<Directory> Function() _sources;

  /// 작업 카드 썸네일 폴더 (AppDirs.thumbs).
  final Future<Directory> Function()? _thumbs;

  static const trashDays = 30;

  static const _folder = 'sources';
  Future<String> get _root async => (await _sources()).parent.path;

  /// 적힌 원본 경로 → 지금 경로 (DB 엔 앱 폴더 기준으로만 적는다, [AppDirs.toStored]).
  static String _live(String root, String stored) =>
      AppDirs.fromStored(root, stored, folder: _folder);

  static Project _project(ProjectRow r, String root) => Project(
    id: r.id,
    name: r.name,
    sourcePath: _live(root, r.sourcePath),
    stack: EditStack.fromJson(jsonDecode(r.stackJson) as Map<String, Object?>),
    createdAt: DateTime.fromMillisecondsSinceEpoch(r.createdAt, isUtc: true),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(r.updatedAt, isUtc: true),
    exportedHash: r.exportedHash,
    exportedKey: r.exportedKey,
  );

  /// 읽지 못하는 편집 기록은 목록에서만 뺀다. 줄은 남겨 두어 나중에 고칠 수 있게 한다.
  static List<Project> _readable(Iterable<ProjectRow> rows, String root) => [
    for (final r in rows) ?_tryProject(r, root),
  ];

  static Project? _tryProject(ProjectRow r, String root) {
    try {
      return _project(r, root);
    } on Object {
      return null;
    }
  }

  /// 살아 있는 프로젝트, 최근에 고친 것 먼저.
  Future<List<Project>> list() async {
    await _purgeTrash();
    final rows =
        await (_db.select(_db.projects)
              ..where((t) => t.deletedAt.isNull())
              ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]))
            .get();
    return _readable(rows, await _root);
  }

  /// 휴지통, 최근에 지운 것 먼저. purgeAt 에 완전히 지워진다.
  Future<List<TrashedProject>> trash() async {
    await _purgeTrash();
    final rows =
        await (_db.select(_db.projects)
              ..where((t) => t.deletedAt.isNotNull())
              ..orderBy([(t) => OrderingTerm.desc(t.deletedAt)]))
            .get();
    final root = await _root;
    return [
      for (final r in rows)
        if (_tryProject(r, root) case final p?)
          (
            project: p,
            purgeAt: DateTime.fromMillisecondsSinceEpoch(
              r.deletedAt!,
              isUtc: true,
            ).add(const Duration(days: trashDays)),
          ),
    ];
  }

  Future<Project?> find(String id) async {
    final row = await (_db.select(
      _db.projects,
    )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).getSingleOrNull();
    return row == null ? null : _project(row, await _root);
  }

  /// 저장 (새로 넣기 또는 덮어쓰기). 휴지통 표시는 건드리지 않는다 — 되살리기는 [restore] 로만.
  Future<void> save(Project p) async {
    final root = await _root;
    await _db
        .into(_db.projects)
        .insertOnConflictUpdate(
          ProjectsCompanion.insert(
            id: p.id,
            name: Value(p.name),
            sourcePath: AppDirs.toStored(root, p.sourcePath, folder: _folder),
            stackJson: jsonEncode(p.stack.toJson()),
            createdAt: p.createdAt.toUtc().millisecondsSinceEpoch,
            updatedAt: p.updatedAt.toUtc().millisecondsSinceEpoch,
            exportedHash: Value(p.exportedHash),
            exportedKey: Value(p.exportedKey),
          ),
        );
  }

  /// 내 스티커 [id] 를 붙인 작업이 있나 (휴지통 포함).
  Future<bool> usesSticker(String id) async {
    final row =
        await (_db.select(_db.projects)
              ..where((t) => t.stackJson.contains('"$id"'))
              ..limit(1))
            .getSingleOrNull();
    return row != null;
  }

  /// 휴지통으로.
  Future<void> delete(String id) async {
    await (_db.update(_db.projects)..where((t) => t.id.equals(id) & t.deletedAt.isNull())).write(
      ProjectsCompanion(deletedAt: Value(DateTime.now().toUtc().millisecondsSinceEpoch)),
    );
  }

  /// 휴지통에서 되살린다.
  Future<void> restore(String id) async {
    await (_db.update(
      _db.projects,
    )..where((t) => t.id.equals(id))).write(const ProjectsCompanion(deletedAt: Value(null)));
  }

  Future<void> _purgeTrash() async {
    final cutoff = DateTime.now()
        .toUtc()
        .subtract(const Duration(days: trashDays))
        .millisecondsSinceEpoch;
    final root = await _root;
    var gone = const <String>[];
    final orphans = await _db.transaction(() async {
      final expired = await (_db.select(
        _db.projects,
      )..where((t) => t.deletedAt.isSmallerThanValue(cutoff))).get();
      if (expired.isEmpty) return const <String>{};
      gone = [for (final r in expired) r.id];
      await (_db.delete(
        _db.projects,
      )..where((t) => t.id.isIn([for (final r in expired) r.id]))).go();
      final paths = {for (final r in expired) _live(root, r.sourcePath)};
      // 남은 프로젝트(휴지통 포함)가 쓰는 사진은 지우지 않는다.
      // 예전에 통째로 적은 줄도 있어서 지금 경로로 바꾼 뒤 견준다.
      final still = await (_db.selectOnly(_db.projects)..addColumns([_db.projects.sourcePath]))
          .map((r) => _live(root, r.read(_db.projects.sourcePath)!))
          .get();
      return paths.difference(still.toSet());
    });
    if (gone.isNotEmpty && _thumbs != null) {
      try {
        await ProjectThumbs.forget(await _thumbs(), gone);
      } on FileSystemException {
        // 썸네일은 앱 저장 공간만 조금 차지한다.
      }
    }
    if (orphans.isEmpty) return;
    final sources = (await _sources()).absolute.path;
    for (final src in orphans) {
      final file = File(src).absolute;
      if (!file.path.startsWith('$sources/')) continue;
      try {
        if (file.existsSync()) await file.delete();
      } on FileSystemException {
        // 남은 파일은 앱 저장 공간에서만 차지한다. 다음에 다시 시도하지 않는다.
      }
    }
  }
}

final projectRepositoryProvider = Provider<ProjectRepository>(
  (ref) => ProjectRepository(
    ref.watch(appDatabaseProvider),
    () async => await (await ref.read(appDirsProvider.future)).sources,
    () async => await (await ref.read(appDirsProvider.future)).thumbs,
  ),
);

class ProjectsNotifier extends AsyncNotifier<List<Project>> {
  @override
  Future<List<Project>> build() => ref.watch(projectRepositoryProvider).list();

  Future<void> save(Project p) async {
    await ref.read(projectRepositoryProvider).save(p);
    ref.invalidateSelf();
  }

  Future<void> delete(String id) async {
    await ref.read(projectRepositoryProvider).delete(id);
    ref
      ..invalidateSelf()
      ..invalidate(projectTrashProvider);
  }

  Future<void> restore(String id) async {
    await ref.read(projectRepositoryProvider).restore(id);
    ref
      ..invalidateSelf()
      ..invalidate(projectTrashProvider);
  }
}

final projectsProvider = AsyncNotifierProvider<ProjectsNotifier, List<Project>>(
  ProjectsNotifier.new,
);

/// 휴지통 (최근 삭제). 지우거나 되살리면 다시 읽는다.
final projectTrashProvider = FutureProvider<List<TrashedProject>>(
  (ref) => ref.watch(projectRepositoryProvider).trash(),
);
