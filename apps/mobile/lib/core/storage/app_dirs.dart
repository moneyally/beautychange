import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

/// 앱 전용 폴더. 테스트는 임시 폴더로 override 한다.
///
/// - sources: 프로젝트 원본 사본. 사진 선택기 임시 파일은 OS 가 지울 수 있어서 복사해 둔다.
/// - exports: 엔진이 저장한 결과물.
/// - thumbs: 작업 카드 썸네일 (편집한 모습, 작게). 지워져도 다시 그린다.
class AppDirs {
  const new(this.root);

  final Directory root;

  Future<Directory> get sources => Directory('${root.path}/sources').create(recursive: true);
  Future<Directory> get exports => Directory('${root.path}/exports').create(recursive: true);
  Future<Directory> get thumbs => Directory('${root.path}/thumbs').create(recursive: true);

  /// [path] 를 sources 로 복사하고 새 경로를 돌려준다. 이미 sources 안이면 그대로 둔다.
  Future<String> adoptSource(String path, {required String id}) async {
    final dir = await sources;
    if (path.startsWith(dir.path)) return path;
    final dot = path.lastIndexOf('.');
    final ext = dot < 0 ? '' : path.substring(dot).toLowerCase();
    final out = '${dir.path}/$id$ext';
    await File(path).copy(out);
    return out;
  }
}

final appDirsProvider = FutureProvider<AppDirs>(
  (ref) async => AppDirs(await getApplicationSupportDirectory()),
);
