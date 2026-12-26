// 차례가 꼬이는 때 (2026-12-26): 천천히 열리고 닫히고 찍히는 카메라에서 — 닫는 중에 돌아오기·뒤집기 연타·
// 여는 도중 나가기·찍자마자 폰 내리기(PRO 효과 판정)·녹화 시작 전에 손 떼기·네컷 중 앱 나가기 · 찍은 파일 치우기.
import 'dart:async';
import 'dart:io';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/testing.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/features/camera/camera_controller.dart';
import 'package:beautychange/features/camera/live/camera_source.dart';
import 'package:beautychange/features/camera/live/fallback_camera_engine.dart';
import 'package:beautychange/features/camera/live/live_camera_engine.dart';
import 'package:beautychange/features/camera/shoot_way.dart';
import 'package:beautychange/features/camera/video/video_stage.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'camera_live_test.dart' show RecordingExporter;
import 'support/fake_live_source.dart';
import 'support/fake_video.dart';
import 'support/test_app.dart';

/// 닫기·렌즈 바꾸기·찍기가 느린 카메라. 실시간 엔진처럼 무엇을 그렸는지도 안다 ([live] 일 때).
class _Slow extends FakeVideoCamera implements LiveCameraView {
  new({this.live = false});

  final bool live;
  Completer<void>? closeGate;
  Completer<void>? lensGate;
  Completer<void>? shotGate;
  int switches = 0;

  /// 찍으면 돌려줄 진짜 파일 (없으면 가짜 이름).
  CaptureResult? shot;

  int ready = 0;
  final List<bool> covers = [];

  @override
  late final LiveLook? liveLook = live ? LiveLook() : null;
  @override
  FaceEffectDef? drawnFaceEffect;
  @override
  void readyToShoot() => ready++;
  @override
  void setCovered({required bool covered}) => covers.add(covered);
  @override
  bool setAspectRatio(double ratio) => false;

  @override
  bool setSilent({required bool silent}) => false;

  @override
  Future<void> close() async {
    await closeGate?.future;
    await super.close();
  }

  @override
  Future<CameraSession> switchLens(CameraLens lens) async {
    switches++;
    await lensGate?.future;
    return await super.switchLens(lens);
  }

  @override
  Future<CaptureResult> capture() async {
    await shotGate?.future;
    final r = await super.capture();
    return shot ?? r;
  }
}

/// 마이크 상태를 천천히 알려 주는 폰.
class _SlowMic extends FakePermissionGateway {
  new({super.states});
  Completer<void>? gate;

  @override
  Future<PermissionState> status(PermissionKind kind) async {
    if (kind == PermissionKind.microphone) await gate?.future;
    return await super.status(kind);
  }
}

class _SlowSource extends FakeCameraSource {
  final Completer<void> gate = Completer();

  @override
  Future<CameraSourceInfo> open(
    CameraLens lens, {
    bool sound = false,
    double aspect = 3 / 4,
    bool photo = false,
  }) async {
    await gate.future;
    return await super.open(lens, sound: sound, aspect: aspect, photo: photo);
  }
}

const _face = FacesDetected([
  FaceBox(trackId: 1, left: 0.2, top: 0.2, right: 0.8, bottom: 0.8, wearsGlasses: false),
]);

Future<(TestApp, _SlowMic)> _open(WidgetTester tester, CameraEngine camera) async {
  final gateway = _SlowMic(
    states: {
      PermissionKind.camera: PermissionState.granted,
      PermissionKind.microphone: PermissionState.granted,
      PermissionKind.photosAdd: PermissionState.notRequired,
    },
  );
  final app = TestApp(
    settings: const AppSettings(onboardingDone: true, birthYear: 1998, micAsked: true),
    cameraEngine: camera,
    permissions: gateway,
    extraOverrides: [videoStageProvider.overrideWithValue(FakeVideoStage.new)],
  );
  await app.pump(tester, location: Routes.camera);
  await tester.pump(const Duration(seconds: 2));
  return (app, gateway);
}

CameraViewState _state(TestApp app) => app.container.read(cameraControllerProvider);
CameraController _camera(TestApp app) => app.container.read(cameraControllerProvider.notifier);
final Finder _shutter = find.byKey(const ValueKey('camera.shutter'));

void main() {
  final pro = builtInFaceEffects.firstWhere((e) => e.tier == ToolTier.pro && !e.isGlasses);

  group('열고 닫기', () {
    testWidgets('카메라가 닫히는 중에 돌아오면, 다 닫힌 다음 다시 열어 까만 화면에 남지 않는다', (tester) async {
      final camera = _Slow();
      final (app, _) = await _open(tester, camera);
      final gate = camera.closeGate = Completer<void>();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(camera.opens, 1, reason: '아직 닫는 중');
      camera.closeGate = null;
      gate.complete();
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      expect((_state(app).status, camera.closed, camera.opens), (CameraStatus.ready, false, 2));
    });

    testWidgets('돌아왔다가 닫히기 전에 또 나가면 열지 않는다', (tester) async {
      final camera = _Slow();
      final (app, _) = await _open(tester, camera);
      final gate = camera.closeGate = Completer<void>();
      for (final s in [
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
        AppLifecycleState.inactive,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(s);
        await tester.pump();
      }
      gate.complete();
      await tester.pump(const Duration(seconds: 1));
      expect((camera.opens, camera.closed), (1, true));
      expect(_state(app).status, CameraStatus.idle);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(seconds: 1));
      expect(_state(app).status, CameraStatus.ready);
    });

    testWidgets('열리는 도중 카메라 화면에서 나가면 다 열린 뒤 꺼진다', (tester) async {
      final source = _SlowSource();
      final live = LiveCameraEngine(source: source, exporter: RecordingExporter());
      final (app, _) = await _open(
        tester,
        FallbackCameraEngine(FakeCameraEngine(failWith: EngineErrorCode.unsupported), live),
      );
      expect(_state(app).status, CameraStatus.opening);
      app.router.go(Routes.home);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      source.gate.complete();
      await tester.pump(const Duration(seconds: 1));
      expect((source.opens, source.closed), (1, true));
      expect(tester.takeException(), isNull);
    });

    testWidgets('앞뒤 바꾸기를 연달아 눌러도 한 번만 바꾼다', (tester) async {
      final camera = _Slow();
      final (app, _) = await _open(tester, camera);
      final from = _state(app).lens;
      final gate = camera.lensGate = Completer<void>();
      unawaited(_camera(app).flip());
      unawaited(_camera(app).flip());
      unawaited(_camera(app).flip());
      await tester.pump();
      gate.complete();
      await tester.pump(const Duration(seconds: 1));
      expect(camera.switches, 1);
      expect(_state(app).lens, isNot(from));
      expect(_state(app).lens, camera.lens);
      await _camera(app).flip();
      expect(_state(app).lens, from, reason: '다 바뀐 뒤엔 다시 된다');
    });
  });

  group('찍는 순간의 PRO 효과', () {
    Future<CameraViewState> shoot(
      WidgetTester tester,
      _Slow camera, {
      required FacesDetected at,
      required FacesDetected after,
    }) async {
      final (app, _) = await _open(tester, camera);
      await _camera(app).setFaceEffect(pro);
      camera.emit(at);
      await tester.pump();
      final gate = camera.shotGate = Completer<void>();
      unawaited(_camera(app).capture());
      await tester.pump();
      camera.emit(after);
      await tester.pump();
      gate.complete();
      await tester.pump(const Duration(milliseconds: 300));
      return _state(app);
    }

    testWidgets('찍자마자 폰을 내려 얼굴이 사라져도 PRO 효과로 찍은 사진이다', (tester) async {
      final s = await shoot(tester, _Slow(), at: _face, after: const FacesDetected([]));
      expect(s.lastCapture, isNotNull);
      expect(s.capturedFaceEffect, pro);
    });

    testWidgets('얼굴 없이 찍고 나서 얼굴이 들어온 사진은 막지 않는다', (tester) async {
      final s = await shoot(tester, _Slow(), at: const FacesDetected([]), after: _face);
      expect(s.lastCapture, isNotNull);
      expect(s.capturedFaceEffect, isNull);
    });

    testWidgets('실시간 엔진은 사진에 실제로 그려 넣은 것을 믿는다', (tester) async {
      final drew = _Slow(live: true)..drawnFaceEffect = pro;
      final s = await shoot(
        tester,
        drew,
        at: const FacesDetected([]),
        after: const FacesDetected([]),
      );
      expect(s.capturedFaceEffect, pro);
    });

    testWidgets('실시간 엔진이 얼굴이 없어 못 그렸으면 막지 않는다', (tester) async {
      final s = await shoot(tester, _Slow(live: true), at: _face, after: _face);
      expect(s.capturedFaceEffect, isNull);
    });
  });

  group('덜 그리기', () {
    testWidgets('얼굴이 계속 와도 있음·없음·안경이 바뀔 때만 화면에 알린다', (tester) async {
      final camera = _Slow();
      final (app, _) = await _open(tester, camera);
      var told = 0;
      final sub = app.container.listen(cameraControllerProvider, (_, _) => told++);
      for (var i = 0; i < 30; i++) {
        camera.emit(
          FacesDetected([
            FaceBox(
              trackId: 1,
              left: 0.2 + i * 0.01,
              top: 0.2,
              right: 0.8,
              bottom: 0.8,
              wearsGlasses: false,
            ),
          ]),
        );
        await tester.pump();
      }
      expect(told, 1, reason: '서른 번 와도 한 번 (예전엔 30번)');
      camera.emit(const FacesDetected([]));
      await tester.pump();
      expect((told, _state(app).faces.length), (2, 0));
      sub.close();
    });

    testWidgets('두 손가락 확대는 카메라엔 그대로, 화면은 글자가 바뀔 때만', (tester) async {
      final camera = _Slow();
      final (app, _) = await _open(tester, camera);
      var told = 0;
      final sub = app.container.listen(cameraControllerProvider, (_, _) => told++);
      for (var i = 1; i <= 100; i++) {
        await _camera(app).setZoom(1 + i * 0.005);
      }
      expect(camera.zoom, closeTo(1.5, 1e-9));
      expect(_camera(app).zoom, closeTo(1.5, 1e-9));
      expect(told, lessThanOrEqualTo(7), reason: '1.0 → 1.5 (예전엔 100번)');
      expect(_state(app).zoom.toStringAsFixed(1), '1.5');
      sub.close();
    });

    testWidgets('셔터에 손이 닿으면 미리 준비하고, 필터 띠를 미는 동안만 가볍게 그린다', (tester) async {
      final camera = _Slow(live: true);
      await _open(tester, camera);
      final look = camera.liveLook!;
      final g = await tester.startGesture(tester.getCenter(_shutter));
      expect(camera.ready, 1);
      await g.moveBy(const Offset(-40, 0));
      await tester.pump();
      await g.moveBy(const Offset(-40, 0));
      await tester.pump();
      expect(look.moving, isTrue);
      await g.up();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(look.moving, isFalse);
    });

    testWidgets('찍은 사진·영상을 보는 동안엔 카메라가 쉬고, 다시 찍기로 돌아오면 깨운다', (tester) async {
      final camera = _Slow(live: true);
      final (app, _) = await _open(tester, camera);
      await _camera(app).capture();
      await tester.pump();
      expect(camera.covers, [true]);
      _camera(app).clearCapture();
      await tester.pump();
      expect(camera.covers, [true, false]);
      await _camera(app).startVideo(sound: false);
      await tester.pump(const Duration(seconds: 2));
      await _camera(app).finishVideo();
      await tester.pump(const Duration(milliseconds: 300));
      expect(_state(app).lastVideo, isNotNull);
      expect(camera.covers.last, isTrue);
      _camera(app).clearVideo();
      await tester.pump();
      expect(camera.covers.last, isFalse);
    });
  });

  testWidgets('꾹 눌렀다가 녹화가 시작되기 전에 손을 떼면 사진 한 장이고, 녹화는 켜지지 않는다', (tester) async {
    final camera = _Slow();
    final (app, gateway) = await _open(tester, camera);
    final gate = gateway.gate = Completer<void>();
    final g = await tester.startGesture(tester.getCenter(_shutter));
    await tester.pump(const Duration(milliseconds: 600));
    await g.up();
    await tester.pump();
    gate.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect((camera.starts, camera.recording, camera.captures), (0, false, 1));
    expect(_state(app).recording, isNull);
    expect(_state(app).lastCapture, isNotNull);
  });

  testWidgets('네컷을 세는 중에 앱이 뒤로 가면 네컷을 접고, 돌아와서 다시 찍을 수 있다', (tester) async {
    final camera = _Slow();
    final (app, _) = await _open(tester, camera);
    await tester.tap(find.byKey(ValueKey('camera.way.${ShootWay.four.name}')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tapAt(tester.getCenter(_shutter));
    await tester.pump(const Duration(milliseconds: 500));
    final four = find.byKey(const ValueKey('camera.four'));
    expect(four, findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 1));
    expect(four, findsNothing);
    expect(_state(app).status, CameraStatus.ready);
    await tester.tapAt(tester.getCenter(_shutter));
    await tester.pump(const Duration(milliseconds: 500));
    expect(four, findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(camera.captures, 1);
    await tester.tapAt(tester.getCenter(_shutter));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('다시 찍기는 찍은 파일을 지우고, 편집기로 가면 그 파일만 남긴다', (tester) async {
    final dir = Directory.systemTemp.createTempSync('bc_shot');
    addTearDown(() => dir.deleteSync(recursive: true));
    final camera = _Slow();
    final (app, _) = await _open(tester, camera);
    Future<(File, File)> shoot(String name) async {
      final done = File('${dir.path}/$name.jpg')..writeAsBytesSync([1]);
      final raw = File('${dir.path}/${name}_raw.jpg')..writeAsBytesSync([1]);
      camera.shot = CaptureResult(
        path: done.path,
        width: 1,
        height: 1,
        lens: CameraLens.front,
        silent: true,
        rawPath: raw.path,
      );
      await _camera(app).capture();
      return (done, raw);
    }

    // 지우기는 뒤에서 끝난다.
    Future<void> gone(List<File> files) => tester.runAsync(() async {
      for (var i = 0; i < 100 && files.any((f) => f.existsSync()); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });

    final (a, aRaw) = await shoot('a');
    _camera(app).clearCapture();
    await gone([a, aRaw]);
    expect((a.existsSync(), aRaw.existsSync()), (false, false));
    final (b, bRaw) = await shoot('b');
    _camera(app).clearCapture(keep: {bRaw.path});
    await gone([b]);
    expect((b.existsSync(), bRaw.existsSync()), (false, true));
  });
}
