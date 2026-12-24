import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'support/screen_sweep.dart';

void main() {
  test('화면 전수 시험 조각 파일이 빠짐없이 있다', () {
    for (var i = 0; i < sweepParts; i++) {
      final f = File('test/screen_sweep_${i}_test.dart');
      expect(f.existsSync() && f.readAsStringSync().contains('sweep($i)'), isTrue, reason: '$i');
    }
  });
}
