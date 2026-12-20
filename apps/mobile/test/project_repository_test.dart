import 'dart:io';

import 'package:beautychange/features/projects/project.dart';
import 'package:beautychange/features/projects/project_repository.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory tmp;
  late Directory sources;
  late FileProjectRepository repo;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('bc_repo');
    sources = Directory('${tmp.path}/sources')..createSync();
    repo = FileProjectRepository(
      () async => Directory('${tmp.path}/projects'),
      () async => sources,
    );
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Project project(String id, String src) {
    final t = DateTime.utc(2026, 12, 20);
    return Project(id: id, sourcePath: src, stack: EditStack.empty, createdAt: t, updatedAt: t);
  }

  Future<void> expire(String id) async {
    final f = File('${tmp.path}/projects/.trash/$id.json');
    await f.setLastModified(DateTime.now().subtract(const Duration(days: 31)));
  }

  test('휴지통에서 지워진 프로젝트의 원본 사진도 지운다', () async {
    final photo = File('${sources.path}/p1.jpg')..writeAsStringSync('x');
    await repo.save(project('p1', photo.path));
    await repo.delete('p1');
    await repo.list();
    expect(photo.existsSync(), isTrue, reason: '30일 안에는 되살릴 수 있어야 한다');

    await expire('p1');
    await repo.list();
    expect(photo.existsSync(), isFalse);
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
}
