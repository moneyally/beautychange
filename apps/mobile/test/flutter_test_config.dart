import 'dart:async';
import 'dart:typed_data';

import 'package:beautychange/features/editor/live/lut_files.dart';

/// 모든 시험 파일 앞에 한 번. 필터 색표는 그 자리에서 굽는다 — 화면 시험의 가짜 시계 안에서
/// 다른 실의 답을 기다리지 못해서다. 굽기·저장 자체는 test/lut_bake_test.dart 가 실제 길로 본다.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  LutFiles.bakeInline = <String, Uint8List>{};
  await testMain();
}
