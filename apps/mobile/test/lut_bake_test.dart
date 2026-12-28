import 'dart:io';

import 'package:beautychange/app/bootstrap.dart';
import 'package:beautychange/features/editor/live/lut_files.dart';
import 'package:beautychange/features/filters/filter_store.dart';
import 'package:edit_core/edit_core.dart';
import 'package:edit_core/lut.dart';
import 'package:flutter_test/flutter_test.dart';

/// 앱에 색표를 넣지 않고 폰이 레시피로 굽는다 (ADR 0078).
void main() {
  late Directory tmp;
  setUp(() {
    LutFiles.bakeInline = null; // 이 파일은 앱과 같은 길(다른 실에서 굽고 폴더에 남김)을 본다.
    tmp = Directory.systemTemp.createTempSync('bc_baked');
    LutFiles.baked = bakedLutDirOf(tmp);
    LutFiles.bakes = 0;
  });
  tearDown(() {
    LutFiles.baked = null;
    LutFiles.downloaded = null;
    FilterShelf.reset();
    tmp.deleteSync(recursive: true);
  });

  final f = builtInFilters.firstWhere((f) => f.id == 'bw_classic');
  final other = builtInFilters.firstWhere((x) => x.id != 'bw_classic' && !x.tonal);
  File fileOf(String lut) => File('${LutFiles.baked!.path}/${builtInLutRecipes[lut]!.sha256}.png');

  test('처음 쓰는 색표는 구워서 폴더에 남기고, 다음부터는 굽지 않고 폴더에서 읽는다', () async {
    final first = await loadLutBytes(f.lutAsset(CameraLens.rear));
    expect(isLutPng(first), isTrue);
    expect(LutFiles.bakes, 1);
    expect(fileOf('bw_classic').readAsBytesSync(), first);

    // 폴더의 것을 다른 색표로 바꿔 두면 그것이 나온다 = 다시 굽지 않고 읽었다.
    final swapped = bakeBuiltInLut(other.id)!;
    fileOf('bw_classic').writeAsBytesSync(swapped);
    expect(await loadLutBytes(f.lutAsset(CameraLens.rear)), swapped);
    expect(LutFiles.bakes, 1);
  });

  test('여러 곳이 한꺼번에 찾아도 한 번만 굽는다', () async {
    final got = await Future.wait([
      for (var i = 0; i < 4; i++) loadLutBytes(f.lutAsset(CameraLens.rear)),
    ]);
    expect(LutFiles.bakes, 1);
    expect(got.toSet().length, 1);
  });

  test('폴더의 파일이 깨졌으면 다시 굽는다', () async {
    fileOf('bw_classic')
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync([1, 2, 3]);
    final got = await loadLutBytes(f.lutAsset(CameraLens.rear));
    expect(isLutPng(got), isTrue);
    expect(LutFiles.bakes, 1);
  });

  test('폴더를 못 정했어도(시험) 굽기만 하고 그린다', () async {
    LutFiles.baked = null;
    expect(isLutPng(await loadLutBytes(f.lutAsset(CameraLens.rear))), isTrue);
  });

  test('모르는 색표 자리는 오류', () async {
    await expectLater(loadLutBytes('lut:없는것'), throwsArgumentError);
    await expectLater(loadLutBytes('assets/luts/bw_classic_v1.0.png'), throwsArgumentError);
  });

  test('지금 레시피에 없는 옛 구운 파일은 치우고, 지금 것은 둔다', () async {
    await loadLutBytes(f.lutAsset(CameraLens.rear));
    final old = File('${LutFiles.baked!.path}/${'0' * 64}.png')..writeAsBytesSync([0]);
    await cleanBakedLuts();
    expect(old.existsSync(), isFalse);
    expect(fileOf('bw_classic').existsSync(), isTrue);
  });

  test('앱을 켜면 구운 색표 폴더를 앱 폴더 안으로 정한다', () async {
    LutFiles.baked = null;
    await installDownloadedFilters(() async => tmp);
    expect(LutFiles.baked!.path, bakedLutDirOf(tmp).path);
    expect(LutFiles.downloaded!.path, filterDirOf(tmp).path);
  });
}
