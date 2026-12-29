// 저장 코드가 이 기계의 그래픽에서 제대로 그려지나 (tool/device/gpu_probe/make.sh 가 만든 작은 앱에서 돈다).
// 같은 사진을 여러 번 저장해 ① 통째로 비거나 하얀 줄이 없는지 ② 할 때마다 같은 그림인지 잰다. 단계별로도 재서 어디서 깨지는지 가린다.
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/face_locator.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:beautychange/features/editor/live/push_field.dart';
import 'package:beautychange/features/editor/live/warp_render.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import '../test/support/face_fixture.dart';

// 결과는 기기 로그로만 나간다 (시험 전용 파일).
// ignore: avoid_print
void say(String s) => print('PROBE: $s');

class _Faces implements FaceLocator {
  @override
  Future<List<FaceGeometry>> locate(ui.Image upright) async => [testFace()];
}

Future<Uint8List> bytes(ui.Image i) async => (await i.toByteData())!.buffer.asUint8List();

/// 거의 흰(또는 빈) 픽셀이 6할을 넘는 가로줄들. 이 사진엔 원래 하나도 없다.
List<int> badRows(Uint8List p, int w, int h) => [
  for (var y = 0; y < h; y++)
    if ([
          for (var x = 0; x < w; x += 4)
            if (math.min(
                      p[(y * w + x) * 4],
                      math.min(p[(y * w + x) * 4 + 1], p[(y * w + x) * 4 + 2]),
                    ) >
                    247 ||
                p[(y * w + x) * 4 + 3] < 8)
              1,
        ].length >
        w / 4 * 0.6)
      y,
];

String rows(List<int> r) => r.isEmpty ? '없음' : '${r.length}줄 (${r.first}~${r.last})';

int differing(Uint8List a, Uint8List b) {
  var n = 0;
  for (var i = 0; i < a.length; i += 4) {
    if ((a[i] - b[i]).abs() + (a[i + 1] - b[i + 1]).abs() + (a[i + 2] - b[i + 2]).abs() > 6) n++;
  }
  return n;
}

void main() {
  testWidgets('저장 그림 점검', (tester) async {
    await tester.runAsync(() async {
      final dir = Directory.systemTemp.createTempSync('probe');
      final data = await rootBundle.load('assets/ai_covers/studio_profile.webp');
      final src = File('${dir.path}/src.webp')..writeAsBytesSync(data.buffer.asUint8List());
      final base = await decodePhoto(src.path, maxLongEdge: 4096);
      final (w, h) = (base.width, base.height);
      final t = DateTime(2026);
      var n = 0;
      EditStack put(EditStack s, String type, Map<String, Object?> p) =>
          s.apply(EditOp(id: '${n++}', type: type, params: p, createdAt: t));
      final stroke = PushStroke(
        mode: PushMode.push,
        r: 0.08,
        k: 1,
        points: [for (var i = 0; i <= 20; i++) Offset(0.2 + 0.01 * i, 0.8)],
      );
      final skin = put(EditStack.empty, 'skin.smooth', {'amount': 60});
      final shape = put(EditStack.empty, 'face.midface.length', {'amount': -60});
      final push = put(EditStack.empty, pushTool, {
        'strokes': [stroke.toJson()],
      });
      final all = put(
        put(put(skin, 'face.shape.slim', {'amount': 60}), pushTool, {
          'strokes': [stroke.toJson()],
        }),
        'makeup.look',
        {'look': 'glam', 'amount': 80},
      );
      var broken = 0;
      Future<void> check(String name, int times, Future<Uint8List> Function() make) async {
        Uint8List? first;
        var bad = 0;
        var off = 0;
        var worst = '';
        for (var i = 0; i < times; i++) {
          final p = await make();
          final r = badRows(p, w, h);
          if (r.isNotEmpty) {
            bad++;
            worst = rows(r);
          }
          first ??= p;
          if (differing(first, p) > 0) off++;
        }
        broken += bad;
        say('$name — $times번 중 깨짐 $bad번 $worst · 첫 번째와 다름 $off번');
      }

      await check('읽기만', 5, () => bytes(base));
      final program = (await liveWarpProgram())!;
      await check('얼굴형 한 번', 8, () async {
        final o = await warpImage(program, base, [
          testFace(),
        ], const Reshape({'face.midface.length': -1}));
        final p = await bytes(o);
        o.dispose();
        return p;
      });
      final field = PushField(w, h)..add(stroke);
      await check('손으로 밀기 한 번', 8, () async {
        final o = await pushImage(base, field);
        final p = await bytes(o);
        o.dispose();
        return p;
      });
      for (final (name, stack) in [
        ('skin', skin),
        ('shape', shape),
        ('push', push),
        ('all', all),
      ]) {
        final out = '${dir.path}/$name.png';
        await check('저장: $name', 8, () async {
          await DartExporter(faces: FaceStore(_Faces())).export(
            ExportRequest(
              sourcePath: src.path,
              plan: RenderPlan.build(stack),
              outPath: out,
              format: ImageFormat.png,
            ),
          );
          return img.decodePng(File(out).readAsBytesSync())!.getBytes(order: img.ChannelOrder.rgba);
        });
        say('FILE $out');
        // 시험이 끝나면 앱과 함께 지워진다 → 바깥에서 가져갈 때까지 잠깐 기다린다.
        for (
          var i = 0;
          i < 120 && File(out).existsSync() && !File('$out.copied').existsSync();
          i++
        ) {
          await Future<void>.delayed(Duration(milliseconds: Platform.isIOS ? 500 : 0));
        }
      }
      // 미리보기 쪽 (2026-12-29 흉내 아이폰: 편집기 미리보기·룩 카드에 계단 모양 빈 띠, 저장한 사진은 멀쩡).
      // 룩 카드는 풀어 둔 미리보기 사진을 자르기만 하는데도 띠가 있었다 → 푼 사진이 처음부터 깨지나, 나중에 깨지나 가린다.
      Future<void> look(String name, ui.Image i) async {
        final r = badRows(await bytes(i), i.width, i.height);
        if (r.isNotEmpty) broken++;
        say('$name ${i.width}x${i.height} — 빈 줄 ${rows(r)}');
      }

      final pv = await decodePhoto(src.path, maxLongEdge: LivePhoto.previewLongEdge);
      for (var i = 0; i < 12; i++) {
        final one = await decodePhoto(src.path, maxLongEdge: LivePhoto.previewLongEdge);
        await look('미리보기 크기로 풀기 $i', one);
        one.dispose();
      }
      final tone = (await liveToneProgram())!;
      final recipe = LiveRecipe.from(RenderPlan.build(all));
      for (var round = 0; round < 6; round++) {
        final (mid, blur) = toneInputsSync(pv, null, recipe, pv.width, pv.height);
        await look('[$round] 톤 입력', mid);
        final rec = ui.PictureRecorder();
        paintTone(
          ui.Canvas(rec),
          tone,
          mid,
          blur,
          recipe.tone,
          pv.width,
          pv.height,
          skin: recipe.skin,
        );
        final pic = rec.endRecording();
        final toned = pic.toImageSync(pv.width, pv.height);
        pic.dispose();
        await look('[$round] 톤 셰이더', toned);
        final warped = warpImageSync(program, pv, [testFace()], recipe.reshape);
        await look('[$round] 얼굴형', warped);
        // 미리보기 굳히기처럼 큰 칸에 한 번 더.
        final big = ui.PictureRecorder();
        ui.Canvas(big)
          ..scale(2400 / pv.width)
          ..drawImage(toned, ui.Offset.zero, ui.Paint());
        final bp = big.endRecording();
        final baked = bp.toImageSync(2400, (pv.height * 2400 / pv.width).round());
        bp.dispose();
        await look('[$round] 크게 굳히기', baked);
        await look('[$round] 풀어 둔 사진 다시 읽기', pv);
        for (final i in {mid, blur, toned, warped, baked}) {
          if (!identical(i, pv)) i.dispose();
        }
      }
      pv.dispose();
      say('끝 (깨짐 모두 $broken번)');
    });
  }, timeout: const Timeout(Duration(minutes: 10)));
}
