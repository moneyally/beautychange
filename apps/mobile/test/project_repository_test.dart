import 'dart:io';

import 'package:beautychange/core/db/app_database.dart';
import 'package:beautychange/core/storage/app_dirs.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_history.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:beautychange/features/projects/project_repository.dart';
import 'package:beautychange/features/templates/template_shelf.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 앱 안 DB (ADR 0028) — 프로젝트·휴지통, AI 보관함, 템플릿 별·최근, 출입증 보안 저장소.
void main() {
  late AppDatabase db;
  late Directory tmp;
  late Directory sources;
  late ProjectRepository repo;

  setUp(() {
    db = AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
    tmp = Directory.systemTemp.createTempSync('bc_repo');
    sources = Directory('${tmp.path}/sources')..createSync();
    repo = ProjectRepository(db, () async => sources);
  });
  tearDown(() async {
    await db.close();
    tmp.deleteSync(recursive: true);
  });

  Project project(String id, String src, {int minute = 0}) {
    final t = DateTime.utc(2026, 12, 20, 9, minute);
    return Project(id: id, sourcePath: src, stack: EditStack.empty, createdAt: t, updatedAt: t);
  }

  /// 휴지통에 넣은 지 31일 지난 것으로.
  Future<void> expire(String id) async {
    final old = DateTime.now().toUtc().subtract(const Duration(days: 31)).millisecondsSinceEpoch;
    await (db.update(
      db.projects,
    )..where((t) => t.id.equals(id))).write(ProjectsCompanion(deletedAt: Value(old)));
  }

  group('프로젝트', () {
    test('저장하고 다시 읽으면 편집 기록까지 그대로고, 최근에 고친 것이 먼저다', () async {
      final stack = EditStack.empty.apply(
        EditOp(
          id: 'o1',
          type: 'light.brightness',
          params: const {'amount': 12},
          createdAt: DateTime.utc(2026),
        ),
      );
      await repo.save(project('old', '/x/a.jpg'));
      await repo.save(
        project('new', '/x/b.jpg', minute: 5).copyWith(stack: stack, exportedHash: 'h1'),
      );
      final list = await repo.list();
      expect([for (final p in list) p.id], ['new', 'old']);
      expect(list.first.stack.toJson(), stack.toJson());
      expect(list.first.exportedHash, 'h1');
      expect((await repo.find('new'))!.updatedAt, DateTime.utc(2026, 12, 20, 9, 5));
    });

    test('지우면 휴지통으로 가고, 되살리면 목록에 돌아온다', () async {
      await repo.save(project('p1', '/x/a.jpg'));
      await repo.delete('p1');
      expect(await repo.list(), isEmpty);
      expect(await repo.find('p1'), isNull);
      final trashed = await repo.trash();
      expect([for (final t in trashed) t.project.id], ['p1']);
      expect(
        trashed.single.purgeAt.difference(DateTime.now().toUtc()).inDays,
        inInclusiveRange(29, 30),
      );
      await repo.restore('p1');
      expect([for (final p in await repo.list()) p.id], ['p1']);
      expect(await repo.trash(), isEmpty);
    });

    test('휴지통에 있는 것을 다시 저장해도 되살아나지 않는다 (되살리기는 따로)', () async {
      await repo.save(project('p1', '/x/a.jpg'));
      await repo.delete('p1');
      await repo.save(project('p1', '/x/a.jpg').copyWith(name: '새 이름'));
      expect(await repo.list(), isEmpty);
      expect((await repo.trash()).single.project.name, '새 이름');
    });

    test('휴지통에서 30일이 지나면 지우고 원본 사진도 지운다', () async {
      final photo = File('${sources.path}/p1.jpg')..writeAsStringSync('x');
      await repo.save(project('p1', photo.path));
      await repo.delete('p1');
      await repo.list();
      expect(photo.existsSync(), isTrue, reason: '30일 안에는 되살릴 수 있어야 한다');

      await expire('p1');
      await repo.list();
      expect(photo.existsSync(), isFalse);
      expect(await repo.trash(), isEmpty);
    });

    test('완전히 지우면 썸네일도 지운다 (다른 작업 썸네일은 그대로, 30일 안엔 남김)', () async {
      final thumbs = Directory('${tmp.path}/thumbs')..createSync();
      final withThumbs = ProjectRepository(db, () async => sources, () async => thumbs);
      final gone = File('${thumbs.path}/p1.0123456789abcdef.jpg')..writeAsStringSync('x');
      final kept = File('${thumbs.path}/p2.0123456789abcdef.jpg')..writeAsStringSync('x');
      await withThumbs.save(project('p1', '/x/a.jpg'));
      await withThumbs.save(project('p2', '/x/b.jpg'));
      await withThumbs.delete('p1');
      await withThumbs.list();
      expect(gone.existsSync(), isTrue, reason: '되살리면 다시 보여야 한다');

      await expire('p1');
      await withThumbs.list();
      expect(gone.existsSync(), isFalse);
      expect(kept.existsSync(), isTrue);
    });

    test('복제한 프로젝트가 같은 사진을 쓰면 남긴다', () async {
      final photo = File('${sources.path}/p1.jpg')..writeAsStringSync('x');
      await repo.save(project('p1', photo.path));
      await repo.save(project('p2', photo.path));
      await repo.delete('p1');
      await expire('p1');
      await repo.list();
      expect(photo.existsSync(), isTrue);
    });

    test('원본 폴더 밖의 파일은 지우지 않는다', () async {
      final outside = File('${tmp.path}/gallery.jpg')..writeAsStringSync('x');
      await repo.save(project('p1', outside.path));
      await repo.delete('p1');
      await expire('p1');
      await repo.list();
      expect(outside.existsSync(), isTrue);
    });

    /// 아이폰: 앱을 업데이트하면 앱 폴더 앞부분이 바뀌고 파일은 따라온다.
    group('앱 폴더가 옮겨져도', () {
      late Directory moved;
      late ProjectRepository after;
      setUp(() {
        moved = Directory.systemTemp.createTempSync('bc_moved');
        after = ProjectRepository(db, () async => Directory('${moved.path}/sources'));
      });
      tearDown(() => moved.deleteSync(recursive: true));

      Future<void> raw(String id, String path) => db
          .into(db.projects)
          .insert(
            ProjectsCompanion.insert(
              id: id,
              sourcePath: path,
              stackJson: '{"schemaVersion":1,"ops":[],"cursor":0}',
              createdAt: 0,
              updatedAt: 0,
            ),
          );

      test('DB 엔 앱 폴더 기준으로만 적고, 읽을 때 지금 폴더를 붙인다', () async {
        await repo.save(project('p1', '${sources.path}/p1.jpg'));
        expect((await db.select(db.projects).get()).single.sourcePath, 'sources/p1.jpg');
        expect((await repo.find('p1'))!.sourcePath, '${sources.path}/p1.jpg');
        expect((await after.list()).single.sourcePath, '${moved.path}/sources/p1.jpg');
        await after.delete('p1');
        expect((await after.trash()).single.project.sourcePath, '${moved.path}/sources/p1.jpg');
      });

      test('예전에 통째로 적은 경로도 지금 폴더에서 연다', () async {
        const old =
            '/var/mobile/Containers/Data/Application/OLD-UUID/Library/Application Support/sources/p1.jpg';
        await repo.save(project('p1', '/x/a.jpg'));
        await db.update(db.projects).write(const ProjectsCompanion(sourcePath: Value(old)));
        expect((await after.find('p1'))!.sourcePath, '${moved.path}/sources/p1.jpg');
      });

      test('적힌 모양이 달라도 같은 사진이면 남은 작업의 원본을 지우지 않는다', () async {
        final photo = File('${sources.path}/p1.jpg')..writeAsStringSync('x');
        await repo.save(project('gone', photo.path));
        await raw('copy', '/old/place/sources/p1.jpg');
        await repo.delete('gone');
        await expire('gone');
        await repo.list();
        expect(photo.existsSync(), isTrue);
      });
    });

    test('읽지 못하는 편집 기록은 목록에서만 빼고 줄은 남긴다', () async {
      await repo.save(project('ok', '/x/a.jpg'));
      await db
          .into(db.projects)
          .insert(
            ProjectsCompanion.insert(
              id: 'broken',
              sourcePath: '/x/b.jpg',
              stackJson: '{not json',
              createdAt: 0,
              updatedAt: 0,
            ),
          );
      expect([for (final p in await repo.list()) p.id], ['ok']);
      expect(await db.select(db.projects).get(), hasLength(2));
    });
  });

  group('AI 보관함', () {
    test('사진 경로를 순서대로 저장하고 최근 것부터 읽는다', () async {
      final store = AiHistoryStore(db, () async => AppDirs(tmp));
      await store.put(
        AiHistoryEntry(
          jobId: 'j1',
          template: 't',
          createdAt: DateTime.utc(2026),
          paths: const ['/a_0.png', '/a_1.png'],
          status: 'done',
        ),
      );
      await store.put(AiHistoryEntry(jobId: 'j2', template: 't', createdAt: DateTime.utc(2027)));
      final all = await store.load();
      expect([for (final e in all) e.jobId], ['j2', 'j1']);
      expect(all.last.paths, ['/a_0.png', '/a_1.png']);
      expect(all.last.status, 'done');
      expect(all.first.pending, isTrue);
    });

    test('결과 사진도 앱 폴더 기준으로 적고, 예전에 통째로 적은 것까지 지금 폴더에서 연다', () async {
      final store = AiHistoryStore(db, () async => AppDirs(tmp));
      final e = AiHistoryEntry(
        jobId: 'j1',
        template: 't',
        createdAt: DateTime.utc(2026),
        paths: ['${tmp.path}/ai_results/j1_0.png'],
        status: 'done',
      );
      await store.put(e);
      expect((await db.select(db.aiJobImages).get()).single.path, 'ai_results/j1_0.png');
      final after = AiHistoryStore(db, () async => AppDirs(Directory('/new/place')));
      expect((await after.load()).single.paths, ['/new/place/ai_results/j1_0.png']);
      await db
          .update(db.aiJobImages)
          .write(const AiJobImagesCompanion(path: Value('/old/uuid/ai_results/j1_0.png')));
      expect((await after.load()).single.paths, ['/new/place/ai_results/j1_0.png']);
    });

    test('다시 저장하면 사진 목록을 바꾸고, 지우면 사진 줄도 같이 지운다', () async {
      final store = AiHistoryStore(db, () async => AppDirs(tmp));
      final e = AiHistoryEntry(
        jobId: 'j1',
        template: 't',
        createdAt: DateTime.utc(2026),
        paths: const ['/a_0.png', '/a_1.png'],
      );
      await store.put(e);
      await store.put(e.copyWith(paths: ['/a_1.png']));
      expect((await store.load()).single.paths, ['/a_1.png']);
      await store.remove(['j1']);
      expect(await store.load(), isEmpty);
      expect(await db.select(db.aiJobImages).get(), isEmpty, reason: '외래 키로 같이 지워진다');
    });
  });

  group('템플릿 별·최근', () {
    test('별은 넣은 순서 반대로, 빼면 사라진다', () async {
      final store = TemplateMarkStore(db);
      await store.setFavorite('ai:a', on: true);
      await store.setFavorite('ai:b', on: true);
      expect((await store.load()).favorites, ['ai:b', 'ai:a']);
      await store.setFavorite('ai:a', on: false);
      expect((await store.load()).favorites, ['ai:b']);
    });

    test('최근은 정해진 개수만 남기고, 별과 최근 둘 다 없는 줄은 지운다', () async {
      final store = TemplateMarkStore(db);
      await store.setFavorite('ai:x', on: true);
      for (final k in ['ai:x', 'f:1', 'f:2', 'f:3']) {
        await store.used(k, keep: 2);
      }
      final s = await store.load();
      expect(s.recent, ['f:3', 'f:2']);
      expect(s.favorites, ['ai:x'], reason: '최근에서 밀려나도 별은 남는다');
      final keys = {for (final r in await db.select(db.templateMarks).get()) r.key};
      expect(keys, {'ai:x', 'f:2', 'f:3'});
    });

    test('같은 순간(같은 밀리초)에 여러 번 눌러도 누른 순서대로다', () async {
      final store = TemplateMarkStore(db, now: () => 1000);
      for (final k in ['f:1', 'f:2', 'f:3']) {
        await store.used(k, keep: 24);
      }
      await store.setFavorite('ai:a', on: true);
      await store.setFavorite('ai:b', on: true);
      final s = await store.load();
      expect(s.recent, ['f:3', 'f:2', 'f:1']);
      expect(s.favorites, ['ai:b', 'ai:a']);
    });

    test('앱을 다시 켜도(새 저장소) 순서가 어긋나지 않는다', () async {
      await TemplateMarkStore(db).used('f:1', keep: 24);
      final again = TemplateMarkStore(db);
      await again.load();
      await again.used('f:2', keep: 24);
      expect((await again.load()).recent, ['f:2', 'f:1']);
    });
  });

  group('출입증 보안 저장소', () {
    test('저장한 출입증은 보안 저장소에 있고 기기 설정엔 없다', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final box = _MemoryBox();
      final store = await SecureTokenStore.load(box, prefs);
      await store.save('tok');
      expect(box.values[SecureTokenStore.key], 'tok');
      expect(prefs.getKeys(), {SecureTokenStore.installedKey});
      final again = await SecureTokenStore.load(box, prefs);
      expect(again.token, 'tok');
      await again.clear();
      expect(again.token, isNull);
      expect(box.values, isEmpty);
    });

    test('앱을 지웠다 다시 깔면(설치 표시 없음) 키체인에 남은 옛 출입증을 버린다', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final box = _MemoryBox()..values[SecureTokenStore.key] = 'from-before-uninstall';
      final store = await SecureTokenStore.load(box, prefs);
      expect(store.token, isNull);
      expect(box.values, isEmpty);
      expect(prefs.getBool(SecureTokenStore.installedKey), isTrue);
    });
  });
}

class _MemoryBox implements SecretBox {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);
}
