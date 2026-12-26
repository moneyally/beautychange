// 찍는 방식 (ADR 0063): 왔다갔다(앞뒤로 도는 짧은 영상)·네컷·손 떼고.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/testing.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/features/camera/camera_controller.dart';
import 'package:beautychange/features/camera/live/camera_frame.dart';
import 'package:beautychange/features/camera/live/live_camera_engine.dart';
import 'package:beautychange/features/camera/shoot_way.dart';
import 'package:beautychange/features/camera/video/loop_shot.dart';
import 'package:beautychange/features/camera/video/recording_hud.dart';
import 'package:beautychange/features/camera/video/video_shot.dart';
import 'package:beautychange/features/camera/video/video_stage.dart';
import 'package:beautychange/features/collage/collage_page.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show IconButton, SnackBar;

import 'camera_live_test.dart' show FakeFaces;
import 'support/face_fixture.dart';
import 'support/fake_live_source.dart';
import 'support/fake_video.dart';
import 'support/test_app.dart';

/// 바로 선 [w]×[h] 그림을 옆으로 누운(또는 거울) NV21 로.
CameraFrame nv21Of(
  int w,
  int h,
  (int, int, int) Function(int x, int y) color, {
  int rotation = 0,
  bool mirror = false,
}) {
  final swap = rotation == 90 || rotation == 270;
  final (sw, sh) = swap ? (h, w) : (w, h);
  final px = Uint8List(sw * sh * 3 ~/ 2);
  final f = CameraFrame(
    width: sw,
    height: sh,
    format: FrameFormat.nv21,
    rotation: rotation,
    mirror: mirror,
    planes: [FramePlane(px, bytesPerRow: sw)],
  );
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final (r, g, b) = color(x, y);
      final luma = 0.299 * r + 0.587 * g + 0.114 * b;
      final (sx, sy) = f.sensorAt(x, y);
      px[sy * sw + sx] = luma.round();
      final c = sw * sh + (sy >> 1) * sw + (sx & ~1);
      px[c] = (128 + 0.713 * (r - luma)).round().clamp(0, 255);
      px[c + 1] = (128 + 0.564 * (b - luma)).round().clamp(0, 255);
    }
  }
  return f;
}

CameraFrame bgraOf(int w, int h, (int, int, int) Function(int x, int y) color) {
  final px = Uint8List(w * h * 4);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final (r, g, b) = color(x, y);
      px.setAll((y * w + x) * 4, [b, g, r, 255]);
    }
  }
  return CameraFrame(
    width: w,
    height: h,
    format: FrameFormat.bgra8888,
    planes: [FramePlane(px, bytesPerRow: w * 4, bytesPerPixel: 4)],
  );
}

/// BT.709 좁은 범위 NV12 의 한 점 → (r, g, b). 여기서 따로 계산한다.
(double, double, double) rgbOf(Uint8List nv12, int w, int h, int x, int y) {
  final l = (nv12[y * w + x] - 16) / 219;
  final c = w * h + (y ~/ 2) * w + (x & ~1);
  final cb = (nv12[c] - 128) / 224;
  final cr = (nv12[c + 1] - 128) / 224;
  final r = l + 1.5748 * cr;
  final b = l + 1.8556 * cb;
  final g = (l - 0.2126 * r - 0.0722 * b) / 0.7152;
  return (r * 255, g * 255, b * 255);
}

void main() {
  group('왔다갔다 묶기', () {
    test('앞으로 갔다가 되돌아온다 — 양 끝을 두 번 보여 주지 않아 멈칫하지 않는다', () {
      expect(loopOrder(4, rounds: 2), [0, 1, 2, 3, 2, 1, 0, 1, 2, 3, 2, 1]);
      expect(loopOrder(24), hasLength(46 * 3));
      final o = loopOrder(10);
      for (var i = 0; i < o.length; i++) {
        expect((o[i] - o[(i + 1) % o.length]).abs(), 1, reason: '되풀이해도 늘 옆 장면으로');
      }
    });

    test('찍은 것보다 1.5배 빠르게, 15~30장', () {
      expect(loopFps(21, const Duration(seconds: 1)), 30);
      expect(loopFps(13, const Duration(seconds: 1)), 18);
      expect(loopFps(7, const Duration(milliseconds: 1200)), 15);
    });

    test('얼굴은 그 장면이 보이는 시각마다 따라간다 (되돌아올 때도)', () {
      final faces = [
        for (var i = 0; i < 4; i++) [testFace(cx: 0.4 + i * 0.05)],
      ];
      final order = loopOrder(4, rounds: 1);
      final track = loopTrack(order, 20, faces: faces);
      const length = Duration(milliseconds: 300);
      double at(int ms) =>
          FaceGeometry.meanOf(track.facesAt(Duration(milliseconds: ms), length).single.leftEye).dx;
      expect(at(0), closeTo(0.30, 0.002));
      expect(at(150), closeTo(0.45, 0.002));
      expect(at(200), closeTo(0.40, 0.002), reason: '되돌아오는 중');
    });

    test('색이 그대로다: 누운 NV21·거울·BGRA 를 바로 세운 NV12 로', () {
      // 큰 색 칸 넷 (색은 반 크기라 경계는 안 본다).
      (int, int, int) quad(int x, int y) => x < 24
          ? (y < 32 ? (220, 60, 50) : (60, 180, 90))
          : (y < 32 ? (70, 90, 210) : (236, 200, 184));
      final frames = {
        '안드로이드 앞 카메라': nv21Of(48, 64, quad, rotation: 270, mirror: true),
        '안드로이드 뒤 카메라': nv21Of(48, 64, quad, rotation: 90),
        '아이폰': bgraOf(48, 64, quad),
      };
      for (final MapEntry(:key, :value) in frames.entries) {
        final c = loopCrop(value, 3 / 4);
        expect((c.w, c.h), (48, 64), reason: key);
        final out = nv12Of(value, c);
        expect(out, hasLength(48 * 64 * 3 ~/ 2));
        for (final (x, y) in [(10, 14), (10, 50), (38, 14), (38, 50)]) {
          final (r, g, b) = rgbOf(out, 48, 64, x, y);
          final want = quad(x, y);
          expect(r, closeTo(want.$1, 5), reason: '$key 빨강 $x,$y');
          expect(g, closeTo(want.$2, 5), reason: '$key 초록 $x,$y');
          expect(b, closeTo(want.$3, 5), reason: '$key 파랑 $x,$y');
        }
      }
    });

    test('화면 비율로 가운데를 자르고 크기는 16의 배수 (그것만 받는 폰이 있다), 자투리는 양쪽에서', () {
      final f = nv21Of(50, 80, (x, y) => (y < 15 || y >= 65) ? (0, 0, 0) : (200, 200, 200));
      final c = loopCrop(f, 1);
      expect((c.x, c.y, c.w, c.h), (1, 16, 48, 48));
      expect(nv12Of(f, c).take(48 * 48).every((v) => v > 150), isTrue);
      final tall = loopCrop(nv21Of(1080, 1920, (_, _) => (9, 9, 9)), 9 / 16);
      expect((tall.x, tall.y, tall.w, tall.h), (4, 0, 1072, 1920));
    });
  });

  group('왔다갔다 찍기 (실시간 엔진)', () {
    late Directory dir;
    late FakeCameraSource source;
    late FakeVideoRenderer maker;
    late DateTime now;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('bc_loop');
      source = FakeCameraSource();
      maker = FakeVideoRenderer();
      now = DateTime.utc(2026, 12, 26);
    });
    tearDown(() => dir.deleteSync(recursive: true));

    LiveCameraEngine engine({FakeFaces? faces, bool clips = true}) => LiveCameraEngine(
      source: source,
      exporter: DartExporter(),
      faces: faces,
      clips: clips ? maker : null,
      captureDir: () async => dir,
      clock: () => now,
    );

    /// 33ms 마다 한 장씩 [n] 장.
    Future<void> feed(int n, {bool mirror = false}) async {
      for (var i = 0; i < n; i++) {
        source.onFrame?.call(nv21Of(48, 64, (_, _) => (i * 5, 120, 90), mirror: mirror));
        now = now.add(const Duration(milliseconds: 33));
        await Future<void>.delayed(Duration.zero);
      }
    }

    test('1.2초 동안 0.05초마다 한 장씩 모아, 앞뒤로 세 번 도는 소리 없는 영상으로', () async {
      final e = engine();
      await e.open(const CameraConfig(lens: CameraLens.front));
      var taken = false;
      final shot = e.takeLoop(onTaken: () => taken = true);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await feed(30);
      expect(taken, isFalse);
      await feed(12);
      final s = await shot;
      expect(taken, isTrue);
      final job = maker.clips.single;
      final n = job.order.reduce((a, b) => a > b ? a : b) + 1;
      expect(n, inInclusiveRange(17, 25));
      expect(job.order, loopOrder(n));
      expect((job.width, job.height), (48, 64));
      expect(maker.clipBytes.single, n * 48 * 64 * 3 ~/ 2, reason: '장면이 빠짐없이 적혔다');
      expect(job.fps, inInclusiveRange(24, 30));
      expect(s.hasSound, isFalse);
      expect(s.path, job.outPath);
      expect(File(job.framesPath).existsSync(), isFalse, reason: '모은 장면 파일은 남기지 않는다');
      await e.close();
    });

    test('모으는 동안 장면을 크게 받고, 그 전에 부탁해 둔 작은 장면은 건너뛴다 (ADR 0072)', () async {
      final e = engine();
      await e.open(const CameraConfig(lens: CameraLens.front));
      final shot = e.takeLoop();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(source.edges, [LiveCameraEngine.loopEdge]);
      source.onFrame?.call(nv21Of(24, 32, (_, _) => (10, 10, 10)));
      await feed(42);
      await shot;
      expect((maker.clips.single.width, maker.clips.single.height), (48, 64));
      expect(source.edges.last, 0, reason: '다 모으면 다시 작게');
      await e.close();
    });

    test('누르고 있으면 2초까지 모으고, 손을 떼면 거기서 끝난다', () async {
      final e = engine();
      await e.open(const CameraConfig(lens: CameraLens.front));
      int scenes() => maker.clips.last.order.reduce((a, b) => a > b ? a : b) + 1;
      // 끝까지 누르면 2초치.
      var shot = e.takeLoop(most: loopMost);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await feed(66);
      await shot;
      expect(scenes(), inInclusiveRange(28, 41));
      // 0.8초쯤에 뗀다.
      shot = e.takeLoop(most: loopMost);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await feed(24);
      e.endLoop();
      await shot;
      expect(scenes(), inInclusiveRange(10, 17));
      // 너무 일찍 떼도 실패하지 않고 영상이 될 만큼은 채운다 — 채 시작하기 전에 떼도.
      shot = e.takeLoop(most: loopMost);
      e.endLoop();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await feed(20);
      await shot;
      expect(scenes(), loopLeast);
      await e.close();
    });

    test('얼굴 효과를 켰으면 장면마다 얼굴을 다시 찾아 영상에도 붙인다', () async {
      final finder = FakeFaces([testFace()]);
      final e = engine(faces: finder);
      await e.open(const CameraConfig(lens: CameraLens.front));
      await e.setFaceEffect(builtInFaceEffects.firstWhere((x) => x.id == 'cat_glitter'));
      final shot = e.takeLoop();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await feed(42);
      final s = await shot;
      expect(s.faceEffect?.id, 'cat_glitter');
      expect(
        s.track.facesAt(const Duration(milliseconds: 500), const Duration(seconds: 4)),
        hasLength(1),
      );
      await e.close();
    });

    test("'보이는 그대로 저장'을 끈 셀카는 거울을 푼다", () async {
      final e = engine();
      await e.open(const CameraConfig(lens: CameraLens.front, mirrorFront: false));
      final shot = e.takeLoop();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await feed(42, mirror: true);
      expect((await shot).flip, isFalse, reason: '장면을 적을 때 이미 풀었다');
      await e.close();
    });

    test('카메라가 멈추거나 장면이 모자라면 오류로 끝나고, 다시 찍을 수 있다', () async {
      final e = engine();
      await e.open(const CameraConfig(lens: CameraLens.front));
      final shot = e.takeLoop();
      final failed = expectLater(shot, throwsA(isA<EngineException>()));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await feed(3);
      await e.close();
      await failed;
      expect(maker.clips, isEmpty);
      expect(dir.listSync(), isEmpty);
      await e.open(const CameraConfig(lens: CameraLens.front));
      final again = e.takeLoop();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await feed(42);
      expect((await again).path, isNotEmpty);
      await e.close();
    });

    test('영상으로 묶을 수 없는 기기면 방식을 내놓지 않는다', () {
      expect(engine(clips: false).canLoop, isFalse);
      expect(engine().canLoop, isTrue);
    });
  });

  group('화면', () {
    Finder way(ShootWay w) => find.byKey(ValueKey('camera.way.${w.name}'));

    Future<(TestApp, _Camera)> open(WidgetTester tester, {AppSettings? settings}) async {
      final camera = _Camera();
      final app = TestApp(
        settings:
            settings ?? const AppSettings(onboardingDone: true, birthYear: 1998, micAsked: true),
        cameraEngine: camera,
        permissions: FakePermissionGateway(
          states: {
            PermissionKind.camera: PermissionState.granted,
            PermissionKind.microphone: PermissionState.granted,
          },
        ),
        extraOverrides: [videoStageProvider.overrideWithValue(FakeVideoStage.new)],
      );
      await app.pump(tester, location: Routes.camera);
      await tester.pump(const Duration(seconds: 2));
      return (app, camera);
    }

    Future<void> choose(WidgetTester tester, ShootWay w) async {
      await tester.tap(way(w));
      await tester.pump(const Duration(milliseconds: 300));
    }

    Future<void> shutter(WidgetTester tester) async {
      await tester.tapAt(tester.getCenter(find.byKey(const ValueKey('camera.shutter'))));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }

    CameraViewState stateOf(TestApp app) => app.container.read(cameraControllerProvider);

    testWidgets('왼쪽에 ∞·칸·⏹ 아이콘이 바로 보이고, 누르면 켜지고 다시 누르면 사진으로 돌아온다', (tester) async {
      final (_, camera) = await open(tester);
      final shutter = find.byKey(const ValueKey('camera.shutter'));
      Finder inShutter(ShootWay w) => find.descendant(of: shutter, matching: find.byIcon(w.icon));
      bool on(ShootWay w) => tester.widget<IconButton>(way(w)).isSelected!;
      for (final w in [ShootWay.loop, ShootWay.four, ShootWay.handsFree]) {
        expect(on(w), isFalse);
        expect(inShutter(w), findsNothing);
      }
      await choose(tester, ShootWay.loop);
      expect(on(ShootWay.loop), isTrue);
      expect(inShutter(ShootWay.loop), findsOneWidget, reason: '셔터에도 무엇을 찍을지 보인다');
      expect(find.text(en.shootLoopHint), findsOneWidget);
      // 다른 걸 누르면 바로 옮겨 간다.
      await choose(tester, ShootWay.four);
      expect((on(ShootWay.loop), on(ShootWay.four)), (false, true));
      await choose(tester, ShootWay.four);
      expect(on(ShootWay.four), isFalse);
      expect(find.text(en.shootLoopHint), findsNothing);
      await tester.tapAt(tester.getCenter(shutter));
      await tester.pump(const Duration(milliseconds: 100));
      expect(camera.captures, 1, reason: '사진으로 돌아왔다');
    });

    /// 셔터를 꾹 누르고 있기 시작한다. 뗄 때는 돌려준 것을 up.
    Future<TestGesture> press(WidgetTester tester) async {
      final g = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('camera.shutter'))),
      );
      await tester.pump(loopHoldFor + const Duration(milliseconds: 20));
      await tester.pump();
      return g;
    }

    testWidgets('왔다갔다: 꾹 누르는 동안 고리가 차고, 떼면 끝 → 확인 화면. 자물쇠와 시간은 안 보인다', (tester) async {
      final (app, camera) = await open(tester);
      await choose(tester, ShootWay.loop);
      final finger = await press(tester);
      expect((camera.loops, camera.most, camera.starts), (1, loopMost, 0));
      expect(stateOf(app).recording?.loop, isTrue);
      expect(find.byKey(const ValueKey('camera.video.ring')), findsOneWidget);
      expect(find.byKey(const ValueKey('camera.video.lock')), findsNothing);
      expect(find.byKey(const ValueKey('camera.video.time')), findsNothing);
      await tester.pump(const Duration(milliseconds: 700));
      expect(camera.ends, 0, reason: '누르고 있는 동안은 계속');
      await finger.up();
      await tester.pump();
      expect(camera.ends, 1, reason: '떼면 멈춘다');
      camera.taken!();
      await tester.pump();
      expect(stateOf(app).recording, isNull);
      camera.gate.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const ValueKey('camera.videoReview')), findsOneWidget);
      expect(find.byKey(const ValueKey('camera.videoReview.sound')), findsNothing);
    });

    testWidgets('왔다갔다에서 톡만 누르면 찍지 않고 꾹 누르라고 알려 준다', (tester) async {
      final (_, camera) = await open(tester);
      await choose(tester, ShootWay.loop);
      await shutter(tester);
      await tester.pump(const Duration(milliseconds: 400));
      expect((camera.loops, camera.captures), (0, 0));
      expect(
        find.descendant(of: find.byType(SnackBar), matching: find.text(en.shootLoopHint)),
        findsOneWidget,
      );
    });

    testWidgets('왔다갔다가 안 되면 알려 주고 그대로 다시 찍을 수 있다', (tester) async {
      final (app, camera) = await open(tester);
      camera.fails = true;
      await choose(tester, ShootWay.loop);
      final finger = await press(tester);
      await finger.up();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(en.shootLoopFailed), findsOneWidget);
      expect(stateOf(app).capturing, isFalse);
      expect(stateOf(app).status, CameraStatus.ready);
    });

    testWidgets('네컷: 3초마다 저절로 네 장 → 네컷 틀에 담겨 열린다', (tester) async {
      final (app, camera) = await open(tester);
      await choose(tester, ShootWay.four);
      await shutter(tester);
      expect(camera.captures, 0);
      expect(find.byKey(const ValueKey('camera.four')), findsOneWidget);
      for (var i = 1; i <= 4; i++) {
        for (var s = 0; s < 3; s++) {
          await tester.pump(const Duration(seconds: 1));
        }
        await tester.pump();
        expect(camera.captures, i);
        expect(stateOf(app).lastCapture, isNull, reason: '한 장마다 확인 화면이 뜨지 않는다');
      }
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      final page = tester.widget<CollagePage>(find.byType(CollagePage));
      expect(page.photos, hasLength(4));
      expect(page.layout, 'strip_card');
      expect(builtInCollages.any((l) => l.id == page.layout && l.photos == 4), isTrue);
    });

    testWidgets('네컷은 찍다가 셔터·뒤로로 그만둘 수 있고, 카메라에서 나가지 않는다', (tester) async {
      final (_, camera) = await open(tester);
      await choose(tester, ShootWay.four);
      await shutter(tester);
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(seconds: 1));
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const ValueKey('camera.four')), findsNothing);
      final had = camera.captures;
      await tester.pump(const Duration(seconds: 8));
      expect(camera.captures, had, reason: '그만두면 더 안 찍는다');
      expect(find.byKey(const ValueKey('camera.shutter')), findsOneWidget);
      await shutter(tester);
      expect(find.byKey(const ValueKey('camera.four')), findsOneWidget);
      await shutter(tester);
      expect(find.byKey(const ValueKey('camera.four')), findsNothing, reason: '셔터를 다시 눌러도');
    });

    testWidgets('무료 사용자가 PRO 얼굴 효과로 네컷을 누르면 먼저 묻고, 빼고 찍을 수 있다', (tester) async {
      final (app, camera) = await open(tester);
      final pro = builtInFaceEffects.firstWhere((e) => e.tier == ToolTier.pro);
      await app.container.read(cameraControllerProvider.notifier).setFaceEffect(pro);
      await tester.pump(const Duration(milliseconds: 300));
      await choose(tester, ShootWay.four);
      await shutter(tester);
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text(en.shootFourProTitle), findsOneWidget);
      expect(find.byKey(const ValueKey('camera.four')), findsNothing);
      await tester.tap(find.text(en.shootFourWithout));
      await tester.pump(const Duration(milliseconds: 600));
      expect(stateOf(app).faceEffect, isNull);
      expect(find.byKey(const ValueKey('camera.four')), findsOneWidget);
      expect(camera.captures, 0);
      await shutter(tester);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('타이머는 부메랑·손 떼고에도 먹힌다: 3초 세고 시작, 세는 중에 셔터를 누르면 그만', (tester) async {
      final (_, camera) = await open(tester);
      await tester.tap(find.byTooltip(en.cameraTimer));
      await tester.pump();
      for (final (w, started) in [
        (ShootWay.loop, () => camera.loops),
        (ShootWay.handsFree, () => camera.starts),
      ]) {
        await choose(tester, w);
        await shutter(tester);
        expect(find.text('3'), findsOneWidget, reason: w.name);
        await shutter(tester);
        await tester.pump(const Duration(seconds: 4));
        expect(started(), 0, reason: '${w.name}: 그만뒀다');
        await shutter(tester);
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        expect(started(), 0, reason: '${w.name}: 아직 세는 중');
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();
        expect(started(), 1, reason: w.name);
        if (w == ShootWay.loop) {
          // 찍고 확인 화면까지 갔다가 다시 찍기로 돌아온다.
          camera.taken!();
          camera.gate.complete();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          await tester.binding.handlePopRoute();
          await tester.pump(const Duration(milliseconds: 400));
        }
      }
    });

    testWidgets('네컷은 타이머를 10초로 하면 한 장마다 10초씩 센다', (tester) async {
      final (_, camera) = await open(tester);
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.byTooltip(en.cameraTimer));
        await tester.pump();
      }
      await choose(tester, ShootWay.four);
      await shutter(tester);
      expect(find.text('10'), findsOneWidget);
      for (var i = 1; i <= 2; i++) {
        for (var s = 0; s < 9; s++) {
          await tester.pump(const Duration(seconds: 1));
        }
        expect(camera.captures, i - 1);
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();
        expect(camera.captures, i);
      }
      await shutter(tester);
    });

    testWidgets('손 떼고: 한 번 누르면 시작, 다시 누르면 끝', (tester) async {
      final (app, camera) = await open(tester);
      await choose(tester, ShootWay.handsFree);
      await shutter(tester);
      expect(camera.starts, 1);
      expect(stateOf(app).recording?.locked, isTrue);
      await tester.pump(const Duration(seconds: 3));
      await tester.tap(find.byKey(const ValueKey('camera.video.stop')), warnIfMissed: false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(camera.stops, 1);
      expect(find.byKey(const ValueKey('camera.videoReview')), findsOneWidget);
    });
  });
}

/// 왔다갔다도 찍는 가짜 카메라.
class _Camera extends FakeVideoCamera implements LoopCameraEngine {
  int loops = 0;
  int ends = 0;
  Duration? most;
  bool fails = false;
  Completer<void> gate = Completer();
  void Function()? taken;

  @override
  bool get canLoop => true;

  @override
  void endLoop() => ends++;

  @override
  Future<VideoShot> takeLoop({Duration most = loopTake, void Function()? onTaken}) async {
    loops++;
    this.most = most;
    if (fails) throw const EngineException(EngineErrorCode.busy);
    taken = onTaken;
    await gate.future;
    return VideoShot(
      path: '/fake/loop.mp4',
      lens: CameraLens.front,
      flip: false,
      frame: const Size(1080, 1440),
      aspectRatio: 3 / 4,
      layer: FilterLayer.original,
      beauty: const [],
      track: OverlayTrack(),
      takenAt: DateTime(2026, 12, 26),
      hasSound: false,
    );
  }
}
