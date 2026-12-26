// 카메라 눈 크기 눈 확인용 (전체 시험에 안 들어감): FACES=얼굴 점까지 잰 견본 폴더(효과 공장 setup 의 d), OUT=출력 폴더,
// FX=효과 id (없으면 맨얼굴). 왼쪽부터 0·30·50·100. ONLY=이름,이름
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beautychange/features/camera/fx/face_fx.dart';
import 'package:beautychange/features/camera/live/live_camera_preview.dart';
import 'package:beautychange/features/camera/live/live_eyes.dart';
import 'package:beautychange/features/camera/live/mesh_faces.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final dir = Platform.environment['FACES'] ?? '/tmp/fx_factory/d';
  final out = Platform.environment['OUT'] ?? 'out';
  final only = (Platform.environment['ONLY'] ?? '').split(',').where((s) => s.isNotEmpty).toList();
  final fx = Platform.environment['FX'];
  test('눈 크기', timeout: const Timeout(Duration(minutes: 2)), () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final prog = (await liveCameraProgram())!;
    Directory(out).createSync(recursive: true);
    for (final f in Directory(dir).listSync().whereType<File>().where(
      (f) => f.path.endsWith('.json') && (only.isEmpty || only.any(f.path.contains)),
    )) {
      final name = f.uri.pathSegments.last.split('.').first;
      final codec = await ui.instantiateImageCodec(
        File('$dir/$name.png').readAsBytesSync(),
        targetWidth: 520,
      );
      final im = (await codec.getNextFrame()).image;
      final pts = (jsonDecode(f.readAsStringSync()) as Map)['pts'] as List;
      final face = geometryOfMesh(
        Float32List.fromList([
          for (final p in pts)
            for (final v in p as List) (v as num).toDouble(),
        ]),
      );
      final size = ui.Size(im.width.toDouble(), im.height.toDouble());
      const amounts = [0.0, 0.3, 0.5, 1.0];
      final rec = ui.PictureRecorder();
      final canvas = ui.Canvas(rec);
      for (final (i, a) in amounts.indexed) {
        final one = ui.PictureRecorder();
        final shader = prog.fragmentShader();
        for (var k = 2; k < 21; k++) {
          shader.setFloat(k, 0);
        }
        shader
          ..setFloat(0, size.width)
          ..setFloat(1, size.height)
          ..setFloat(10, 1);
        for (final (k, v) in eyeUniforms([face], a, whole: size, box: size).indexed) {
          shader.setFloat(21 + k, v);
        }
        for (var s = 0; s < 3; s++) {
          shader.setImageSampler(
            s,
            im,
            filterQuality: s == 0 ? ui.FilterQuality.medium : ui.FilterQuality.none,
          );
        }
        ui.Canvas(one).drawRect(ui.Offset.zero & size, ui.Paint()..shader = shader);
        final pic = await one.endRecording().toImage(im.width, im.height);
        canvas
          ..save()
          ..translate(i * size.width, 0)
          ..drawImage(pic, ui.Offset.zero, ui.Paint());
        if (fx != null) {
          paintFaceFx(canvas, size, [
            face,
          ], faceFxOf(builtInFaceEffects.firstWhere((e) => e.id == fx)));
        }
        canvas.restore();
      }
      final all = await rec.endRecording().toImage(im.width * amounts.length, im.height);
      final png = await all.toByteData(format: ui.ImageByteFormat.png);
      File('$out/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    }
  });
}
