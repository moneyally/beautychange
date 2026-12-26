import 'dart:io';

import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';

/// 필터 색표(LUT PNG)를 읽는 한 곳. 앱 안 필터는 앱 자산, 서버에서 받은 필터(`dl:<해시>`)는 앱 폴더 (ADR 0071).
///
/// 미리보기·편집기·저장·필터 카드·동영상이 모두 이것으로 읽어서, 받은 필터도 앱 안 필터와 똑같이 그린다.
abstract final class LutFiles {
  /// 받은 색표 폴더 (`<앱 폴더>/luts`). 앱을 켤 때 bootstrap 이 정한다. 정하기 전이면 받은 필터는 못 읽는다.
  static Directory? downloaded;

  /// 받은 색표 [sha256] 의 파일.
  static File? fileOf(String sha256) {
    final dir = downloaded;
    return dir == null ? null : File('${dir.path}/$sha256.png');
  }
}

/// [path] (자산 경로 또는 `dl:<해시>`) 의 색표 바이트.
Future<Uint8List> loadLutBytes(String path, {AssetBundle? bundle}) async {
  final sha = downloadedLutSha(path);
  if (sha == null) return (await (bundle ?? rootBundle).load(path)).buffer.asUint8List();
  final file = LutFiles.fileOf(sha);
  if (file == null) throw StateError('받은 색표 폴더가 아직 정해지지 않았어요');
  return await file.readAsBytes();
}
