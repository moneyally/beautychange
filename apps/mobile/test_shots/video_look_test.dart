// 필터 전부가 동영상에도 사진과 같게 들어가나 (ADR 0048).
//   flutter test test_shots/video_look_test.dart
//   node tool/video_look/render.mjs <폴더>  →  python3 tool/video_look/compare.py <폴더>
// 폴더 = VIDEO_LOOK_DIR (안에 frame.png, 270×480). 사진 저장기 그림과 동영상 셰이더에 넣을 값을 적어 두면,
// 바깥 두 단계가 안드로이드에 실리는 셰이더를 WebGL 로 그대로 돌려 픽셀로 견준다.
import 'dart:convert';
import 'dart:io';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/features/camera/live/live_camera_engine.dart';
import 'package:beautychange/features/camera/video/video_look_bake.dart';
import 'package:beautychange/features/camera/video/video_shot.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/live_effects.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

final String dir = Platform.environment['VIDEO_LOOK_DIR'] ?? '';

void main() {
  testWidgets('필터·카메라 묶음 전부', (t) async {
    if (dir.isEmpty) return markTestSkipped('VIDEO_LOOK_DIR 없음');
    await t.runAsync(() async {
      // 눈·수치 확인용 시험이라 써도 된다.
      // ignore: invalid_use_of_visible_for_testing_member
      resetGrainTiles();
      final exporter = DartExporter(luts: LutCache());
      final moving = <String>[];
      final looks = {
        for (final f in builtInFilters) f.id: FilterLayer.of(f, CameraLens.rear, 100),
        for (final c in builtInCameras)
          'camera_${c.id}': FilterLayer.camera(
            c,
            builtInFilters.firstWhere((f) => f.id == c.filterId),
            CameraLens.rear,
          ),
      };
      for (final MapEntry(key: id, value: layer) in looks.entries) {
        // 반짝이는 움직이는 겹이라 여기선 빠진다 (견줄 때 따로 센다).
        if (effectsOfLayer(layer).sparkle > 0) moving.add(id);
        final source = File('$dir/frame.png');
        final job = await videoJobOf(
          VideoShot(
            path: source.path,
            lens: CameraLens.rear,
            flip: false,
            frame: const Size(270, 480),
            aspectRatio: 3 / 4,
            layer: layer,
            beauty: const [],
            track: OverlayTrack(),
            takenAt: source.lastModifiedSync(),
            hasSound: false,
          ),
          file: const Size(270, 480),
          length: const Duration(seconds: 3),
          outPath: '',
          withFilter: true,
          sound: false,
        );
        final k = job.look;
        Map<String, Object> px(Pixels p) => {
          'w': p.width,
          'h': p.height,
          'd': base64Encode(p.rgba),
        };
        File('$dir/$id.json').writeAsStringSync(
          jsonEncode({
            'w': job.width,
            'h': job.height,
            'crop': [job.crop.left, job.crop.top, job.crop.width, job.crop.height],
            'inner': [job.inner.left, job.inner.top, job.inner.width, job.inner.height],
            'main': [k.shine, k.halation],
            'left': [k.lutSize, k.intensity, k.skinProtect, 0],
            'skin': [k.smooth, k.texture, k.warmth, k.brightness],
            'fx': [k.softMix, k.softSigma, k.bloom, k.bloomSpread],
            'grain': [k.grayAmount, k.colorAmount, k.grainScale, 0],
            'lut': px(k.lut),
            'dodge': px(k.dodge),
            'tone': px(k.tone),
            'stamp': px(k.stamp),
            'gray': px(k.grainGray),
            'color': px(k.grainColor),
          }),
        );
        await exporter.export(
          ExportRequest(
            sourcePath: source.path,
            plan: capturePlan(layer, aspect: 'r3_4'),
            outPath: '$dir/$id.png',
            format: ImageFormat.png,
          ),
        );
      }
      File('$dir/moving.txt').writeAsStringSync(moving.join('\n'));
    });
  }, timeout: const Timeout(Duration(minutes: 5)));
}
