// 머리 염색·목 톤 눈 확인 (전체 시험에 안 들어감): 진짜 모델로 돌린다.
//   OUT=<폴더> IN=<사진,사진…> OVAL=<얼굴 테두리 json 폴더> flutter test --no-pub test_shots/tint_look_test.dart
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:beautychange/features/editor/face_parts.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:beautychange/features/editor/live/live_tint.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final out = Platform.environment['OUT'];
  final photos = Platform.environment['IN'];
  test('염색', skip: out == null || photos == null, timeout: const Timeout(Duration(minutes: 3)), () async {
    for (final path in photos!.split(',')) {
      final name = path.split('/').last.split('.').first;
      List<Offset> at(Object? v) => [
        for (final p in v! as List) Offset(((p as List)[0] as num) * 1.0, (p[1] as num) * 1.0),
      ];
      final j = jsonDecode(
        File('${Platform.environment['OVAL']}/$name.json').readAsStringSync(),
      ) as Map<String, Object?>;
      final face = FaceGeometry(
        oval: at(j['oval']),
        leftEye: at(j['left']),
        rightEye: at(j['right']),
      );
      final clock = Stopwatch()..start();
      final parts = await PartsStore(LiteRtParts(), (_) async => [face]).partsFor(path);
      final took = clock.elapsedMilliseconds;
      // 눈 확인용 기록.
      // ignore: avoid_print
      print(
        '$name ${took}ms 머리 ${parts?.hair != null} ${parts?.hairLight.toStringAsFixed(2)} 목 ${parts?.match?.dl} ${parts?.match?.dc}',
      );
      final photo = await decodePhoto(path, maxLongEdge: 700);
      Future<void> save(String n, ui.Image i) async => File('$out/${name}_$n.png').writeAsBytesSync(
        (await i.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List(),
      );
      await save('0', photo);
      for (final (k, key) in [
        neckTool,
        'hair_choco',
        'hair_milk_tea',
        'hair_red_wine',
        'hair_rose_pink',
        'hair_lavender',
        'hair_blue_black',
      ].indexed) {
        final layer = parts == null ? null : await tintLayer(photo, parts, key);
        await save('${k + 1}', layer == null ? photo : mixTintsSync(photo, [(layer, 0.9)]));
      }
    }
  });
}
