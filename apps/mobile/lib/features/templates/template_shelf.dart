import 'dart:async';
import 'dart:math' as math;

import 'package:beautychange/core/db/app_database.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 템플릿 탭의 한 칸 열쇠: AI 템플릿은 `ai:<id>`, 필터는 `f:<id>` (같은 낱말이 겹치지 않게).
String aiKey(String id) => 'ai:$id';
String filterKey(String id) => 'f:$id';

/// 기기에 남기는 템플릿 즐겨찾기(AI)와 최근 쓴 것(AI·필터). 필터 즐겨찾기는 카메라 ☆ 와 같은
/// [AppSettings.favoriteFilters] 를 쓴다 — 어디서 별을 눌러도 같은 별.
@immutable
class TemplateShelfState {
  const new({this.favorites = const [], this.recent = const []});

  /// AI 템플릿 즐겨찾기 (`ai:<id>`, 최근에 넣은 것 먼저).
  final List<String> favorites;

  /// 최근 '사용'을 누른 것 (열쇠, 최근 것 먼저, [TemplateShelf.recentMax] 개까지).
  final List<String> recent;
}

/// 별·최근 DB 읽고 쓰기 (ADR 0028). 한 줄 = 열쇠 하나, 별 단 시각·마지막으로 쓴 시각.
class TemplateMarkStore {
  new(this._db, {int Function()? now}) : _now = now ?? _wallClock;

  final AppDatabase _db;
  final int Function() _now;
  int _last = 0;

  static int _wallClock() => DateTime.now().toUtc().millisecondsSinceEpoch;

  /// 같은 밀리초에 두 번 눌러도 순서가 어긋나지 않게 늘 커지는 시각.
  int _stamp() => _last = math.max(_now(), _last + 1);

  Future<TemplateShelfState> load() async {
    final rows = await _db.select(_db.templateMarks).get();
    _last = rows.fold(_last, (m, r) => math.max(m, math.max(r.favoriteAt ?? 0, r.usedAt ?? 0)));
    List<String> by(int? Function(TemplateMarkRow) at) {
      final hits = [
        for (final r in rows)
          if (at(r) != null) r,
      ]..sort((a, b) => at(b)!.compareTo(at(a)!));
      return [for (final r in hits) r.key];
    }

    return TemplateShelfState(
      favorites: by((r) => r.favoriteAt),
      recent: by((r) => r.usedAt).take(TemplateShelf.recentMax).toList(),
    );
  }

  Future<void> setFavorite(String key, {required bool on}) => _db.transaction(() async {
    await _db
        .into(_db.templateMarks)
        .insert(
          TemplateMarksCompanion.insert(key: key, favoriteAt: Value(on ? _stamp() : null)),
          onConflict: DoUpdate(
            (_) => TemplateMarksCompanion(favoriteAt: Value(on ? _stamp() : null)),
          ),
        );
    await _sweep();
  });

  /// 쓴 시각을 남기고, [keep] 개를 넘는 오래된 '최근'은 지운다.
  Future<void> used(String key, {required int keep}) => _db.transaction(() async {
    final at = _stamp();
    await _db
        .into(_db.templateMarks)
        .insert(
          TemplateMarksCompanion.insert(key: key, usedAt: Value(at)),
          onConflict: DoUpdate((_) => TemplateMarksCompanion(usedAt: Value(at))),
        );
    final old =
        await (_db.select(_db.templateMarks)
              ..where((t) => t.usedAt.isNotNull())
              ..orderBy([(t) => OrderingTerm.desc(t.usedAt)])
              ..limit(1 << 30, offset: keep))
            .get();
    if (old.isNotEmpty) {
      await (_db.update(_db.templateMarks)..where((t) => t.key.isIn([for (final r in old) r.key])))
          .write(const TemplateMarksCompanion(usedAt: Value(null)));
    }
    await _sweep();
  });

  /// 별도 없고 최근에도 없는 줄은 지운다.
  Future<void> _sweep() async {
    await (_db.delete(
      _db.templateMarks,
    )..where((t) => t.favoriteAt.isNull() & t.usedAt.isNull())).go();
  }
}

final templateMarkStoreProvider = Provider<TemplateMarkStore>(
  (ref) => TemplateMarkStore(ref.watch(appDatabaseProvider)),
);

/// 앱을 켤 때 DB 에서 읽어 둔 별·최근 (bootstrap 이 첫 화면 전에 넣는다).
final templateShelfSeedProvider = Provider<TemplateShelfState>((ref) => const TemplateShelfState());

class TemplateShelf extends Notifier<TemplateShelfState> {
  static const recentMax = 24;

  TemplateMarkStore get _store => ref.read(templateMarkStoreProvider);

  @override
  TemplateShelfState build() => ref.watch(templateShelfSeedProvider);

  /// 별 상태. 필터는 앱 설정의 필터 즐겨찾기.
  bool isFavorite(String key) => key.startsWith('f:')
      ? ref.read(appSettingsProvider).favoriteFilters.contains(key.substring(2))
      : state.favorites.contains(key);

  void toggleFavorite(String key) {
    if (key.startsWith('f:')) {
      ref.read(appSettingsProvider.notifier).toggleFavorite(key.substring(2));
      ref.notifyListeners();
      return;
    }
    final favs = [...state.favorites];
    final on = !favs.contains(key);
    on ? favs.insert(0, key) : favs.remove(key);
    state = TemplateShelfState(favorites: favs, recent: state.recent);
    unawaited(_store.setFavorite(key, on: on));
  }

  /// '사용'을 눌렀을 때. 맨 앞으로, 상한을 넘으면 오래된 것부터 버린다.
  void used(String key) {
    final recent = [key, ...state.recent.where((k) => k != key)].take(recentMax).toList();
    state = TemplateShelfState(favorites: state.favorites, recent: recent);
    unawaited(_store.used(key, keep: recentMax));
  }
}

final templateShelfProvider = NotifierProvider<TemplateShelf, TemplateShelfState>(
  TemplateShelf.new,
);
