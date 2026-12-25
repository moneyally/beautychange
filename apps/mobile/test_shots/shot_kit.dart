// 화면 찍기 시험들이 같이 쓰는 도구 (얼굴 점 읽기·글꼴 싣기).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:beautychange/features/editor/live/face_locator.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class ShotFaces implements FaceLocator {
  const new(this.faces);

  final List<FaceGeometry> faces;

  @override
  Future<List<FaceGeometry>> locate(ui.Image upright) async => faces;
}

FaceGeometry shotGeom(Map<String, dynamic> g) {
  List<Offset> p(String k) => [
    for (final v in (g[k] as List? ?? const [])) Offset((v as List)[0] as double, v[1] as double),
  ];
  return FaceGeometry(
    oval: p('oval'),
    leftEye: p('leftEye'),
    rightEye: p('rightEye'),
    mouth: p('mouth'),
    upperLip: p('upperLip'),
    leftBrow: p('leftBrow'),
    rightBrow: p('rightBrow'),
    noseBottom: p('noseBottom'),
    leftCheek: p('leftCheek'),
    rightCheek: p('rightCheek'),
    innerUpperLip: p('innerUpperLip'),
    innerLowerLip: p('innerLowerLip'),
    leftBrowBottom: p('leftBrowBottom'),
    rightBrowBottom: p('rightBrowBottom'),
  );
}

Future<void> shotFont(String family, List<String> files) async {
  final loader = FontLoader(family);
  for (final f in files) {
    loader.addFont(Future.syncValue(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await loader.load();
}

/// 앱 글꼴·아이콘 + pubspec 의 꾸미기 글꼴.
Future<void> shotFonts() async {
  final cache =
      '${Platform.environment['FLUTTER_ROOT'] ?? '/opt/flutter'}/bin/cache/artifacts/material_fonts';
  await shotFont('MaterialIcons', ['$cache/MaterialIcons-Regular.otf']);
  final families = <String, List<String>>{};
  String? family;
  for (final line in File('pubspec.yaml').readAsLinesSync()) {
    final f = RegExp(r'- family: (.+)$').firstMatch(line)?.group(1);
    if (f != null) family = f.trim();
    final a = RegExp(r'- asset: (assets/fonts/.+)$').firstMatch(line)?.group(1);
    if (a != null && family != null) families.putIfAbsent(family, () => []).add(a.trim());
  }
  for (final e in families.entries) {
    await shotFont(e.key, e.value);
  }
}
