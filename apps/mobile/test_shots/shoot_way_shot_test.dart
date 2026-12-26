// 찍는 방식(왔다갔다·네컷) 화면 눈 확인용 (전체 시험에 안 들어감): PHOTO=세로 사진, OUT=출력 폴더.
import 'dart:io';
import 'dart:typed_data';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/testing.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/features/camera/live/camera_frame.dart';
import 'package:beautychange/features/camera/live/fallback_camera_engine.dart';
import 'package:beautychange/features/camera/live/live_camera_engine.dart';
import 'package:beautychange/features/camera/video/video_stage.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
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

  testWidgets('찍는 방식: 왔다갔다 → 네컷', (tester) async {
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
      extraOverrides: [
        videoStageProvider.overrideWithValue(
          (path) => FakeVideoStage(
            path,
            picture: Image(image: picture, fit: BoxFit.cover),
          ),
        ),
      ],
      cameraEngine: FallbackCameraEngine(
        FakeCameraEngine(failWith: EngineErrorCode.unsupported),
        LiveCameraEngine(source: source, exporter: DartExporter(), clips: FakeVideoRenderer()),
      ),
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

    await app.pump(tester, location: Routes.camera);
    await rest();
    await tester.runAsync(
      () => precacheImage(picture, tester.element(find.byType(Scaffold).first)),
    );
    source.onFrame!(frame);
    await rest(40);
    await tester.tap(find.byKey(const ValueKey('camera.ways')));
    await rest(10);
    await shot('w1_ways');
    await tester.tap(find.byKey(const ValueKey('camera.way.loop')));
    await rest(10);
    await shot('w2_loop');
    await tester.tap(find.bySemanticsLabel(RegExp('촬영')).first);
    for (var i = 0; i < 30; i++) {
      source.onFrame?.call(frame);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await tester.pump(const Duration(milliseconds: 25));
    }
    await shot('w3_taking');
    for (var i = 0; i < 80; i++) {
      source.onFrame?.call(frame);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await tester.pump(const Duration(milliseconds: 25));
    }
    await rest(20);
    await shot('w4_review');
    await tester.tap(find.byKey(const ValueKey('camera.videoReview.retake')));
    await rest(20);
    source.onFrame?.call(frame);
    await tester.tap(find.byKey(const ValueKey('camera.way.four')));
    await rest(10);
    await shot('w5_four');
    await tester.tap(find.bySemanticsLabel(RegExp('촬영')).first);
    for (var k = 0; k < 2; k++) {
      for (var i = 0; i < 60; i++) {
        source.onFrame?.call(frame);
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }
    await shot('w6_taking');
    for (var i = 0; i < 220; i++) {
      source.onFrame?.call(frame);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 60));
    }
    await rest(40);
    await shot('w7_collage');
    await tester.pumpWidget(const SizedBox());
  });
}
