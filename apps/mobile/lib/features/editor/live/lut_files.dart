import 'dart:io';
import 'dart:isolate';

import 'package:edit_core/edit_core.dart';
import 'package:edit_core/lut.dart';
import 'package:flutter/foundation.dart';

/// 필터 색표(LUT PNG)를 읽는 한 곳 (ADR 0071·0078).
///
/// - 앱 안 필터(`lut:<이름>`): 앱에 색표를 넣지 않고 폰이 레시피로 굽는다 (한 장 0.1초 안팎, 다른 실에서).
///   구운 것은 앱 폴더에 두어 다음부터는 바로 읽는다. 처음 쓰는 필터만 한 번 굽는다.
/// - 서버에서 받은 필터(`dl:<해시>`): 받아 둔 앱 폴더에서.
///
/// 미리보기·편집기·저장·필터 카드·동영상이 모두 이것으로 읽어서, 받은 필터도 앱 안 필터와 똑같이 그린다.
abstract final class LutFiles {
  /// 받은 색표 폴더 (`<앱 폴더>/luts`). 앱을 켤 때 bootstrap 이 정한다. 정하기 전이면 받은 필터는 못 읽는다.
  static Directory? downloaded;

  /// 구운 색표를 두는 폴더 (`<앱 폴더>/luts_baked`). 앱을 켤 때 bootstrap 이 정한다.
  /// 정하기 전이면(시험) 굽기만 하고 남기지 않는다.
  static Directory? baked;

  /// 시험용: 다른 실·파일 없이 그 자리에서 굽고 여기에 기억한다. 화면 시험의 가짜 시계 안에서는
  /// 다른 실의 답·파일 읽기를 기다리지 못해서다 (앱에서는 늘 null).
  @visibleForTesting
  static Map<String, Uint8List>? bakeInline;

  /// 이 실행에서 실제로 구운 횟수 (시험용 — 폴더에서 읽은 것·같이 기다린 것은 안 센다).
  @visibleForTesting
  static int bakes = 0;

  /// 받은 색표 [sha256] 의 파일.
  static File? fileOf(String sha256) {
    final dir = downloaded;
    return dir == null ? null : File('${dir.path}/$sha256.png');
  }
}

/// 구운 색표 폴더 (`<앱 폴더>/luts_baked`). 앱 폴더라 '캐시 지우기'로 지워지지 않는다 — 지워도 다시 구울 뿐이다.
Directory bakedLutDirOf(Directory root) => Directory('${root.path}/luts_baked');

/// [path] (`lut:<이름>` 또는 `dl:<해시>`) 의 색표 바이트.
Future<Uint8List> loadLutBytes(String path) async {
  if (builtInLutName(path) case final lut?) {
    if (LutFiles.bakeInline case final mem?) {
      return mem[lut] ??= bakeBuiltInLut(lut) ?? (throw ArgumentError('모르는 색표: $lut'));
    }
    // 다 구우면(실패해도) 뺀다 — 그 뒤로는 폴더에서 읽고, 실패한 것은 다음에 다시 굽는다.
    return await (_baking[lut] ??= _baked(lut).whenComplete(() {
      // 블록으로 쓴다: `=> remove` 면 지운 Future(= 이 Future 자신)를 돌려줘 스스로를 기다리며 멈춘다.
      // ignore: discarded_futures — 지운 것은 이 Future 자신이라 기다릴 일이 없다.
      _baking.remove(lut);
    }));
  }
  final sha = downloadedLutSha(path);
  if (sha == null) throw ArgumentError('모르는 색표 자리: $path');
  final file = LutFiles.fileOf(sha);
  if (file == null) throw StateError('받은 색표 폴더가 아직 정해지지 않았어요');
  return await file.readAsBytes();
}

/// 굽는 중인 색표. 같은 색표를 여러 곳(띠 동그라미·미리보기)이 한꺼번에 찾아도 한 번만 굽는다.
/// 바이트를 오래 들고 있지 않는다.
final _baking = <String, Future<Uint8List>>{};

Future<Uint8List> _baked(String lut) async {
  final recipe = builtInLutRecipes[lut];
  if (recipe == null) throw ArgumentError('모르는 색표: $lut');
  final file = _bakedFile(recipe, lut);
  if (file != null) {
    try {
      final bytes = await file.readAsBytes();
      if (isLutPng(bytes)) return bytes;
    } on FileSystemException {
      // 아직 안 구웠다.
    }
  }
  LutFiles.bakes++;
  final png = await Isolate.run(() => bakeBuiltInLut(lut)!);
  if (file != null) {
    try {
      await file.parent.create(recursive: true);
      final tmp = File('${file.path}.part');
      await tmp.writeAsBytes(png, flush: true);
      await tmp.rename(file.path);
    } on FileSystemException {
      // 저장 못 해도(자리 없음) 그린다. 다음에 다시 굽는다.
    }
  }
  return png;
}

/// 레시피가 바뀌면 지문도 바뀌어 새 파일이 된다 (옛 파일은 [cleanBakedLuts] 가 치운다).
File? _bakedFile(LutRecipe r, String lut) {
  final dir = LutFiles.baked;
  return dir == null ? null : File('${dir.path}/${r.sha256 ?? lut}.png');
}

/// 지금 레시피에 없는 옛 구운 색표를 지운다 (앱을 새 판으로 올린 뒤 남은 것).
Future<void> cleanBakedLuts() async {
  final dir = LutFiles.baked;
  if (dir == null) return;
  final keep = {
    for (final MapEntry(:key, :value) in builtInLutRecipes.entries) '${value.sha256 ?? key}.png',
  };
  try {
    await for (final f in dir.list()) {
      if (f is File && !keep.contains(f.uri.pathSegments.last)) await f.delete();
    }
  } on FileSystemException {
    // 폴더가 아직 없다.
  }
}
