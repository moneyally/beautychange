import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('동영상 셰이더는 지금 미리보기 셰이더에서 만든 것이다', () {
    // 미리보기 셰이더만 고치고 tool/video_shader.sh 를 안 돌리면 저장된 영상이 화면과 달라진다.
    final sum = sha256.convert([
      ...File('../../apps/mobile/shaders/live_camera.frag').readAsBytesSync(),
      ...File('shaders/video_look.frag.in').readAsBytesSync(),
    ]);
    for (final path in const [
      'android/src/main/assets/beauty_engine/video_look.frag',
      'ios/beauty_engine/Sources/beauty_engine/gen/VideoLookShader.g.swift',
    ]) {
      expect(File(path).readAsStringSync(), contains('원본 지문: $sum'), reason: path);
    }
  });
}
