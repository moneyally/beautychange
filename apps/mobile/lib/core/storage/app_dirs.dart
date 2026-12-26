import 'dart:io';

import 'package:beautychange/features/editor/live/photo_exif.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

/// 앱 전용 폴더. 테스트는 임시 폴더로 override 한다.
///
/// - sources: 프로젝트 원본 사본. 사진 선택기 임시 파일은 OS 가 지울 수 있어서 복사해 둔다.
/// - exports: 엔진이 저장한 결과물.
/// - stickers: 내 사진에서 오려 낸 스티커 (투명 PNG).
/// - thumbs: 작업 카드 썸네일 (편집한 모습, 작게). 지워져도 다시 그린다.
class AppDirs {
  const new(this.root);

  final Directory root;

  Future<Directory> get sources => Directory('${root.path}/sources').create(recursive: true);
  Future<Directory> get exports => Directory('${root.path}/exports').create(recursive: true);
  Future<Directory> get stickers => Directory('${root.path}/stickers').create(recursive: true);
  Future<Directory> get thumbs => Directory('${root.path}/thumbs').create(recursive: true);

  /// AI 결과 사진 폴더 이름 (만들기는 쓸 때).
  static const aiResults = 'ai_results';

  /// DB 에 적을 경로: 앱 폴더([root]) 안의 [folder] 에 있으면 그 아래 부분만 (`sources/a.jpg`).
  /// 아이폰은 앱을 업데이트하면 앱 폴더의 앞부분이 바뀐다 — 통째로 적으면 파일이 남아 있어도 못 연다.
  static String toStored(String root, String path, {required String folder}) =>
      path.startsWith('$root/$folder/') ? path.substring(root.length + 1) : path;

  /// DB 에 적힌 경로 → 지금 열 수 있는 경로.
  /// 예전에 통째로 적은 경로는 폴더 이름부터 뒤만 써서 지금 앱 폴더로 옮겨 읽는다.
  static String fromStored(String root, String stored, {required String folder}) {
    if (stored.startsWith('$folder/')) return '$root/$stored';
    final at = stored.lastIndexOf('/$folder/');
    return at < 0 ? stored : '$root${stored.substring(at)}';
  }

  /// [path] 를 sources 로 복사하고 새 경로를 돌려준다. 이미 sources 안이면 그대로 둔다.
  Future<String> adoptSource(String path, {required String id}) async {
    final dir = await sources;
    if (path.startsWith('${dir.path}/')) return path;
    final dot = path.lastIndexOf('.');
    final ext = dot < 0 ? '' : path.substring(dot).toLowerCase();
    final out = '${dir.path}/$id$ext';
    await File(path).copy(out);
    return out;
  }

  /// 보관함에 넣을 원본. 위치를 지워야 하고(keepLocation 끔) 지울 위치가 있으면 exports 에 위치만 지운
  /// 복사본을 만들어 돌려준다(temp = 넣은 뒤 [discard]). 그림은 다시 굽지 않는다 ([PhotoExif.stripLocation]).
  /// 위치가 남았는지 알 수 없는 사진이면 null — 넣지 않는다.
  Future<({String path, bool temp})?> originalForLibrary(
    String source, {
    required bool keepLocation,
  }) async {
    if (keepLocation) return (path: source, temp: false);
    final bytes = await File(source).readAsBytes();
    if (!PhotoExif.canStripLocation(bytes)) return null;
    if (!PhotoExif.stripLocation(bytes)) return (path: source, temp: false);
    final dot = source.lastIndexOf('.');
    final ext = dot < 0 ? '' : source.substring(dot).toLowerCase();
    final out = '${(await exports).path}/original_${DateTime.now().microsecondsSinceEpoch}$ext';
    await File(out).writeAsBytes(bytes, flush: true);
    return (path: out, temp: true);
  }

  /// [originalForLibrary] 가 만든 임시 복사본 지우기 (없으면 그만).
  Future<void> discard(String path) async {
    try {
      await File(path).delete();
    } on FileSystemException {
      // 이미 없다.
    }
  }
}

final appDirsProvider = FutureProvider<AppDirs>(
  (ref) async => AppDirs(await getApplicationSupportDirectory()),
);
