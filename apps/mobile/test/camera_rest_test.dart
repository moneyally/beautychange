// 카메라 프레임은 쓸 데가 있을 때만 받는다 (발열, 2026-12-26): 평소엔 2초마다 한 장, 효과를 켜면 이어서, 셔터에 닿으면 바로 ·
// 천천히 열리고 닫히는 카메라에서도 두 대가 겹치거나 켜진 채 남지 않는다 · 찍는 순간의 프레임에서 얼굴을 찾는다.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/testing.dart';
import 'package:beautychange/features/camera/live/camera_frame.dart';
import 'package:beautychange/features/camera/live/camera_source.dart';
import 'package:beautychange/features/camera/live/fallback_camera_engine.dart';
import 'package:beautychange/features/camera/live/frame_faces.dart';
import 'package:beautychange/features/camera/live/live_camera_engine.dart';
import 'package:beautychange/features/camera/live/live_camera_preview.dart';
import 'package:beautychange/features/camera/live/live_shader.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_effects.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'camera_live_test.dart' show FakeFaces, RecordingExporter, nv21;
import 'support/face_fixture.dart';
import 'support/fake_live_source.dart';

final CameraFrame _frame = nv21(30, 40, (x, y) => 120);
const CameraConfig _front = CameraConfig(lens: CameraLens.front, mirrorFront: false);
final FaceEffectDef _cat = builtInFaceEffects.firstWhere((e) => e.id == 'cat_glitter');

/// 프레임 켜고 끄기를 세는 가짜 카메라. 켜져 있으면 [send] 가 장면을 준다.
class _Source extends FakeCameraSource {
  int starts = 0;
  int rests = 0;
  bool stopFails = false;

  /// 열기·닫기가 이만큼 걸린다.
  Completer<void>? openGate;
  Completer<void>? closeGate;

  /// 지금 켜진 카메라 수, 가장 많았을 때, 한 일의 차례.
  int alive = 0;
  int most = 0;
  final List<String> log = [];

  @override
  Future<CameraSourceInfo> open(
    CameraLens lens, {
    bool sound = false,
    double aspect = 3 / 4,
    bool photo = false,
  }) async {
    alive++;
    if (alive > most) most = alive;
    await openGate?.future;
    log.add('open ${lens.name}');
    return await super.open(lens, sound: sound, aspect: aspect, photo: photo);
  }

  @override
  Future<void> close() async {
    await closeGate?.future;
    if (alive > 0) alive--;
    log.add('close');
    await super.close();
  }

  @override
  Future<void> startFrames(void Function(CameraFrame frame) onFrame) async {
    starts++;
    await super.startFrames(onFrame);
  }

  @override
  Future<void> stopFrames() async {
    if (stopFails) throw PlatformException(code: 'x');
    if (onFrame != null) rests++;
    await super.stopFrames();
  }

  bool get on => onFrame != null;
  void send([CameraFrame? frame]) => onFrame?.call(frame ?? _frame);
}

/// 부를 때마다 다른 얼굴을 준다.
class _Moving implements FrameFaceFinder {
  new(this.next);

  final List<FaceGeometry> Function(CameraFrame frame) next;
  final List<CameraFrame> asked = [];

  @override
  Future<List<FaceGeometry>> find(CameraFrame frame) async {
    asked.add(frame);
    return next(frame);
  }

  @override
  Future<List<FaceGeometry>> still(ui.Image upright) async => const [];

  @override
  Future<void> close() async {}
}

Future<void> _settle() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late DateTime now;
  setUp(() => now = DateTime.utc(2026, 12, 26));

  LiveCameraEngine engine(_Source source, {FrameFaceFinder? faces, RecordingExporter? exporter}) =>
      LiveCameraEngine(
        source: source,
        exporter: exporter ?? RecordingExporter(),
        faces: faces,
        clock: () => now,
      );

  group('쉬는 동안은 프레임을 안 받는다', () {
    // 시계와 타이머를 같이 넘긴다.
    Future<void> pass(WidgetTester tester, int ms) async {
      now = now.add(Duration(milliseconds: ms));
      await tester.pump(Duration(milliseconds: ms));
    }

    testWidgets('평소엔 2초마다 한 장만 받는다', (tester) async {
      final s = _Source();
      final e = engine(s);
      await e.open(_front);
      expect(s.on, isTrue);
      var got = 0;
      // 6초 동안 초당 30장을 보내 본다.
      for (var i = 0; i < 180; i++) {
        if (s.on) got++;
        s.send();
        await pass(tester, 33);
      }
      expect(got, inInclusiveRange(3, 4), reason: '6초에 서너 장 (예전엔 180장)');
      expect(e.liveLook.thumb.value!.gen, got, reason: '한 장마다 동그라미도 새로');
      await e.close();
    });

    testWidgets('얼굴 효과·반짝이를 켜면 이어서 받고, 끄면 다시 쉰다', (tester) async {
      final s = _Source();
      final e = engine(s, faces: FakeFaces([testFace()]));
      await e.open(_front);
      s.send();
      await tester.pump();
      expect(s.on, isFalse);

      await e.setFaceEffect(_cat);
      await tester.pump();
      expect(s.on, isTrue);
      for (var i = 0; i < 10; i++) {
        s.send();
        await pass(tester, 33);
        expect(s.on, isTrue, reason: '$i');
      }
      await e.setFaceEffect(null);
      s.send();
      await tester.pump();
      expect(s.on, isFalse);

      final glitter = builtInFilters.firstWhere((f) => (f.effects['sparkle'] ?? 0) > 0);
      await e.setFilter(
        FilterLayer(
          lutAsset: glitter.lutAsset(CameraLens.front),
          intensity: 1,
          skinProtect: 0,
          ops: const {
            'effect.sparkle': {'amount': 60},
          },
        ),
      );
      await tester.pump();
      expect(e.liveLook.effects.sparkle, greaterThan(0));
      expect(s.on, isTrue);
      await e.close();
    });

    testWidgets('셔터에 손이 닿으면 바로 받기 시작하고, 2초 뒤에도 안 찍으면 쉰다', (tester) async {
      final s = _Source();
      final e = engine(s);
      await e.open(_front);
      s.send();
      await tester.pump();
      expect(s.on, isFalse);
      e.readyToShoot();
      await tester.pump();
      expect(s.on, isTrue);
      await pass(tester, 500);
      s.send();
      await tester.pump();
      expect(s.on, isTrue);
      await pass(tester, 1600);
      s
        ..send()
        ..send();
      await tester.pump();
      expect(s.on, isFalse);
      await e.close();
    });

    testWidgets('찍은 사진을 보는 동안엔 효과를 켰어도 쉬고, 돌아오면 다시 받는다', (tester) async {
      final s = _Source();
      final finder = FakeFaces([testFace()]);
      final e = engine(s, faces: finder);
      await e.open(_front);
      await e.setFaceEffect(_cat);
      s.send();
      await tester.pump();
      expect(s.on, isTrue);
      e.setCovered(covered: true);
      s.send();
      await tester.pump();
      expect(s.on, isFalse);
      final had = finder.calls;
      await pass(tester, 10000);
      expect(s.on, isFalse, reason: '동그라미용 한 장도 안 받는다');
      expect(finder.calls, had);
      e.setCovered(covered: false);
      await tester.pump();
      expect(s.on, isTrue);
      await e.close();
    });

    testWidgets('닫으면 다시 켜질 일이 없다', (tester) async {
      final s = _Source();
      final e = engine(s);
      await e.open(_front);
      s.send();
      await tester.pump();
      await e.close();
      final had = s.starts;
      await pass(tester, 10000);
      await e.setFilter(FilterLayer.original);
      e.readyToShoot();
      await tester.pump();
      expect(s.starts, had);
    });
  });

  group('찍는 순간', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('bc_rest'));
    tearDown(() => dir.deleteSync(recursive: true));

    LiveCameraEngine shooter(_Source s, RecordingExporter ex, {FrameFaceFinder? faces}) =>
        LiveCameraEngine(
          source: s,
          exporter: ex,
          faces: faces,
          captureDir: () async => dir,
          clock: () => now,
        );

    test('쉬고 있었으면 오래된 장면이 아니라 지금 장면을 새로 받아 찍는다', () async {
      final s = _Source();
      final ex = RecordingExporter();
      final e = shooter(s, ex);
      await e.open(_front);
      s.send(nv21(30, 40, (x, y) => 20));
      await _settle();
      expect(s.on, isFalse);
      now = now.add(const Duration(seconds: 1));
      final shot = e.capture();
      await _settle();
      expect(s.on, isTrue);
      s.send(nv21(30, 40, (x, y) => 200));
      await shot;
      expect(ex.source!.getPixel(10, 10).r, closeTo(200, 3));
      await e.close();
    });

    test('새 장면이 안 오면 가진 장면으로 찍는다 (셔터가 멈추지 않는다)', () async {
      final s = _Source();
      final ex = RecordingExporter();
      final e = shooter(s, ex);
      await e.open(_front);
      s.send(nv21(30, 40, (x, y) => 20));
      now = now.add(const Duration(seconds: 1));
      await e.capture();
      expect(ex.source!.getPixel(10, 10).r, closeTo(20, 3));
      await e.close();
    });

    test('효과는 화면의 한 박자 앞 얼굴이 아니라 찍은 그 장면의 얼굴에 그린다', () async {
      final s = _Source();
      final ex = RecordingExporter();
      var cx = 0.3;
      final finder = _Moving((_) => [testFace(cx: cx)]);
      final e = shooter(s, ex, faces: finder);
      await e.open(_front);
      await e.setFaceEffect(_cat);
      await _settle();
      s.send();
      await _settle();
      final shown = FaceGeometry.meanOf(e.liveLook.faces.value.single.leftEye).dx;
      cx = 0.6;
      await e.capture();
      expect(identical(finder.asked.last, _frame), isTrue);
      final drawn = FaceGeometry.meanOf(ex.known.first!.single.leftEye).dx;
      expect(drawn, closeTo(shown + 0.3, 0.02));
      expect(e.drawnFaceEffect, _cat);
      await e.close();
    });

    test('얼굴이 없어 못 그렸으면 그린 효과가 없다고 한다', () async {
      final s = _Source();
      final e = shooter(s, RecordingExporter(), faces: FakeFaces(const []));
      await e.open(_front);
      await e.setFaceEffect(_cat);
      await _settle();
      s.send();
      await e.capture();
      expect(e.drawnFaceEffect, isNull);
      await e.close();
    });

    test('찍을 때 쓴 큰 그림은 저장에 실패해도 남기지 않는다', () async {
      final s = _Source();
      final e = shooter(s, _FailingExporter());
      await e.open(_front);
      s.send();
      await expectLater(e.capture(), throwsA(anything));
      List<File> left() => dir.listSync(recursive: true).whereType<File>().toList();
      for (var i = 0; i < 100 && left().isNotEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(left(), isEmpty);
      await e.close();
    });

    test('부메랑: 쉬던 카메라를 깨우고, 모으면서 얼굴을 찾아 장면을 쌓아 두지 않는다', () async {
      final s = _Source();
      final maker = FakeVideoRenderer();
      final finder = _Moving((_) => [testFace()]);
      final e = LiveCameraEngine(
        source: s,
        exporter: RecordingExporter(),
        faces: finder,
        clips: maker,
        captureDir: () async => dir,
        clock: () => now,
      );
      await e.open(_front);
      s.send();
      await _settle();
      expect(s.on, isFalse);
      await e.setFaceEffect(_cat);
      final shot = e.takeLoop();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(s.on, isTrue);
      var behind = 0;
      for (var i = 0; i < 42; i++) {
        s.send(nv21(48, 64, (x, y) => i));
        now = now.add(const Duration(milliseconds: 33));
        await _settle();
        if (i == 20) behind = finder.asked.length;
      }
      expect(behind, greaterThan(20), reason: '다 모은 뒤가 아니라 모으는 동안 찾는다');
      expect((await shot).faceEffect, _cat);
      await e.close();
    });
  });

  group('천천히 열리고 닫히는 카메라 (폴백 엔진)', () {
    Future<(FallbackCameraEngine, _Source)> make() async {
      final s = _Source();
      return (
        FallbackCameraEngine(FakeCameraEngine(failWith: EngineErrorCode.unsupported), engine(s)),
        s,
      );
    }

    test('여는 도중에 닫으면, 다 열린 다음 꺼진다 (켜진 채 남지 않는다)', () async {
      final (e, s) = await make();
      final gate = s.openGate = Completer<void>();
      final opening = e.open(_front);
      await _settle();
      final closing = e.close();
      await _settle();
      gate.complete();
      await opening;
      await closing;
      expect(s.log, ['open front', 'close']);
      expect((s.alive, s.closed), (0, true));
    });

    test('렌즈를 연달아 바꿔도 한 대씩만 열린다', () async {
      final (e, s) = await make();
      await e.open(_front);
      s.closeGate = Completer<void>();
      final a = e.switchLens(CameraLens.rear);
      final b = e.switchLens(CameraLens.front);
      await _settle();
      s.closeGate!.complete();
      await (a, b).wait;
      expect(s.most, 1, reason: '${s.log}');
      expect((s.alive, s.opened), (1, CameraLens.front));
      await e.close();
      expect(s.alive, 0);
    });

    test('프레임 멈추기가 실패해도 카메라는 꺼진다', () async {
      final (e, s) = await make();
      await e.open(_front);
      s.stopFails = true;
      await e.close();
      expect(s.alive, 0);
    });

    test('열다 실패해도 다음 일은 이어진다', () async {
      final (e, s) = await make();
      s.openError = Exception('busy');
      await expectLater(e.open(_front), throwsA(anything));
      s.openError = null;
      expect((await e.open(_front)).lens, CameraLens.front);
      await e.close();
    });
  });

  group('미리보기 그리기', () {
    testWidgets('얼굴 자리가 오면 박자도 그때 같이 넘긴다 (따로 한 번 더 그리지 않는다)', (tester) async {
      final s = _Source();
      final e = engine(s, faces: FakeFaces([testFace()]));
      await e.open(_front);
      await e.setFaceEffect(_cat);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: SizedBox(width: 300, height: 400, child: LiveCameraPreview(look: e.liveLook)),
          ),
        ),
      );
      CustomPainter painter() =>
          tester.widget<CustomPaint>(find.byKey(const ValueKey('camera.live.faceFx'))).painter!;
      // 얼굴이 30ms 마다 온다 (박자는 약 33ms). 얼굴이 온 때 말고는 다시 그리지 않아야 한다.
      var extra = 0;
      for (var i = 0; i < 20; i++) {
        e.liveLook.faces.value = [testFace(cx: 0.4 + i * 0.005)];
        await tester.pump();
        final now = painter();
        await tester.pump(const Duration(milliseconds: 30));
        if (painter().shouldRepaint(now)) extra++;
      }
      expect(extra, 0);
      // 얼굴이 안 오면 박자는 스스로 간다.
      final still = painter();
      await tester.pump(const Duration(milliseconds: 40));
      expect(painter().shouldRepaint(still), isTrue);
      await tester.pumpWidget(const SizedBox());
      await e.close();
    });

    test('손으로 미는 중·두 필터가 반씩 보일 때만 넘기는 중이다', () async {
      final e = engine(_Source());
      await e.open(_front);
      expect(e.liveLook.moving, isFalse);
      e.liveLook.setMoving(on: true);
      expect(e.liveLook.moving, isTrue);
      e.liveLook.setMoving(on: false);
      await e.setFilter(FilterLayer.original, right: FilterLayer.original, split: 0.4);
      expect(e.liveLook.moving, isTrue);
      await e.setFilter(FilterLayer.original);
      expect(e.liveLook.moving, isFalse);
      await e.close();
    });

    testWidgets('넘기는 동안의 가벼운 흐림·번짐은 멈춘 그림과 눈으로 구분하기 어렵다', (tester) async {
      final (still, light) = (await tester.runAsync(() async {
        const w = 240;
        const h = 320;
        final px = Uint8List(w * h * 4);
        for (var y = 0; y < h; y++) {
          for (var x = 0; x < w; x++) {
            // 살구색 바탕 + 부드러운 무늬 + 밝은 창문.
            final lit = x > 150 && x < 200 && y > 40 && y < 110;
            final n = 12 * ((x ~/ 9 + y ~/ 9).isEven ? 1 : -1);
            px.setAll(
              (y * w + x) * 4,
              lit ? const [250, 248, 240, 255] : [200 + n, 150 + n, 125 + n, 255],
            );
          }
        }
        final done = Completer<ui.Image>();
        ui.decodeImageFromPixels(px, w, h, ui.PixelFormat.rgba8888, done.complete);
        final input = await done.future;
        final prog = (await liveCameraProgram())!;
        Future<Uint8List> run({required bool moving}) async {
          final shader =
              liveShader(
                  prog,
                  blank: input,
                  left: noLiveLut,
                  fx: (
                    grain: 0,
                    grainSize: 0,
                    grainColor: 0,
                    vignette: 0,
                    halation: 0.4,
                    sparkle: 0,
                    sparkleSize: 0,
                    sparkleStyle: noEffects.sparkleStyle,
                    sparkleSource: noEffects.sparkleSource,
                    leak: noEffects.leak,
                    dust: 0,
                    bloom: 0.5,
                    bloomSize: 0.5,
                    flash: 0,
                    soft: 0.5,
                    softSize: 0.3,
                  ),
                  skin: (smooth: 0.7, texture: 0, warmth: 0, brightness: 0, shine: 0, detail: 0),
                  moving: moving,
                )
                ..setFloat(0, w.toDouble())
                ..setFloat(1, h.toDouble())
                ..setImageSampler(0, input);
          final rec = ui.PictureRecorder();
          Canvas(rec).drawRect(const Rect.fromLTWH(0, 0, 240, 320), Paint()..shader = shader);
          final out = await rec.endRecording().toImage(w, h);
          return (await out.toByteData())!.buffer.asUint8List();
        }

        return (await run(moving: false), await run(moving: true));
      }))!;
      var sum = 0;
      for (var i = 0; i < still.length; i++) {
        sum += (still[i] - light[i]).abs();
      }
      final mean = sum / (still.length * 3 / 4);
      expect(mean, inExclusiveRange(0, 2.5), reason: '다르게(가볍게) 그리되 평균 1% 안쪽');
    });
  });
}

class _FailingExporter extends RecordingExporter {
  @override
  Future<ExportResult> export(
    ExportRequest request, {
    CameraLens lens = CameraLens.rear,
    void Function(Canvas canvas, Size size)? overlay,
    List<FaceGeometry>? known,
  }) async => throw const EngineException(EngineErrorCode.unknown);
}
