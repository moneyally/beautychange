import 'dart:convert';

import 'package:beautychange/core/db/app_database.dart';
import 'package:drift/drift.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 내 보정 DB 읽고 쓰기 (ADR 0040). 기기 안에만 있고, 개수 제한도 유료도 없다.
class PresetStore {
  new(this._db);

  final AppDatabase _db;

  /// 만든 순서 (새로 만든 것이 앞). 쓸 때마다 자리를 바꾸지 않는다 — 늘 같은 자리에 있어야 손이 기억한다.
  Future<List<BeautyPreset>> list() async {
    final rows = await (_db.select(
      _db.presets,
    )..orderBy([(t) => OrderingTerm.desc(t.createdAt), (t) => OrderingTerm.desc(t.id)])).get();
    return [for (final r in rows) ?_read(r)];
  }

  /// 읽지 못하는 줄은 목록에서만 뺀다 (줄은 남겨 둔다 — 나중에 고칠 수 있게).
  static BeautyPreset? _read(PresetRow r) {
    try {
      final p = BeautyPreset.fromJson(jsonDecode(r.presetJson) as Map<String, Object?>);
      return BeautyPreset(id: r.id, name: r.name, values: p.values);
    } on Object {
      return null;
    }
  }

  Future<void> add(BeautyPreset p, {required DateTime at}) => _db
      .into(_db.presets)
      .insertOnConflictUpdate(
        PresetsCompanion.insert(
          id: p.id,
          name: p.name,
          presetJson: jsonEncode(p.toJson()),
          createdAt: at.toUtc().millisecondsSinceEpoch,
        ),
      );

  Future<void> rename(String id, String name) => (_db.update(
    _db.presets,
  )..where((t) => t.id.equals(id))).write(PresetsCompanion(name: Value(name)));

  /// 지우고, 되돌릴 수 있게 지운 줄을 돌려준다.
  Future<PresetRow?> delete(String id) => _db.transaction(() async {
    final row = await (_db.select(_db.presets)..where((t) => t.id.equals(id))).getSingleOrNull();
    await (_db.delete(_db.presets)..where((t) => t.id.equals(id))).go();
    return row;
  });

  Future<void> restore(PresetRow row) => _db.into(_db.presets).insertOnConflictUpdate(row);
}

final presetStoreProvider = Provider<PresetStore>(
  (ref) => PresetStore(ref.watch(appDatabaseProvider)),
);

/// 저장해 둔 내 보정들.
class Presets extends AsyncNotifier<List<BeautyPreset>> {
  PresetStore get _store => ref.read(presetStoreProvider);

  @override
  Future<List<BeautyPreset>> build() => ref.watch(presetStoreProvider).list();

  Future<void> _reload() async {
    final next = await _store.list();
    if (ref.mounted) state = AsyncData(next);
  }

  Future<void> add(BeautyPreset p) async {
    await _store.add(p, at: DateTime.now());
    await _reload();
  }

  Future<void> rename(String id, String name) async {
    await _store.rename(id, name);
    await _reload();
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

final presetsProvider = AsyncNotifierProvider<Presets, List<BeautyPreset>>(Presets.new);
