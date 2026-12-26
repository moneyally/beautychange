import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/testing.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/features/camera/guide/view_guide.dart';
import 'package:beautychange/features/camera/guide/view_net.dart';
import 'package:beautychange/features/camera/live/camera_frame.dart';
import 'package:beautychange/features/camera/live/fallback_camera_engine.dart';
import 'package:beautychange/features/camera/live/live_camera_engine.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:flutter/foundation.dart' show ValueKey;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AnimatedOpacity;
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_live_source.dart';
import 'support/test_app.dart';

/// 적어 준 답을 돌려주는 구도 고르기.
class FakeViews implements ViewFinder {
  Offset? answer = const Offset(0.25, 0);
  int looks = 0;
  bool closed = false;

  /// 있으면 이것이 끝날 때까지 답을 미룬다.
  Completer<void>? wait;

  @override
  Future<Offset?> look(CameraFrame frame, double aspect) async {
    looks++;
    await wait?.future;
    return answer;
  }

  @override
  Future<void> close() async => closed = true;
}

/// 폰을 (dx, dy) 픽셀 옮긴 화면. 무늬는 큰 물결 여러 개라 어디로 밀렸는지 보인다. [scene] 이 다르면 다른 곳.
CameraFrame at(double dx, double dy, {int scene = 0}) {
  const w = 240;
  const h = 320;
  final y8 = Uint8List(w * h * 3 ~/ 2)..fillRange(w * h, w * h * 3 ~/ 2, 128);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final (u, v) = (x + dx, y + dy);
      y8[y * w + x] = scene == 0
          ? (128 + 60 * math.sin(u / 23) + 50 * math.cos(v / 31 + u / 47)).round().clamp(0, 255)
          : (128 + 120 * (((u ~/ 60) + (v ~/ 60)).isEven ? 1 : -1)).clamp(0, 255);
    }
  }
  return CameraFrame(
    width: w,
    height: h,
    format: FrameFormat.nv21,
    planes: [FramePlane(y8, bytesPerRow: w)],
  );
}

void main() {
  const aspect = 3 / 4;

  group('화면이 흐른 만큼 재기', () {
    test('폰을 오른쪽으로 옮기면 화면은 왼쪽으로 흐른다', () {
      final a = motionGrid(at(0, 0), aspect);
      final f = flowOf(a, motionGrid(at(20, 0), aspect))!;
      expect(f.dx, closeTo(-20 / 240, 0.01));
      expect(f.dy, closeTo(0, 0.01));
      final g = flowOf(a, motionGrid(at(-12, 24), aspect))!;
      expect(g.dx, closeTo(12 / 240, 0.012));
      expect(g.dy, closeTo(-24 / 320, 0.012));
    });

    test('다른 곳을 비추면 이어지지 않는다', () {
      expect(flowOf(motionGrid(at(0, 0), aspect), motionGrid(at(0, 0, scene: 1), aspect)), isNull);
    });
  });

  group('구도 도우미', () {
    late FakeViews views;
    late ViewGuide guide;
    setUp(() {
      views = FakeViews();
      guide = ViewGuide(views);
    });

    Future<void> hold(double x, {int n = 6, int scene = 0}) async {
      for (var i = 0; i < n; i++) {
        guide.push(at(x, 0, scene: scene), aspect);
        await Future<void>.delayed(Duration.zero);
      }
    }

    test('폰이 멈춰야 한 번 보고, 점은 화면을 따라 흐르다가 가운데 오면 맞았다고 한다', () async {
      for (var x = 0.0; x < 80; x += 8) {
        guide.push(at(x, 0), aspect);
      }
      expect(views.looks, 0, reason: '움직이는 동안은 모델을 안 돌린다');
      await hold(80);
      expect(views.looks, 1);
      expect(guide.view.value.step, GuideStep.move);
      expect(guide.view.value.dot!.dx, closeTo(0.75, 0.02));

      // 점이 오른쪽에 있으니 폰을 오른쪽으로 옮긴다.
      for (var x = 80.0; x <= 110; x += 6) {
        guide.push(at(x, 0), aspect);
      }
      expect(guide.view.value.step, GuideStep.move);
      expect(guide.view.value.dot!.dx, closeTo(0.75 - 30 / 240, 0.03));
      views.answer = Offset.zero;
      for (var x = 110.0; x <= 140; x += 6) {
        guide.push(at(x, 0), aspect);
        await Future<void>.delayed(Duration.zero);
      }
      expect(guide.view.value, const GuideView(step: GuideStep.good));
      await hold(140, n: 20);
      expect(views.looks, 2, reason: '다 와서 한 번 더 보고, 그대로 들고 있으면 쉰다');
    });

    test('조금 어긋난 것은 그대로 좋다고 하고, 당기면 다시 본다', () async {
      views.answer = const Offset(0.05, 0.03);
      await hold(0);
      expect(guide.view.value.step, GuideStep.good);
      guide.zoomed();
      expect(guide.view.value.step, GuideStep.look, reason: '당기면 새 장면');
      await hold(0);
      expect(views.looks, 2);
    });

    test('다 왔는데 아직 치우쳤으면 좋다고 하지 않고 조금 더 옮기게 한다. 끝없이는 아니다', () async {
      await hold(0);
      var x = 0.0;
      Future<void> follow() async {
        while (guide.view.value.dot!.dx - 0.5 > ViewGuide.near) {
          guide.push(at(x += 6, 0), aspect);
          await Future<void>.delayed(Duration.zero);
          if (guide.view.value.step != GuideStep.move) return;
        }
      }

      views.answer = const Offset(0.12, 0);
      for (var i = 0; i < 40 && views.looks < 2; i++) {
        guide.push(at(x += 6, 0), aspect);
        await Future<void>.delayed(Duration.zero);
      }
      expect(guide.view.value.step, GuideStep.move, reason: '아직 잘려 있다');
      expect(guide.view.value.dot!.dx, closeTo(0.62, 0.03));
      for (var i = 0; i < 8 && guide.view.value.step == GuideStep.move; i++) {
        await follow();
        guide.push(at(x, 0), aspect);
        await Future<void>.delayed(Duration.zero);
      }
      expect(guide.view.value.step, GuideStep.good);
      expect(views.looks, 5);
    });

    test('옮기기 시작했으면 조금 남은 것도 마저 맞춘다', () async {
      await hold(0);
      views.answer = const Offset(0.06, 0);
      var x = 0.0;
      while (views.looks < 2) {
        guide.push(at(x += 6, 0), aspect);
        await Future<void>.delayed(Duration.zero);
      }
      expect(guide.view.value.step, GuideStep.move, reason: '처음이었으면 좋다고 했을 만큼이다');
    });

    test('다른 곳을 비추면 점을 지우고 다시 본다', () async {
      await hold(0);
      expect(guide.view.value.step, GuideStep.move);
      guide.push(at(0, 0, scene: 1), aspect);
      expect(guide.view.value, const GuideView());
      await hold(0, scene: 1);
      expect(views.looks, 2);
    });

    test('보는 사이 장면이 바뀌면 그 답은 버린다', () async {
      views.wait = Completer();
      await hold(0);
      expect(views.looks, 1);
      guide.push(at(0, 0, scene: 1), aspect);
      views.wait!.complete();
      await Future<void>.delayed(Duration.zero);
      expect(guide.view.value.step, GuideStep.look);
    });

    test('보는 사이 조금 흐른 만큼 점을 옮겨 놓는다', () async {
      views.wait = Completer();
      await hold(0);
      for (final x in [4.0, 8.0, 12.0]) {
        guide.push(at(x, 0), aspect);
      }
      views.wait!.complete();
      await Future<void>.delayed(Duration.zero);
      expect(guide.view.value.dot!.dx, closeTo(0.75 - 12 / 240, 0.015));
    });

    test('못 켜는 폰이면 아무것도 안 보여 주고, 끄면 모델도 닫는다', () async {
      views.answer = null;
      await hold(0);
      expect(guide.view.value, const GuideView());
      await guide.close();
      expect(views.closed, isTrue);
      guide
        ..push(at(0, 0), aspect)
        ..zoomed();
    });
  });

  test('모델에게 보이는 그림: 화면에 보이는 만큼만, 네모로', () {
    final (rgb, w, h) = uprightRgb(at(0, 0), 1);
    expect((w, h), (240, 240));
    final sq = squareOf(rgb, w, h, side: 224);
    expect(sq.length, 224 * 224 * 3);
    // 한가운데 밝기는 원래 화면 한가운데와 같다.
    final f = at(0, 0);
    expect(sq[(112 * 224 + 112) * 3] * 255, closeTo(f.rgbAt(120, 160).$1, 4));
  });

  group('찍기 화면', () {
    late FakeViews views;
    late FakeCameraSource source;
    Future<TestApp> open(WidgetTester tester) async {
      views = FakeViews();
      source = FakeCameraSource(width: 240, height: 320);
      final app = TestApp(
        cameraEngine: FallbackCameraEngine(
          FakeCameraEngine(failWith: EngineErrorCode.unsupported),
          LiveCameraEngine(
            source: source,
            exporter: DartExporter(),
            views: () => views,
            clock: () => tester.binding.clock.now(),
          ),
        ),
      );
      await app.pump(tester, location: Routes.camera);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.byKey(const ValueKey('camera.more')));
      await tester.pump(const Duration(milliseconds: 400));
      return app;
    }

    Future<void> hold(WidgetTester tester, double x, {int n = 7}) async {
      for (var i = 0; i < n; i++) {
        source.onFrame!(at(x, 0));
        await tester.pump(const Duration(milliseconds: 80));
      }
    }

    List<Object?> feel(WidgetTester tester) {
      final buzz = <Object?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (
        c,
      ) async {
        if (c.method == 'HapticFeedback.vibrate') buzz.add(c.arguments);
        return null;
      });
      return buzz;
    }

    double shown(WidgetTester tester) => tester
        .widget<AnimatedOpacity>(
          find
              .ancestor(
                of: find.byKey(const ValueKey('guide.ring')),
                matching: find.byType(AnimatedOpacity),
              )
              .first,
        )
        .opacity;

    final guideButton = find.byKey(const ValueKey('camera.guide'));

    testWidgets('처음엔 꺼져 있고, 켜면 점이 뜨고, 맞으면 톡 떨리고, 끄면 사라진다', (tester) async {
      final buzz = feel(tester);
      final app = await open(tester);
      await hold(tester, 0);
      expect(views.looks, 0, reason: '꺼져 있으면 모델도 안 돈다');
      expect(find.byKey(const ValueKey('guide.ring')), findsNothing);

      await tester.tap(guideButton);
      await tester.pump();
      expect(find.text(en.guideIntro), findsOneWidget);
      expect(app.analytics.named('camera_guide').single['on'], isTrue);
      await hold(tester, 0);
      expect(views.looks, 1);
      expect(find.byKey(const ValueKey('guide.dot')), findsOneWidget);
      expect(find.text(en.guideMove), findsOneWidget);
      buzz.clear();
      views.answer = Offset.zero;
      for (var x = 0.0; x <= 60; x += 6) {
        await hold(tester, x, n: 1);
      }
      expect(find.text(en.guideGood), findsOneWidget);
      expect(find.byKey(const ValueKey('guide.dot')), findsNothing);
      expect(buzz, ['HapticFeedbackType.mediumImpact']);
      expect(shown(tester), 1);
      await tester.pump(const Duration(seconds: 1));
      expect(shown(tester), 0, reason: '찍을 때 얼굴을 가리지 않게 곧 사라진다');
      expect(find.text(en.guideGood), findsOneWidget);

      await tester.tap(guideButton);
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const ValueKey('guide.ring')), findsNothing);
      expect(views.closed, isTrue);
      expect(app.container.read(appSettingsProvider).cameraGuide, isFalse);
    });

    testWidgets('처음부터 좋은 구도면 떨지도 가리지도 않고 말만 한다', (tester) async {
      final buzz = feel(tester);
      await open(tester);
      views.answer = Offset.zero;
      await tester.tap(guideButton);
      await tester.pump();
      buzz.clear();
      await hold(tester, 0);
      expect(find.text(en.guideGood), findsOneWidget);
      expect(buzz, isEmpty);
      expect(shown(tester), 0);
    });

    testWidgets('네컷이나 동영상을 고르면 쉬고, 사진으로 돌아오면 다시 봐준다', (tester) async {
      await open(tester);
      await tester.tap(guideButton);
      await hold(tester, 0);
      expect(find.byKey(const ValueKey('guide.ring')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('camera.way.four')));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const ValueKey('guide.ring')), findsNothing);
      final before = views.looks;
      await hold(tester, 0);
      expect(views.looks, before);
    });
  });

  test('앱에 든 모델이 치우친 쪽을 맞힌다', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final finder = LiteRtViewFinder();
    addTearDown(finder.close);
    final got = await finder.look(at(0, 0), aspect);
    expect(got, isNotNull);
  }, skip: Platform.environment['TFLITE_LIB_PATH'] == null ? 'TFLITE_LIB_PATH 가 있어야 돈다' : false);
}
