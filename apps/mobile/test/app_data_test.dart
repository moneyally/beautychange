// 앱을 켤 때 읽는 것이 깨졌어도 앱은 켜진다 (openAppData·SecureTokenStore.load).
import 'dart:io';

import 'package:beautychange/app/app_data.dart';
import 'package:beautychange/core/db/app_database.dart';
import 'package:beautychange/core/storage/app_dirs.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_history.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/test_app.dart';

void main() {
  late Directory dir;
  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    dir = Directory.systemTemp.createTempSync('bc_app_data');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  File file() => File('${dir.path}/${AppDatabase.fileName}');
  // 앱처럼 뒤 isolate 에서 돈다.
  AppDatabase open() => AppDatabase(NativeDatabase.createInBackground(file()));
  Future<AppData> load([AppDatabase Function()? how]) =>
      openAppData(open: how ?? open, folder: () async => dir);
  AiHistoryStore store(AppDatabase db) => AiHistoryStore(db, () async => AppDirs(dir));
  final entry = AiHistoryEntry(jobId: 'j1', template: 't', createdAt: DateTime.utc(2026));

  test('멀쩡하면 있던 목록 그대로', () async {
    final first = await load();
    await store(first.db).put(entry);
    await first.db.close();
    final again = await load();
    addTearDown(again.db.close);
    expect(again.reset, isFalse);
    expect(again.history.single.jobId, 'j1');
  });

  test('파일이 깨졌으면 지우지 않고 옮겨 두고 새로 시작한다', () async {
    file().writeAsStringSync('이건 DB 가 아니에요 ' * 400);
    final data = await load();
    addTearDown(data.db.close);
    expect(data.reset, isTrue);
    expect(data.history, isEmpty);
    final aside = dir.listSync().whereType<File>().where((f) => f.path.contains('/broken_'));
    expect(aside.single.readAsStringSync(), startsWith('이건 DB 가 아니에요'));
    // 새 목록은 진짜로 쓰인다.
    await store(data.db).put(entry);
    expect((await store(data.db).load()).single.jobId, 'j1');
  });

  test('깨진 것이 아니라 잠깐 못 연 것이면 파일을 건드리지 않고 빈 목록으로 켠다', () async {
    file().writeAsStringSync('남아 있어야 하는 파일');
    final data = await load(
      () => AppDatabase(NativeDatabase(File(dir.path))),
    );
    expect(data.reset, isFalse);
    expect(data.history, isEmpty);
    expect(file().readAsStringSync(), '남아 있어야 하는 파일');
    expect(dir.listSync(), hasLength(1));
  });

  testWidgets('새로 시작했으면 홈에서 한 번 알린다', (tester) async {
    await TestApp(extraOverrides: [dataResetProvider.overrideWithValue(true)]).pump(tester);
    expect(find.text(en.dataResetTitle), findsOneWidget);
    await tester.tap(find.text(en.commonDone));
    await tester.pumpAndSettle();
    expect(find.text(en.dataResetTitle), findsNothing);
  });

  group('보안 저장소', () {
    Future<SharedPreferences> prefs() async {
      SharedPreferences.setMockInitialValues({SecureTokenStore.installedKey: true});
      return await SharedPreferences.getInstance();
    }

    test('못 읽어도 출입증 없이 켜진다', () async {
      final box = _FlakyBox()..broken = true;
      expect((await SecureTokenStore.load(box, await prefs())).token, isNull);
    });

    test('켤 때만 잠깐 못 읽었으면 원래 출입증을 새것으로 덮지 않는다', () async {
      final box = _FlakyBox()
        ..value = '원래'
        ..broken = true;
      final tokens = await SecureTokenStore.load(box, await prefs());
      box.broken = false;
      await tokens.save('새것');
      expect((tokens.token, box.value), ('원래', '원래'));
    });
  });
}

class _FlakyBox implements SecretBox {
  String? value;
  bool broken = false;

  void _check() {
    if (broken) throw StateError('저장소를 못 열어요');
  }

  @override
  Future<String?> read(String key) async {
    _check();
    return value;
  }

  @override
  Future<void> write(String key, String v) async {
    _check();
    value = v;
  }

  @override
  Future<void> delete(String key) async {
    _check();
    value = null;
  }
}
