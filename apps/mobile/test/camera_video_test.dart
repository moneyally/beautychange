import 'dart:async';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/testing.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/features/camera/camera_controller.dart';
import 'package:beautychange/features/camera/fx/face_smooth.dart';
import 'package:beautychange/features/camera/live/live_camera_engine.dart';
import 'package:beautychange/features/camera/video/recording_hud.dart';
import 'package:beautychange/features/camera/video/video_shot.dart';
import 'package:beautychange/features/camera/video/video_stage.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_effects.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/face_fixture.dart';
import 'support/fake_live_source.dart';
import 'support/fake_video.dart';
import 'support/test_app.dart';

const ValueKey<String> _review = ValueKey('camera.videoReview');
const ValueKey<String> _time = ValueKey('camera.video.time');

class _Rig {
  new({bool mic = true, AppSettings? settings, this.stageFails = false})
    : app = null,
      camera = FakeVideoCamera() {
    app = TestApp(
      settings:
          settings ?? const AppSettings(onboardingDone: true, birthYear: 1998, micAsked: true),
      cameraEngine: camera,
      permissions: FakePermissionGateway(
        states: {
          PermissionKind.camera: PermissionState.granted,
          PermissionKind.photosAdd: PermissionState.notRequired,
          if (mic) PermissionKind.microphone: PermissionState.granted,
        },
      ),
      extraOverrides: [
        videoRendererProvider.overrideWithValue(renderer),
        videoStageProvider.overrideWithValue(
          (path) => stage = FakeVideoStage(path, fails: stageFails),
        ),
      ],
    );
  }

  late TestApp? app;
  final FakeVideoCamera camera;
  final bool stageFails;
  final FakeVideoRenderer renderer = FakeVideoRenderer();
  FakeVideoStage? stage;

  Future<void> open(WidgetTester tester) async {
    await app!.pump(tester, location: Routes.camera);
    await tester.pump(const Duration(seconds: 2));
  }

  CameraViewState get state => app!.container.read(cameraControllerProvider);

  /// 셔터 한가운데.
  Offset shutter(WidgetTester tester) =>
      tester.getCenter(find.byKey(const ValueKey('camera.shutter')));

  Future<TestGesture> hold(WidgetTester tester) async {
    final g = await tester.startGesture(shutter(tester));
    await tester.pump(videoHoldFor + const Duration(milliseconds: 20));
    await tester.pump();
    return g;
  }

  Future<void> record(WidgetTester tester, {int seconds = 3}) async {
    final g = await hold(tester);
    await tester.pump(Duration(seconds: seconds));
    await g.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }
}

void main() {
  setUp(resetGrainTiles);

  group('셔터', () {
    testWidgets('톡 누르면 사진이고 동영상은 시작하지 않는다', (tester) async {
      final r = _Rig();
      await r.open(tester);
      await tester.tapAt(r.shutter(tester));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(r.camera.starts, 0);
      expect(r.state.lastCapture, isNotNull);
    });

    testWidgets('꾹 누르면 찍기 시작하고 손을 떼면 끝나 확인 화면이 뜬다', (tester) async {
      final r = _Rig();
      await r.open(tester);
      final g = await r.hold(tester);
      expect(r.camera.recording, isTrue);
      expect(find.byKey(_time), findsOneWidget);
      await tester.pump(const Duration(seconds: 7));
      expect(tester.widget<Text>(find.byKey(_time)).data, '0:07');
      await g.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(r.camera.stops, 1);
      expect(find.byKey(_time), findsNothing);
      expect(find.byKey(_review), findsOneWidget);
      expect(r.stage!.playing, isTrue);
      final e = r.app!.analytics.named('camera_video').single;
      expect(e['locked'], false);
      expect(e['sound'], true);
    });

    testWidgets('옆으로 밀면 고정돼 손을 떼도 계속 찍히고, 다시 누르면 끝난다', (tester) async {
      final r = _Rig();
      await r.open(tester);
      final g = await r.hold(tester);
      expect(find.byKey(const ValueKey('camera.video.lock')), findsOneWidget);
      // 누르는 동안엔 필터 동그라미를 가리지 않는다.
      expect(find.byKey(const ValueKey('camera.video.stop')), findsNothing);
      await g.moveBy(const Offset(videoLockDrag + 5, 0));
      await tester.pump();
      expect(find.byKey(const ValueKey('camera.video.lock')), findsNothing);
      expect(find.byKey(const ValueKey('camera.video.stop')), findsOneWidget);
      await g.up();
      await tester.pump(const Duration(seconds: 4));
      expect(r.camera.recording, isTrue);
      await tester.tapAt(tester.getCenter(find.byKey(const ValueKey('camera.video.ring'))));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(r.camera.recording, isFalse);
      expect(find.byKey(_review), findsOneWidget);
      expect(r.app!.analytics.named('camera_video').single['locked'], true);
    });

    testWidgets('누른 채 위로 밀면 확대된다', (tester) async {
      final r = _Rig();
      await r.open(tester);
      final g = await r.hold(tester);
      await g.moveBy(const Offset(0, -180));
      await tester.pump();
      expect(r.state.zoom, r.state.maxZoom < 2 ? r.state.maxZoom : closeTo(2, 0.01));
      await tester.pump(const Duration(seconds: 2));
      await g.up();
      await tester.pump(const Duration(milliseconds: 400));
    });

    testWidgets('1초도 안 돼 떼면 동영상은 버리고 사진 한 장', (tester) async {
      final r = _Rig();
      await r.open(tester);
      final g = await r.hold(tester);
      await tester.pump(const Duration(milliseconds: 300));
      await g.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(r.camera.stops, 1);
      expect(r.state.lastVideo, isNull);
      expect(r.state.lastCapture, isNotNull);
      expect(r.app!.analytics.named('camera_video'), isEmpty);
    });

    testWidgets('정해 둔 길이가 다 차면 저절로 끝난다', (tester) async {
      final r = _Rig();
      await r.open(tester);
      final g = await r.hold(tester);
      await tester.pump(const Duration(seconds: 59));
      expect(r.camera.recording, isTrue);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(milliseconds: 400));
      expect(r.camera.recording, isFalse);
      expect(find.byKey(_review), findsOneWidget);
      await g.up();
      await tester.pump();
      expect(r.camera.stops, 1);
    });

    testWidgets('찍는 동안엔 도구·필터 띠가 숨고 화면을 밀어도 필터가 안 바뀐다', (tester) async {
      final r = _Rig();
      await r.open(tester);
      final before = r.state.index;
      final g = await r.hold(tester);
      await g.moveBy(const Offset(videoLockDrag + 5, 0));
      await g.up();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byTooltip(en.cameraTimer), findsNothing);
      await tester.dragFrom(const Offset(300, 300), const Offset(-250, 0));
      await tester.pump(const Duration(milliseconds: 500));
      expect(r.state.index, before);
      await r.app!.container.read(cameraControllerProvider.notifier).finishVideo();
      await tester.pump(const Duration(milliseconds: 400));
    });

    testWidgets('찍는 중에 앱이 뒤로 가면 거기까지 찍은 것이 남는다', (tester) async {
      final r = _Rig();
      await r.open(tester);
      final g = await r.hold(tester);
      await g.moveBy(const Offset(videoLockDrag + 5, 0));
      await g.up();
      await tester.pump(const Duration(seconds: 3));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(milliseconds: 400));
      expect(r.camera.stops, 1);
      expect(find.byKey(_review), findsOneWidget);
    });

    testWidgets('못 시작하면 알려 주고 사진은 계속 찍을 수 있다', (tester) async {
      final r = _Rig();
      r.camera.startError = const EngineException(EngineErrorCode.unknown);
      await r.open(tester);
      final g = await r.hold(tester);
      await tester.pump(const Duration(milliseconds: 300));
      await g.up();
      await tester.pump();
      expect(find.text(en.cameraVideoFailed), findsOneWidget);
      await tester.tapAt(r.shutter(tester));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(r.state.lastCapture, isNotNull);
    });
  });

  group('마이크', () {
    testWidgets('처음 꾹 누를 때 한 번만 묻고, 허락하면 카메라를 다시 열어 소리를 담는다', (tester) async {
      final r = _Rig(
        mic: false,
        settings: const AppSettings(onboardingDone: true, birthYear: 1998),
      );
      await r.open(tester);
      final g = await r.hold(tester);
      await tester.pump(const Duration(milliseconds: 400));
      await g.up();
      expect(r.camera.starts, 0);
      expect(find.text(en.permMicTitle), findsOneWidget);
      final opens = r.camera.opens;
      await tester.tap(find.text(en.permMicAllow));
      await tester.pumpAndSettle();
      expect(find.text(en.cameraVideoAgain), findsOneWidget);
      expect(r.camera.opens, opens + 1);
      await r.record(tester);
      expect(r.camera.starts, 1);
      expect(find.text(en.cameraVideoNoSound), findsNothing);
    });

    testWidgets('나중에를 누르면 다시 묻지 않고 소리 없이 찍으며 그렇게 적어 준다', (tester) async {
      final r = _Rig(
        mic: false,
        settings: const AppSettings(onboardingDone: true, birthYear: 1998),
      );
      await r.open(tester);
      final g = await r.hold(tester);
      await tester.pump(const Duration(milliseconds: 400));
      await g.up();
      await tester.tap(find.text(en.commonLater));
      await tester.pumpAndSettle();
      final h = await r.hold(tester);
      expect(find.text(en.permMicTitle), findsNothing);
      expect(r.camera.recording, isTrue);
      expect(find.text(en.cameraVideoNoSound), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await h.up();
      await tester.pump(const Duration(milliseconds: 400));
    });
  });

  group('안내', () {
    testWidgets('꾹 누르면 동영상 안내는 한 번 찍고 나면 사라진다', (tester) async {
      final r = _Rig();
      await r.open(tester);
      const hint = ValueKey('camera.video.hint');
      expect(find.byKey(hint), findsOneWidget);
      await r.record(tester);
      await tester.tap(find.byKey(const ValueKey('camera.videoReview.retake')));
      await tester.pumpAndSettle();
      expect(find.byKey(hint), findsNothing);
      expect(r.app!.container.read(appSettingsProvider).videoTried, isTrue);
    });

    for (final size in const [Size(411, 914), Size(360, 780), Size(393, 852), Size(360, 640)]) {
      testWidgets('안내가 미리보기 아래 모서리에 걸치지 않는다: ${size.width} × ${size.height}', (tester) async {
        final r = _Rig();
        await r.open(tester);
        await tester.binding.setSurfaceSize(size);
        await tester.pump(const Duration(milliseconds: 400));
        final hint = tester.getRect(find.byKey(const ValueKey('camera.video.hint')));
        final photo = tester.getRect(find.byKey(const ValueKey('camera.rotation')));
        expect(hint.bottom, lessThan(photo.bottom), reason: '사진 안에');
        expect(
          hint.overlaps(tester.getRect(find.byKey(const ValueKey('camera.shutter')))),
          isFalse,
        );
      });
    }

    testWidgets('동영상을 못 찍는 엔진이면 안내도 꾹 누르기도 없다', (tester) async {
      final app = TestApp();
      await app.pump(tester, location: Routes.camera);
      expect(find.byKey(const ValueKey('camera.video.hint')), findsNothing);
      final g = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('camera.shutter'))),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(find.byKey(_time), findsNothing);
      await g.up();
      await tester.pump(const Duration(milliseconds: 400));
    });
  });

  group('확인 화면', () {
    testWidgets('저장하면 구워서 앨범에 넣고 카메라로 돌아간다. 굽는 동안 진행이 보이고 재생은 멈춘다', (tester) async {
      final r = _Rig();
      await r.open(tester);
      await r.record(tester);
      expect(r.state.status, CameraStatus.idle, reason: '확인하는 동안 카메라·마이크를 놓는다');
      r.renderer.gate = Completer();
      await tester.tap(find.byKey(const ValueKey('camera.videoReview.save')));
      await tester.pump();
      await tester.pump();
      r.renderer.progress!(0.42);
      await tester.pump();
      expect(find.text(en.videoSaving(42)), findsOneWidget);
      expect(r.stage!.playing, isFalse);
      r.renderer.gate!.complete();
      await tester.pumpAndSettle();
      final job = r.renderer.jobs.single;
      expect((job.width, job.height), (1080, 1440));
      expect(job.crop.height, closeTo(0.75, 1e-9));
      expect(job.sound, isTrue);
      expect(r.app!.media.saved, [job.outPath]);
      expect(find.text(en.captureSavedToast), findsOneWidget);
      expect(find.byKey(_review), findsNothing);
      expect(r.state.status, CameraStatus.ready);
      expect(r.app!.analytics.named('camera_video_save').single['ending'], EvEnding.saved.wire);
    });

    testWidgets('그만두기를 누르면 굽기를 멈추고 영상은 그대로 있다', (tester) async {
      final r = _Rig();
      await r.open(tester);
      await r.record(tester);
      r.renderer.gate = Completer();
      await tester.tap(find.byKey(const ValueKey('camera.videoReview.save')));
      await tester.pump();
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('camera.videoReview.cancel')));
      await tester.pumpAndSettle();
      expect(r.renderer.cancels, 1);
      expect(find.byKey(_review), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(r.app!.media.saved, isEmpty);
      expect(r.stage!.playing, isTrue);
    });

    testWidgets('굽기에 실패하면 알려 주고 앨범에 넣지 않는다', (tester) async {
      final r = _Rig();
      r.renderer.failWith = EngineErrorCode.unknown;
      await r.open(tester);
      await r.record(tester);
      await tester.tap(find.byKey(const ValueKey('camera.videoReview.save')));
      await tester.pumpAndSettle();
      expect(find.text(en.videoSaveFailed), findsOneWidget);
      expect(r.app!.media.saved, isEmpty);
      expect(find.byKey(_review), findsOneWidget);
    });

    testWidgets('공유는 앨범에 넣지 않고, 이어서 저장해도 다시 굽지 않는다', (tester) async {
      final r = _Rig();
      await r.open(tester);
      await r.record(tester);
      await tester.tap(find.byKey(const ValueKey('camera.videoReview.share')));
      await tester.pumpAndSettle();
      expect(r.app!.sharer.shared.single.mime, 'video/mp4');
      expect(r.app!.media.saved, isEmpty);
      await tester.tap(find.byKey(const ValueKey('camera.videoReview.save')));
      await tester.pumpAndSettle();
      expect(r.renderer.jobs, hasLength(1));
      expect(r.app!.media.saved, hasLength(1));
    });

    testWidgets('소리를 끄면 들리지도 않고 저장본에서도 빠진다', (tester) async {
      final r = _Rig();
      await r.open(tester);
      await r.record(tester);
      await tester.tap(find.byKey(const ValueKey('camera.videoReview.sound')));
      await tester.pump();
      expect(r.stage!.sound, isFalse);
      await tester.tap(find.byKey(const ValueKey('camera.videoReview.share')));
      await tester.pumpAndSettle();
      expect(r.renderer.jobs.single.sound, isFalse);
      // 다시 켜고 저장하면 소리가 든 것으로 새로 굽는다.
      await tester.tap(find.byKey(const ValueKey('camera.videoReview.sound')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('camera.videoReview.save')));
      await tester.pumpAndSettle();
      expect([for (final j in r.renderer.jobs) j.sound], [false, true]);
    });

    testWidgets('소리 없이 찍었으면 소리 단추가 없다', (tester) async {
      final r = _Rig();
      r.camera.hasSound = false;
      await r.open(tester);
      await r.record(tester);
      expect(find.byKey(const ValueKey('camera.videoReview.sound')), findsNothing);
    });

    testWidgets('무료 사용자도 필터 그대로 바로 저장한다 (필터는 전부 무료)', (tester) async {
      final r = _Rig();
      final f = builtInFilters.firstWhere((f) => f.id == 'portrait_apricot');
      r.camera.layer = FilterLayer.of(f, CameraLens.front, 80);
      await r.open(tester);
      await r.record(tester);
      await tester.tap(find.byKey(const ValueKey('camera.videoReview.save')));
      await tester.pumpAndSettle();
      // 색표는 진짜 시간에 풀린다.
      for (var i = 0; i < 100 && r.app!.media.saved.isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      expect(r.renderer.jobs.single.look.lutSize, greaterThan(0));
      expect(r.app!.media.saved, hasLength(1));
      await tester.pumpAndSettle();
    });

    testWidgets('뒤로 가기는 카메라 화면을 나가지 않고 다시 찍기로 간다', (tester) async {
      final r = _Rig();
      await r.open(tester);
      await r.record(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(_review), findsNothing);
      expect(r.state.status, CameraStatus.ready);
      expect(r.stage!.disposed, isTrue);
    });

    for (final (name, size, scale) in const [
      ('작은 폰', Size(320, 568), 1.0),
      ('작은 폰 + 글씨 두 배', Size(320, 568), 2.0),
      ('가로로 든 폰', Size(800, 360), 1.0),
      ('태블릿', Size(1024, 1366), 1.0),
    ]) {
      testWidgets('찍는 중·확인·굽는 중 화면이 넘치지 않는다: $name', (tester) async {
        final r = _Rig(mic: false);
        r.camera.hasSound = true;
        await r.open(tester);
        await tester.binding.setSurfaceSize(size);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pump(const Duration(milliseconds: 400));
        final g = await r.hold(tester);
        await tester.pump(const Duration(seconds: 2));
        final lock = tester.getRect(find.byKey(const ValueKey('camera.video.lock')));
        expect(lock.right, lessThanOrEqualTo(size.width), reason: '자물쇠가 화면 안에');
        await g.up();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        r.renderer.gate = Completer();
        await tester.tap(find.byKey(const ValueKey('camera.videoReview.save')));
        await tester.pump();
        await tester.pump();
        r.renderer.progress!(1);
        await tester.pump();
        expect(tester.takeException(), isNull);
        r.renderer.gate!.complete();
        await tester.pumpAndSettle();
      });
    }

    testWidgets('영상을 못 열면 그렇게 알려 주고 저장은 막는다', (tester) async {
      final r = _Rig(stageFails: true);
      await r.open(tester);
      await r.record(tester);
      expect(find.text(en.cameraVideoFailed), findsOneWidget);
      final save = tester.widget<FilledButton>(
        find.byKey(const ValueKey('camera.videoReview.save')),
      );
      expect(save.onPressed, isNull);
    });
  });

  group('실시간 엔진', () {
    LiveCameraEngine engineOf(
      FakeCameraSource source, {
      bool mic = true,
      DateTime Function()? clock,
    }) => LiveCameraEngine(
      source: source,
      exporter: DartExporter(),
      soundAllowed: () async => mic,
      clock: clock,
    );
    const config = CameraConfig(lens: CameraLens.front);

    test('마이크를 허락받았을 때만 소리를 켜고 연다', () async {
      final a = FakeCameraSource();
      await engineOf(a).open(config);
      expect(a.sound, isTrue);
      final b = FakeCameraSource();
      await engineOf(b, mic: false).open(config);
      expect(b.sound, isFalse);
    });

    test('얼굴 효과·반짝이가 없으면 찍는 동안 프레임을 받지 않고, 끝나면 다시 받는다', () async {
      final s = FakeCameraSource();
      final e = engineOf(s);
      await e.open(config);
      await e.startVideo();
      expect(s.framesWhileRecording, isFalse);
      await e.stopVideo();
      await pumpEventQueue();
      expect(s.onFrame, isNotNull);
    });

    test('반짝이 필터면 찍는 동안에도 프레임을 받는다', () async {
      final s = FakeCameraSource();
      final e = engineOf(s);
      await e.open(config);
      final f = builtInFilters.firstWhere(
        (f) => effectsOfLayer(FilterLayer.of(f, CameraLens.front, 100)).sparkle > 0,
      );
      await e.setFilter(FilterLayer.of(f, CameraLens.front, 100));
      await e.startVideo();
      expect(s.framesWhileRecording, isTrue);
      final shot = await e.stopVideo();
      expect(shot.filterId, f.id);
    });

    test('거울: 보이는 그대로면 거울 없는 파일만 뒤집고, 끄면 거울 파일만 뒤집는다', () async {
      for (final (mirrored, mirrorFront, lens, flip) in const [
        (false, true, CameraLens.front, true),
        (true, true, CameraLens.front, false),
        (false, false, CameraLens.front, false),
        (true, false, CameraLens.front, true),
        (false, true, CameraLens.rear, false),
      ]) {
        final s = FakeCameraSource()..clip = (path: '/x.mp4', mirrored: mirrored);
        final e = engineOf(s);
        await e.open(CameraConfig(lens: lens, mirrorFront: mirrorFront));
        await e.startVideo();
        expect((await e.stopVideo()).flip, flip, reason: '$mirrored $mirrorFront $lens');
      }
    });

    test('시작이 끝나기 전에 멈춰도 시작을 기다렸다 멈춘다', () async {
      final s = FakeCameraSource();
      final e = engineOf(s);
      await e.open(config);
      final start = e.startVideo();
      final shot = e.stopVideo();
      await start;
      await shot;
      expect((s.videos, s.stops), (1, 1));
    });

    test('못 시작하면 오류로 알리고 프레임을 되살려 사진은 찍을 수 있다', () async {
      final s = FakeCameraSource()..videoError = PlatformException(code: 'x');
      final e = engineOf(s);
      await e.open(config);
      s.onFrame = null;
      await expectLater(e.startVideo(), throwsA(isA<EngineException>()));
      await pumpEventQueue();
      expect(s.onFrame, isNotNull);
      s.videoError = null;
      await e.startVideo();
      await e.stopVideo();
    });
  });

  group('얼굴·반짝이 자리', () {
    final end = DateTime(2026, 1, 1, 0, 0, 10);
    const length = Duration(seconds: 4);
    final face = testFace();
    Offset at(FaceGeometry f) => f.oval.first;
    FaceGeometry moved(double dx) => mapFace(face, (p) => p.translate(dx, 0));

    test('끝에서 재서 영상 속 시각에 맞추고 사이는 채운다', () {
      // 영상은 6초에 시작해 10초에 끝났다. 8초 = 영상 속 2초.
      final t = OverlayTrack()
        ..addFaces(DateTime(2026, 1, 1, 0, 0, 8), [face])
        ..addFaces(DateTime(2026, 1, 1, 0, 0, 8, 100), [moved(0.1)])
        ..close(end);
      expect(
        at(t.facesAt(const Duration(seconds: 2), length).single).dx,
        closeTo(at(face).dx, 1e-6),
      );
      expect(
        at(t.facesAt(const Duration(milliseconds: 2050), length).single).dx,
        closeTo(at(face).dx + 0.05, 1e-6),
      );
    });

    test('오래 비면 효과도 사라진다', () {
      final t = OverlayTrack()
        ..addFaces(DateTime(2026, 1, 1, 0, 0, 7), [face])
        ..close(end);
      expect(t.facesAt(const Duration(milliseconds: 1500), length), hasLength(1));
      expect(t.facesAt(const Duration(seconds: 3), length), isEmpty);
    });

    test('거울을 풀면 자리도 뒤집힌다', () {
      final t =
          (OverlayTrack()
                ..addFaces(DateTime(2026, 1, 1, 0, 0, 8), [face])
                ..close(end))
              .flipped();
      expect(
        at(t.facesAt(const Duration(seconds: 2), length).single).dx,
        closeTo(1 - at(face).dx, 1e-9),
      );
    });
  });

  test('저장 크기는 고른 비율로 자른 짝수', () {
    VideoShot shot(double ratio) => VideoShot(
      path: '',
      lens: CameraLens.rear,
      flip: false,
      frame: const Size(1080, 1920),
      aspectRatio: ratio,
      layer: FilterLayer.original,
      beauty: const [],
      track: OverlayTrack(),
      takenAt: DateTime(2026),
      hasSound: false,
    );
    expect(shot(3 / 4).outputOf(const Size(1080, 1920)), const Size(1080, 1440));
    expect(shot(1).outputOf(const Size(1080, 1920)), const Size(1080, 1080));
    expect(shot(9 / 16).outputOf(const Size(1080, 1920)), const Size(1080, 1920));
    expect(shot(9 / 16).outputOf(const Size(720, 960)), const Size(540, 960));
  });

  test('시간 글씨', () {
    expect(recordingClock(const Duration(milliseconds: 7900)), '0:07');
    expect(recordingClock(const Duration(seconds: 60)), '1:00');
  });
}
