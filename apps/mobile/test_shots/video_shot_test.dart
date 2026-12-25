// 동영상 찍는 중·고정·확인 화면(ADR 0048)을 진짜 엔진(가짜 렌즈)으로 찍는다. PHOTO=세로 사진 경로, OUT=출력 폴더.
import 'dart:io';
import 'dart:typed_data';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/testing.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/features/camera/live/camera_frame.dart';
import 'package:beautychange/features/camera/live/fallback_camera_engine.dart';
import 'package:beautychange/features/camera/live/live_camera_engine.dart';
import 'package:beautychange/features/camera/video/recording_hud.dart';
import 'package:beautychange/features/camera/video/video_stage.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import '../test/support/fake_live_source.dart';
import '../test/support/fake_video.dart';
import '../test/support/test_app.dart';
import 'shot_kit.dart';

final String _out = Platform.environment['OUT'] ?? 'out';
final String _photo = Platform.environment['PHOTO'] ?? 'assets/ai_covers/spring_film.webp';

void main() {
  setUpAll(shotFonts);

  testWidgets('동영상 화면 흐름', (tester) async {
    tester.platformDispatcher.localesTestValue = const [Locale('ko', 'KR')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    tester.view
      ..physicalSize = const Size(780, 1688)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    final photo = img.decodeImage(File(_photo).readAsBytesSync())!.convert(numChannels: 4);
    final png = img.encodePng(photo);
    final picture = MemoryImage(png);
    final source = FakeCameraSource(
      width: photo.width,
      height: photo.height,
      picture: Image(image: picture, fit: BoxFit.cover),
    );
    final frame = CameraFrame(
      width: photo.width,
      height: photo.height,
      format: FrameFormat.bgra8888,
      planes: [
        FramePlane(
          Uint8List.fromList(photo.getBytes(order: img.ChannelOrder.bgra)),
          bytesPerRow: photo.width * 4,
          bytesPerPixel: 4,
        ),
      ],
    );
    final app = TestApp(
      cameraEngine: FallbackCameraEngine(
        FakeCameraEngine(failWith: EngineErrorCode.unsupported),
        LiveCameraEngine(source: source, exporter: DartExporter(), soundAllowed: () async => true),
      ),
      settings: const AppSettings(onboardingDone: true, birthYear: 2005, micAsked: true),
      permissions: FakePermissionGateway(
        states: {
          PermissionKind.camera: PermissionState.granted,
          PermissionKind.microphone: PermissionState.granted,
        },
      ),
      extraOverrides: [
        videoStageProvider.overrideWithValue(
          (path) => FakeVideoStage(
            path,
            picture: Image(image: picture, fit: BoxFit.cover),
          ),
        ),
      ],
    );
    Future<void> rest([int n = 25]) async {
      for (var i = 0; i < n; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 60));
      }
    }

    Future<void> shot(String name) => expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('${Directory(_out).absolute.path}/$name.png'),
    );

    await app.pump(tester, location: Routes.cameraWith(filterId: Platform.environment['FILTER']));
    await rest();
    await tester.runAsync(
      () => precacheImage(picture, tester.element(find.byType(Scaffold).first)),
    );
    source.onFrame!(frame);
    await rest(40);
    await shot('v1_ready');
    final finger = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('camera.shutter'))),
    );
    await tester.pump(videoHoldFor);
    await rest(100);
    await shot('v2_hold');
    await finger.moveBy(const Offset(videoLockDrag + 5, 0));
    await finger.up();
    await rest(100);
    await shot('v3_locked');
    await tester.tapAt(tester.getCenter(find.byKey(const ValueKey('camera.video.ring'))));
    await rest();
    await shot('v4_review');
  });
}
