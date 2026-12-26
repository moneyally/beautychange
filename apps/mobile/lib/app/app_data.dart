import 'dart:io';

import 'package:beautychange/core/db/app_database.dart';
import 'package:beautychange/core/storage/app_dirs.dart';
import 'package:beautychange/features/ai/ai_history.dart';
import 'package:beautychange/features/templates/template_shelf.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 켤 때 앱 안 DB 에서 읽어 둔 것. `reset` = 파일이 깨져서 옆으로 옮겨 두고 새로 시작했다.
typedef AppData = ({
  AppDatabase db,
  List<AiHistoryEntry> history,
  TemplateShelfState shelf,
  bool reset,
});

/// 앱 안 DB 를 열고 첫 화면에 필요한 목록을 읽는다. 어떤 오류가 나도 앱은 켜진다.
///
/// - 파일이 깨졌으면(`isBrokenDatabase`) 지우지 않고 이름만 바꿔 두고 새로 만든다.
/// - 그 밖의 오류(저장 공간 부족·잠깐 못 읽음)면 파일을 건드리지 않고 빈 목록으로 켠다 — 다음에 켤 때 다시 읽는다.
Future<AppData> openAppData({
  required AppDatabase Function() open,
  required Future<Directory> Function() folder,
}) async {
  Future<AppData> read(AppDatabase db, {required bool reset}) async {
    final history = await AiHistoryStore(db, () async => AppDirs(await folder())).load();
    return (db: db, history: history, shelf: await TemplateMarkStore(db).load(), reset: reset);
  }

  AppData empty(AppDatabase db, {required bool reset}) =>
      (db: db, history: const [], shelf: const TemplateShelfState(), reset: reset);

  final db = open();
  try {
    return await read(db, reset: false);
  } on Object catch (e) {
    if (!isBrokenDatabase(e)) return empty(db, reset: false);
  }
  try {
    await db.close();
  } on Object {
    // 깨진 파일이라 닫다가도 오류가 날 수 있다.
  }
  try {
    await _setAside(await folder());
  } on FileSystemException {
    return empty(open(), reset: false);
  }
  final fresh = open();
  try {
    return await read(fresh, reset: true);
  } on Object {
    return empty(fresh, reset: true);
  }
}

/// SQLite 가 '파일이 깨졌다'고 한 오류인가: SQLITE_CORRUPT 11, SQLITE_NOTADB 26 (https://sqlite.org/rescode.html).
/// DB 는 뒤 isolate 에서 돌아 오류가 글로만 올 수 있어 글에서 번호를 읽는다. 아래 8비트가 기본 번호다.
bool isBrokenDatabase(Object e) {
  final m = RegExp(r'SqliteException\((\d+)\)').firstMatch('$e');
  final code = m == null ? 0 : int.parse(m[1]!) & 0xff;
  return code == 11 || code == 26;
}

Future<void> _setAside(Directory dir) async {
  final stamp = DateTime.now().millisecondsSinceEpoch;
  for (final tail in ['', '-wal', '-shm']) {
    final f = File('${dir.path}/${AppDatabase.fileName}$tail');
    if (f.existsSync()) await f.rename('${dir.path}/broken_${stamp}_${AppDatabase.fileName}$tail');
  }
}

/// 이번에 켤 때 목록을 새로 만들었나 (한 번 알린다). bootstrap 이 넣는다.
final dataResetProvider = Provider<bool>((ref) => false);
