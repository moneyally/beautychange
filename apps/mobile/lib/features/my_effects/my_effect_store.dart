import 'dart:convert';

import 'package:beautychange/core/db/app_database.dart';
import 'package:drift/drift.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 내 효과 DB 읽고 쓰기 (ADR 0059). 기기 안에만 있고, 계정도 개수 제한도 없다.
class MyEffectStore {
  new(this._db);

  final AppDatabase _db;

  /// 새로 만든 것이 앞.
  Future<List<SavedLook>> list() async {
    final rows = await (_db.select(
      _db.myEffects,
    )..orderBy([(t) => OrderingTerm.desc(t.createdAt), (t) => OrderingTerm.desc(t.id)])).get();
    return [for (final r in rows) ?_read(r)];
  }

  /// 읽지 못하는 줄은 목록에서만 뺀다 (줄은 남겨 둔다 — 앱을 올리면 다시 보인다).
  static SavedLook? _read(MyEffectRow r) {
    try {
      return SavedLook.fromJson(
        jsonDecode(r.effectJson) as Map<String, Object?>,
        id: r.id,
        name: r.name,
      );
    } on Object {
      return null;
    }
  }

  Future<void> add(SavedLook e, {required DateTime at}) => _db
      .into(_db.myEffects)
      .insertOnConflictUpdate(
        MyEffectsCompanion.insert(
          id: e.id,
          name: e.name,
          effectJson: jsonEncode(e.toJson()),
          createdAt: at.toUtc().millisecondsSinceEpoch,
        ),
      );

  /// 이름·값만 바꾼다. 만든 때는 그대로라 띠에서 자리가 안 바뀐다.
  Future<void> update(SavedLook e) => (_db.update(_db.myEffects)..where((t) => t.id.equals(e.id)))
      .write(MyEffectsCompanion(name: Value(e.name), effectJson: Value(jsonEncode(e.toJson()))));

  /// 지우고, 되돌릴 수 있게 지운 줄을 돌려준다.
  Future<MyEffectRow?> delete(String id) => _db.transaction(() async {
    final row = await (_db.select(_db.myEffects)..where((t) => t.id.equals(id))).getSingleOrNull();
    await (_db.delete(_db.myEffects)..where((t) => t.id.equals(id))).go();
    return row;
  });

  Future<void> restore(MyEffectRow row) => _db.into(_db.myEffects).insertOnConflictUpdate(row);
}

final myEffectStoreProvider = Provider<MyEffectStore>(
  (ref) => MyEffectStore(ref.watch(appDatabaseProvider)),
);

/// 저장해 둔 내 효과들 (새것이 앞).
class MyEffects extends AsyncNotifier<List<SavedLook>> {
  MyEffectStore get _store => ref.read(myEffectStoreProvider);

  @override
  Future<List<SavedLook>> build() => ref.watch(myEffectStoreProvider).list();

  Future<void> _reload() async {
    final next = await _store.list();
    if (ref.mounted) state = AsyncData(next);
  }

  Future<void> add(SavedLook e) async {
    await _store.add(e, at: DateTime.now());
    await _reload();
  }

  Future<void> save(SavedLook e) async {
    await _store.update(e);
    await _reload();
  }

  /// 이름만 바꾼다. 막대로 바꾼 값은 그 사이 저장됐을 수 있어 지금 줄에서 고친다.
  Future<void> rename(String id, String name) async {
    final now = (await _store.list()).where((x) => x.id == id).firstOrNull;
    if (now != null) await save(now.copyWith(name: name));
  }

  /// 지우기. 돌려준 함수를 부르면 그대로 되살아난다 (자리도 그대로).
  Future<Future<void> Function()> delete(String id) async {
    final row = await _store.delete(id);
    await _reload();
    return () async {
      if (row == null) return;
      await _store.restore(row);
      await _reload();
    };
  }
}

final myEffectsProvider = AsyncNotifierProvider<MyEffects, List<SavedLook>>(MyEffects.new);
