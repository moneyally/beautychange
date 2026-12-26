// 폰 안에서 도는 모델들만 돌려 보는 작은 앱 (`tool/device/mesh_probe`). 다른 얼굴 부품이 없어 애플칩 흉내 아이폰에서 돈다.
//
// 시험 도구가 앱에 붙기를 기다리다 굳는 일이 있어(2026-12-26) 앱이 스스로 돌고 결과를 파일에 적는다.
import 'dart:async';
import 'dart:io';

import 'package:beautychange/features/camera/fx/face_model.dart';
import 'package:beautychange/features/camera/guide/view_net.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_litert/flutter_litert.dart' show Interpreter, InterpreterOptions;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'support/mesh_check.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SizedBox());
  final out = File('${Directory.systemTemp.path}/probe.txt')..writeAsStringSync('시작\n');
  void say(String s) => out.writeAsStringSync('$s\n', mode: FileMode.append, flush: true);
  try {
    await probe(say).timeout(const Duration(minutes: 2));
    say('끝: 됨');
  } on Object catch (e, s) {
    say('끝: 안 됨 $e\n$s');
  }
}

Future<void> probe(void Function(String) say) async {
  final c = ProviderContainer();
  final face = await c.read(faceModelProvider.future);
  await checkMesh(face, say);

  final hair = await rootBundle.load('assets/models/face_parts.tflite');
  final net = Interpreter.fromBuffer(hair.buffer.asUint8List(), options: InterpreterOptions())
    ..allocateTensors()
    ..invoke();
  say('머리카락 모델 답 ${net.getOutputTensor(0).shape}');
  net.close();

  final rgba = (await face.image.toByteData())!.buffer.asUint8List();
  final views = LiteRtViewFinder();
  final frame = bgraFrame(rgba, face.image.width);
  await views.look(frame, 3 / 4);
  final watch = Stopwatch()..start();
  final aim = await views.look(frame, 3 / 4);
  say('MEASURE: 구도 한 번 ${watch.elapsedMilliseconds}ms · $aim');
  if (aim == null) throw StateError('구도 모델이 안 켜짐');
  await views.close();
  c.dispose();
}
