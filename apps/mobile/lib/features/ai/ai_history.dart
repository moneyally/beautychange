import 'dart:io';

import 'package:beautychange/core/db/app_database.dart';
import 'package:beautychange/core/storage/app_dirs.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 만든 결과 하나 (앱 안 보관함). 서버는 보관 시간이 지나면 지우므로 결과는 받는 즉시 여기 둔다.
@immutable
class AiHistoryEntry {
  const new({
    required this.jobId,
    required this.template,
    required this.createdAt,
    this.paths = const [],
    this.status = 'pending',
  });

  final String jobId;
  final String template;
  final DateTime createdAt;

  /// 앱 폴더의 결과 파일.
  final List<String> paths;

  /// pending | done | failed | blocked | expired | missing (지금 계정으로는 서버에서 못 찾는다)
  final String status;

  bool get pending => status == 'pending';

  AiHistoryEntry copyWith({List<String>? paths, String? status}) => AiHistoryEntry(
    jobId: jobId,
    template: template,
    createdAt: createdAt,
    paths: paths ?? this.paths,
    status: status ?? this.status,
  );
}

/// 보관함 DB 읽고 쓰기 (ADR 0028). 사진 파일은 앱 폴더 ai_results/, 목록은 앱 안 DB.
class AiHistoryStore {
  const new(this._db, this._dirs);

  final AppDatabase _db;
  final Future<AppDirs> Function() _dirs;

  /// 최근 것 먼저.
  Future<List<AiHistoryEntry>> load() async {
    final jobs = await (_db.select(
      _db.aiJobs,
    )..orderBy([(t) => OrderingTerm.desc(t.createdAt), (t) => OrderingTerm.desc(t.jobId)])).get();
    final images = await (_db.select(
      _db.aiJobImages,
    )..orderBy([(t) => OrderingTerm.asc(t.position)])).get();
    final root = (await _dirs()).root.path;
    final byJob = <String, List<String>>{};
    for (final i in images) {
      (byJob[i.jobId] ??= []).add(AppDirs.fromStored(root, i.path, folder: AppDirs.aiResults));
    }
    return [
      for (final j in jobs)
        AiHistoryEntry(
          jobId: j.jobId,
          template: j.template,
          createdAt: DateTime.fromMillisecondsSinceEpoch(j.createdAt, isUtc: true),
          paths: byJob[j.jobId] ?? const [],
          status: j.status,
        ),
    ];
  }

  Future<void> put(AiHistoryEntry e) async {
    final root = (await _dirs()).root.path;
    await _db.transaction(() async {
      await _db
          .into(_db.aiJobs)
          .insertOnConflictUpdate(
            AiJobsCompanion.insert(
              jobId: e.jobId,
              template: e.template,
              createdAt: e.createdAt.toUtc().millisecondsSinceEpoch,
              status: e.status,
            ),
          );
      await (_db.delete(_db.aiJobImages)..where((t) => t.jobId.equals(e.jobId))).go();
      for (var i = 0; i < e.paths.length; i++) {
        await _db
            .into(_db.aiJobImages)
            .insert(
              AiJobImagesCompanion.insert(
                jobId: e.jobId,
                position: i,
                path: AppDirs.toStored(root, e.paths[i], folder: AppDirs.aiResults),
              ),
            );
      }
    });
  }

  /// 작업을 지운다 (사진 줄은 외래 키로 같이 지워진다).
  Future<void> remove(Iterable<String> jobIds) async {
    final ids = jobIds.toList();
    if (ids.isEmpty) return;
    await (_db.delete(_db.aiJobs)..where((t) => t.jobId.isIn(ids))).go();
  }
}

final aiHistoryStoreProvider = Provider<AiHistoryStore>(
  (ref) => AiHistoryStore(ref.watch(appDatabaseProvider), () => ref.read(appDirsProvider.future)),
);

/// 앱을 켤 때 DB 에서 읽어 둔 보관함 (bootstrap 이 첫 화면 전에 넣는다 — 빈 목록이 잠깐 보이지 않게).
final aiHistorySeedProvider = Provider<List<AiHistoryEntry>>((ref) => const []);

/// 결과 보관함. 크레딧을 쓴 사진이라 오래됐다고 저절로 지우지 않는다. 화면은 이 목록을 바로 보고, 바뀔 때마다 DB 에 그대로 쓴다.
class AiHistory extends Notifier<List<AiHistoryEntry>> {
  AiHistoryStore get _store => ref.read(aiHistoryStoreProvider);

  @override
  List<AiHistoryEntry> build() => ref.watch(aiHistorySeedProvider);

  static Future<void> _deleteFiles(Iterable<String> paths) async {
    for (final p in paths) {
      final f = File(p);
      if (f.existsSync()) await f.delete();
    }
  }

  /// 만들기를 보냈을 때. 같은 작업이면 다시 넣지 않는다 (같은 요청 두 번).
  Future<void> started(String jobId, String template) async {
    if (state.any((e) => e.jobId == jobId)) return;
    final e = AiHistoryEntry(jobId: jobId, template: template, createdAt: DateTime.now().toUtc());
    await _store.put(e);
    state = [e, ...state];
  }

  /// 결과를 받아 앱 폴더에 저장한다.
  Future<AiHistoryEntry> finished(String jobId, List<Uint8List> images) async {
    final dirs = await ref.read(appDirsProvider.future);
    final dir = await Directory('${dirs.root.path}/${AppDirs.aiResults}').create(recursive: true);
    final paths = <String>[];
    for (var i = 0; i < images.length; i++) {
      final f = File('${dir.path}/${jobId}_$i.png');
      await f.writeAsBytes(images[i], flush: true);
      paths.add(f.path);
    }
    return await _update(jobId, (e) => e.copyWith(paths: paths, status: 'done'));
  }

  Future<AiHistoryEntry> markStatus(String jobId, String status) async =>
      await _update(jobId, (e) => e.copyWith(status: status));

  /// 지금 계정으로는 서버에서 못 찾는 작업 (로그아웃·다른 계정). 보관함에 있던 것만 표시한다.
  /// 만든 계정으로 다시 로그인하면 이어서 받을 수 있어 끝난 것으로 치지 않는다.
  Future<AiHistoryEntry> markMissing(String jobId) async => state.any((e) => e.jobId == jobId)
      ? await markStatus(jobId, 'missing')
      : AiHistoryEntry(
          jobId: jobId,
          template: '',
          createdAt: DateTime.now().toUtc(),
          status: 'missing',
        );

  Future<AiHistoryEntry> _update(String jobId, AiHistoryEntry Function(AiHistoryEntry) f) async {
    final i = state.indexWhere((e) => e.jobId == jobId);
    final base = i < 0
        ? AiHistoryEntry(jobId: jobId, template: '', createdAt: DateTime.now().toUtc())
        : state[i];
    final updated = f(base);
    await _store.put(updated);
    // 적는 사이에 다른 작업이 끼어들 수 있어 자리를 다시 찾는다.
    state = state.any((e) => e.jobId == jobId)
        ? [
            for (final e in state)
              if (e.jobId == jobId) updated else e,
          ]
        : [updated, ...state];
    return updated;
  }

  /// 결과 한 장을 숨긴다 (신고한 장, ADR 0022): 파일을 지우고 목록에서 뺀다. 다른 장은 그대로.
  /// 장이 하나도 안 남으면 기록째 지운다.
  Future<void> hideResult(String jobId, String path) async {
    final e = state.where((e) => e.jobId == jobId).firstOrNull;
    if (e == null) return;
    await _deleteFiles([path]);
    final rest = [
      for (final p in e.paths)
        if (p != path) p,
    ];
    if (rest.isEmpty) {
      await remove(jobId);
    } else {
      await _update(jobId, (x) => x.copyWith(paths: rest));
    }
  }

  Future<void> remove(String jobId) async {
    final e = state.where((e) => e.jobId == jobId).firstOrNull;
    if (e == null) return;
    await _store.remove([jobId]);
    state = [
      for (final x in state)
        if (x.jobId != jobId) x,
    ];
    await _deleteFiles(e.paths);
  }
}

final aiHistoryProvider = NotifierProvider<AiHistory, List<AiHistoryEntry>>(AiHistory.new);

/// 결과 파일 이름(`{jobId}_{n}.png`)에서 서버 결과 번호 n. 숨긴 장이 있어도 번호가 어긋나지 않게 이름에서 읽는다.
int? aiResultIndexOf(String path) {
  final m = RegExp(r'[_-](\d+)\.png$').firstMatch(path);
  return m == null ? null : int.parse(m.group(1)!);
}
