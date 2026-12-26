// 새 얼굴 효과를 견본 얼굴에 그려 본다. FX=값 묶음 json, FACES=얼굴 자료 폴더(효과 공장 setup 결과), OUT=출력 폴더, ONLY=이름 일부.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beautychange/features/camera/fx/fx_glasses.dart';
import 'package:beautychange/features/camera/fx/fx_recipe.dart';
import 'package:beautychange/features/camera/fx/mesh_face.dart';
import 'package:beautychange/features/camera/live/mesh_faces.dart';
import 'package:beautychange/features/editor/live/face_patch.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final env = Platform.environment;
  final faces = env['FACES'] ?? '/tmp/fx_factory/d';
  final out = env['OUT'] ?? 'out';
  test('효과를 견본 얼굴에', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await FxLight.load();
    final packs = jsonDecode(File(env['FX']!).readAsStringSync()) as Map<String, Object?>;
    final loaded = <String, (ui.Image, Float32List, FacePatch)>{};
    Future<(ui.Image, Float32List, FacePatch)> load(String n) async {
      final codec = await ui.instantiateImageCodec(
        File('$faces/$n.png').readAsBytesSync(),
        targetWidth: 720,
      );
      final image = (await codec.getNextFrame()).image;
      final px = (await image.toByteData())!;
      final pts = (jsonDecode(File('$faces/$n.json').readAsStringSync()) as Map)['pts'] as List;
      final mesh = Float32List.fromList([
        for (final p in pts)
          for (final v in p as List) (v as num).toDouble(),
      ]);
      final (w, h) = (image.width, image.height);
      return (
        image,
        mesh,
        FacePatch.of(mesh, (x, y) {
          final i = ((y * h).floor() * w + (x * w).floor()) * 4;
          return (px.getUint8(i), px.getUint8(i + 1), px.getUint8(i + 2));
        }),
      );
    }

    var i = 0;
    for (final MapEntry(key: name, :value) in packs.entries) {
      i++;
      if (env['ONLY'] != null && !name.contains(env['ONLY']!)) continue;
      final e = value! as Map<String, Object?>;
      final (image, mesh, patch) = loaded[e['face']! as String] ??= await load(
        e['face']! as String,
      );
      final size = ui.Size(image.width.toDouble(), image.height.toDouble());
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder)
        // 폰은 가장자리를 부드럽게 그리는데(MSAA) 시험은 아니라서 두 배로 그려 줄여 본다.
        ..scale(2)
        ..drawImage(image, ui.Offset.zero, ui.Paint());
      final watch = Stopwatch()..start();
      final face = MeshFace.of(geometryOfMesh(mesh, patch: patch), size)!;
      final recipe = FxRecipe(e)..paint(canvas, face, 0.3, most: 30000);
      final first = watch.elapsedMicroseconds;
      watch.reset();
      for (var k = 0; k < 20; k++) {
        final r = ui.PictureRecorder();
        recipe.paint(ui.Canvas(r), MeshFace.of(geometryOfMesh(mesh, patch: patch), size)!, k / 20);
        r.endRecording().dispose();
      }
      // 얼마나 빠른지 보려고 적는다.
      // ignore: avoid_print
      print('$name 처음 ${first ~/ 1000}ms, 한 장 ${watch.elapsedMicroseconds ~/ 20}us');
      final shot = await recorder.endRecording().toImage(image.width * 2, image.height * 2);
      final png = await shot.toByteData(format: ui.ImageByteFormat.png);
      File('$out/${'$i'.padLeft(2, '0')}.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(png!.buffer.asUint8List());
    }
  });
}
