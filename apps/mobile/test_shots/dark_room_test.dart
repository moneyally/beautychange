import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/features/camera/live/live_camera_engine.dart';
import 'package:beautychange/features/camera/live/live_shader.dart';
import 'package:beautychange/features/camera/look_bake.dart';
import 'package:beautychange/features/editor/live/live_effects.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:beautychange/features/editor/live/lut_files.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';

/// 어두운 방 폰 화면에 카메라 묶음·필터를 전부 입혀 그림으로 (tool/dark_room/frames.py 에 쓰는 법).
/// WHAT=drop DROP=<폴더> 면 서버로 내는 필터를 받은 것처럼 끼워 그린다 (폴더 = list.json + {해시}.png,
/// `dart run tool/bin/bc_tool.dart filters drop <폴더>` 가 만든다).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final dir = Platform.environment['REAL'] ?? '';
  final out = Platform.environment['OUT'] ?? '';
  final what = Platform.environment['WHAT'] ?? 'cameras';
  testWidgets('어두운 방에서 굽기', skip: Platform.environment['REAL'] == null, (t) async {
    await t.runAsync(() async {
      Future<void> save(ui.Image im, String n) async {
        final d = await im.toByteData(format: ui.ImageByteFormat.png);
        File('$out/$n.png').writeAsBytesSync(d!.buffer.asUint8List());
      }

      final prog = (await liveCameraProgram())!;
      final blank = await livePixel();
      final grain = await grainFor(allGrain);
      final luts = LutCache();
      if (what == 'drop') {
        final drop = Directory(Platform.environment['DROP']!);
        LutFiles.downloaded = drop;
        FilterShelf.install(
          parseFilterDrop(jsonDecode(File('${drop.path}/list.json').readAsStringSync())).filters,
        );
      }
      for (final n in (Platform.environment['FRAMES'] ?? 'room,dark,day').split(',')) {
        final c = await ui.instantiateImageCodec(File('$dir/$n.png').readAsBytesSync());
        final photo = (await c.getNextFrame()).image;
        final layers = <String, FilterLayer>{
          if (what == 'cameras')
            for (final d in builtInCameras.where(
              (d) => (Platform.environment['ONLY'] ?? d.id).split(',').contains(d.id),
            ))
              d.id: FilterLayer.camera(
                d,
                builtInFilters.firstWhere((f) => f.id == d.filterId),
                CameraLens.front,
              ),
          if (what == 'filters' || what == 'drop')
            for (final f in FilterShelf.all.where(
              (f) =>
                  (what == 'drop') == f.downloaded &&
                  (Platform.environment['ONLY'] ?? f.id).split(',').contains(f.id),
            ))
              f.id: FilterLayer.of(
                f,
                CameraLens.front,
                f.defaultIntensity(CameraLens.front, frontScale: filterFrontScale),
              ),
        };
        for (final MapEntry(:key, :value) in layers.entries) {
          await lutStripImage(value.lutAsset!);
          final im = paintLiveLook(
            photo,
            program: prog,
            blank: blank,
            lut: liveLutOf(value),
            fx: effectsOfLayer(value),
            grain: grain,
          );
          await save(im, '${n}__$key');
          if (what == 'cameras') {
            await save(
              await bakeLook(photo, value, luts, lens: CameraLens.front, paper: false),
              '${n}__${key}__saved',
            );
          }
        }
      }
    });
  }, timeout: const Timeout(Duration(minutes: 30)));
}
