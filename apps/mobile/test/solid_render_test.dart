import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/solid_render.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

/// 처음 [bad] 번은 그래픽이 덜 그린 것처럼 32줄마다 빈 띠를 낸다 (2026-12-24 아이폰 흉내 폰에서 실제로 나온 모양).
class _Flaky extends DartExporter {
  new(this.bad);

  final int bad;
  int drawn = 0;

  @override
  Future<(Uint8List, int, int)> render(
    ExportRequest request, {
    required CameraLens lens,
    void Function(ui.Canvas canvas, ui.Size size)? overlay,
    List<FaceGeometry>? known,
  }) async {
    final (px, w, h) = await super.render(request, lens: lens, overlay: overlay);
    if (drawn++ < bad) {
      for (var y = 0; y < h; y++) {
        if (y ~/ 32 == 0) px.fillRange(y * w * 4, (y + 1) * w * 4, 0);
      }
    }
    return (px, w, h);
  }
}

/// 덜 그려진 사진을 저장하지 않는다.
void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('solid'));
  tearDown(() => dir.deleteSync(recursive: true));

  String photo({bool seeThrough = false}) {
    final im = img.Image(width: 120, height: 160, numChannels: 4);
    for (final p in im) {
      p
        ..r = 90
        ..g = p.y
        ..b = 60
        ..a = seeThrough && p.y < 80 ? 0 : 255;
    }
    final path = '${dir.path}/p.png';
    File(path).writeAsBytesSync(img.encodePng(im));
    return path;
  }

  ExportRequest request(String path, [EditStack? stack]) => ExportRequest(
    sourcePath: path,
    plan: RenderPlan.build(stack ?? EditStack.empty),
    outPath: '${dir.path}/out.png',
    format: ImageFormat.png,
  );

  testWidgets('덜 그려진 그림이 나오면 다시 그려서 온전한 사진을 저장한다', (tester) async {
    await tester.runAsync(() async {
      final e = _Flaky(2);
      final r = await e.export(request(photo()));
      expect(e.drawn, 3);
      expect(hasHoles(img.decodePng(File(r.path).readAsBytesSync())!.getBytes()), isFalse);
    });
  });

  testWidgets('끝까지 안 되면 저장 실패로 알린다 — 깨진 파일을 남기지 않는다', (tester) async {
    await tester.runAsync(() async {
      final e = _Flaky(99);
      await expectLater(
        e.export(request(photo())),
        throwsA(isA<EngineException>().having((x) => x.code, 'code', EngineErrorCode.gpuLost)),
      );
      expect(e.drawn, solidTries);
      expect(File('${dir.path}/out.png').existsSync(), isFalse);
    });
  });

  testWidgets('원래 투명한 사진은 한 번에 그대로 저장한다', (tester) async {
    await tester.runAsync(() async {
      final e = _Flaky(0);
      await e.export(request(photo(seeThrough: true)));
      expect(e.drawn, 1);
    });
  });

  testWidgets('앱이 뒤로 가 있으면 돌아온 다음에 다시 그린다', (tester) async {
    void go(AppLifecycleState s) => tester.binding.handleAppLifecycleStateChanged(s);
    addTearDown(() => go(AppLifecycleState.resumed));
    final path = photo();
    await tester.runAsync(() async {
      go(AppLifecycleState.inactive);
      go(AppLifecycleState.hidden);
      final e = _Flaky(1);
      final saving = e.export(request(path));
      await Future<void>.delayed(const Duration(milliseconds: 800));
      expect(e.drawn, 1, reason: '뒤에 있는 동안엔 또 그리지 않는다');
      go(AppLifecycleState.inactive);
      go(AppLifecycleState.resumed);
      await saving;
      expect(e.drawn, 2);
    });
  });

  testWidgets('기울이고·뒤집고·자른 사진은 빈 칸으로 잘못 보지 않는다', (tester) async {
    await tester.runAsync(() async {
      final path = photo();
      for (final params in [
        {'angle': 12.0},
        {'angle': -33.0},
        {'angle': 90.0},
        {'angle': 225.0, 'flipH': true},
      ]) {
        final stack = EditStack.empty.apply(
          EditOp(id: 'a', type: 'edit.rotate', params: params, createdAt: DateTime(2026)),
        );
        final e = _Flaky(0);
        await e.export(request(path, stack));
        expect(e.drawn, 1, reason: '$params');
      }
    });
  });

  test('그리기 코드(live/)는 화면 코드를 모른다 — 그리기만 떼어 맥 그래픽에서 점검한다 (tool/device/gpu_probe)', () {
    final outside = <String>{};
    final seen = <String>{};
    void walk(String path) {
      if (!seen.add(path)) return;
      for (final m in RegExp(
        "^import 'package:beautychange/([^']+)'",
        multiLine: true,
      ).allMatches(File('lib/$path').readAsStringSync())) {
        final to = m.group(1)!;
        if (to.startsWith('features/editor/live/')) {
          walk(to);
        } else if (to != 'core/design/tokens.g.dart') {
          outside.add('$path → $to');
        }
      }
    }

    walk('features/editor/live/dart_exporter.dart');
    expect(seen.length, greaterThan(10));
    expect(outside, isEmpty);
  });
}
