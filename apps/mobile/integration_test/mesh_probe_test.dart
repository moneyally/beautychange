// 얼굴 점 부품만 돌리는 작은 앱의 시험 (`tool/device/mesh_probe`). 다른 얼굴 부품이 없어 애플칩 흉내 아이폰에서 돈다.
import 'package:beautychange/features/camera/fx/face_model.dart';
import 'package:flutter/services.dart';
import 'package:flutter_litert/flutter_litert.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support/mesh_check.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('얼굴 점 478개와 머리카락 모델이 이 기기에서 돈다', (tester) async {
    // 기록에 남기려고 일부러 print 를 쓴다.
    // ignore: avoid_print
    void say(String s) => print('PROBE: $s');
    final c = ProviderContainer();
    addTearDown(c.dispose);
    await checkMesh(await c.read(faceModelProvider.future), say);
    final hair = await rootBundle.load('assets/models/face_parts.tflite');
    final net = Interpreter.fromBuffer(hair.buffer.asUint8List(), options: InterpreterOptions())
      ..allocateTensors()
      ..invoke();
    say('머리카락 모델 답 ${net.getOutputTensor(0).shape}');
    net.close();
    say('끝');
  });
}
