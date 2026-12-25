// 효과 공장의 시험대 (.claude/skills/effect-factory). 앱에 들어가는 코드가 아니다.
// ignore_for_file: type=lint, strict_raw_type, inference_failure_on_untyped_parameter, inference_failure_on_collection_literal, inference_failure_on_function_invocation, inference_failure_on_instance_creation
import 'dart:convert';
import 'dart:io';
import 'dart:math' as m;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'engine.dart';

final W = int.parse(Platform.environment['W'] ?? '512');
void main() {
  final part = int.parse(Platform.environment['PART'] ?? '0'),
      of = int.parse(Platform.environment['OF'] ?? '1');
  testWidgets(
    '효과 공장: 레시피를 견본 얼굴에 그린다',
    (t) async => t.runAsync(() async {
      final fl = FontLoader('Pretendard')
        ..addFont(rootBundle.load('assets/fonts/Pretendard-Bold.otf'));
      await fl.load();
      final st = {
        for (final x in Directory(
          'assets/stickers',
        ).listSync().where((x) => x.path.endsWith('.webp')))
          x.uri.pathSegments.last.replaceAll('.webp', ''): await img(x.path, 192),
      };
      final r = m.Random(1);
      final px = Uint8List(128 * 128 * 4);
      for (var i = 0; i < 128 * 128; i++) {
        final v = r.nextInt(256);
        px
          ..[i * 4] = v
          ..[i * 4 + 1] = v
          ..[i * 4 + 2] = v
          ..[i * 4 + 3] = 255;
      }
      final buf = await ui.ImmutableBuffer.fromUint8List(px);
      final noise = (await (await ui.ImageDescriptor.raw(
        buf,
        width: 128,
        height: 128,
        pixelFormat: ui.PixelFormat.rgba8888,
      ).instantiateCodec()).getNextFrame()).image;
      final faces = <String, Face>{};
      final files =
          Directory(Platform.environment['RECIPES'] ?? '$dataDir/recipes')
              .listSync()
              .whereType<File>()
              .where((x) => x.path.endsWith('.json'))
              .toList()
            ..sort((a, b) => a.path.compareTo(b.path));
      for (var k = 0; k < files.length; k++) {
        if (k % of != part) continue;
        final id = files[k].uri.pathSegments.last.replaceAll('.json', '');
        final j = jsonDecode(files[k].readAsStringSync()) as Map;
        final fn = (j['photo'] ?? 'studio_profile') as String;
        final eng = Engine(faces[fn] ??= await loadFace(fn), st, noise);
        final fr = (j['frames'] as List).cast<num>();
        final rec = ui.PictureRecorder();
        final c = ui.Canvas(rec);
        final sw = Stopwatch()..start();
        for (var i = 0; i < fr.length; i++) {
          try {
            c.drawImage(
              await eng.frame(j, fr[i].toDouble()),
              ui.Offset(i * (W + 4.0), 0),
              ui.Paint(),
            );
          } catch (x) {
            eng.log.add('통째 실패 $x');
          }
        }
        final out = await rec.endRecording().toImage(fr.length * (W + 4) - 4, W * 3 ~/ 2);
        File('${Platform.environment['OUT'] ?? '$dataDir/out'}/$id.png')
          ..createSync(recursive: true)
          ..writeAsBytesSync(
            (await out.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List(),
          );
        print('$id ${sw.elapsedMilliseconds}ms ${eng.log.toSet().join(' | ')}');
      }
    }),
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
