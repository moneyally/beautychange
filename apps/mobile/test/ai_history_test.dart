// AI 보관함 상태 (AiHistory): 크레딧을 쓴 사진이 저절로 사라지거나 목록에서 빠지지 않는다.
import 'dart:async';
import 'dart:io';

import 'package:beautychange/core/db/app_database.dart';
import 'package:beautychange/core/storage/app_dirs.dart';
import 'package:beautychange/features/ai/ai_history.dart';
import 'package:drift/drift.dart' show DatabaseConnection, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// 적기를 [hold] 가 열릴 때까지 붙잡는 저장소.
class _SlowStore extends AiHistoryStore {
  new(super._db, super._dirs);

  final hold = <String, Completer<void>>{};

  @override
  Future<void> put(AiHistoryEntry e) async {
    await hold[e.jobId]?.future;
    await super.put(e);
  }
}

void main() {
  late AppDatabase db;
  late Directory dir;
  late _SlowStore store;

  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
    dir = Directory.systemTemp.createTempSync('bc_history');
    store = _SlowStore(db, () async => AppDirs(dir));
  });
  tearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });

  ProviderContainer box(List<AiHistoryEntry> seed) {
    final c = ProviderContainer(
      overrides: [
        aiHistoryStoreProvider.overrideWithValue(store),
        aiHistorySeedProvider.overrideWithValue(seed),
        appDirsProvider.overrideWith((ref) async => AppDirs(dir)),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  test('100개가 넘어도 오래된 사진을 지우지 않는다', () async {
    final old = File('${dir.path}/ai_results/j0_0.png')
      ..createSync(recursive: true)
      ..writeAsStringSync('x');
    final seed = [
      for (var i = 100; i >= 0; i--)
        AiHistoryEntry(
          jobId: 'j$i',
          template: 't',
          createdAt: DateTime.utc(2026).add(Duration(hours: i)),
          paths: i == 0 ? [old.path] : const [],
          status: 'done',
        ),
    ];
    for (final e in seed) {
      await store.put(e);
    }
    final c = box(seed);
    await c.read(aiHistoryProvider.notifier).started('new', 't');
    expect(c.read(aiHistoryProvider), hasLength(102));
    expect(old.existsSync(), isTrue);
    expect(await store.load(), hasLength(102));
  });

  test('한 작업을 적는 사이 새 작업이 시작돼도 둘 다 남는다', () async {
    final a = AiHistoryEntry(jobId: 'a', template: 't', createdAt: DateTime.utc(2026));
    final c = box([a]);
    final history = c.read(aiHistoryProvider.notifier);
    store.hold['a'] = Completer();
    final ending = history.markStatus('a', 'failed');
    await history.started('b', 't');
    store.hold['a']!.complete();
    await ending;
    expect(
      [for (final e in c.read(aiHistoryProvider)) (e.jobId, e.status)],
      [('b', 'pending'), ('a', 'failed')],
    );
  });
}
