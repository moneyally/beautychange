// 찍기 화면·카메라 고르는 판을 진짜 엔진(가짜 렌즈)으로 찍는다. PHOTO=세로 사진 경로, OUT=출력 폴더.
import 'dart:io';
import 'dart:typed_data';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/testing.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/features/camera/live/camera_frame.dart';
import 'package:beautychange/features/camera/live/fallback_camera_engine.dart';
import 'package:beautychange/features/camera/live/live_camera_engine.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import '../test/support/fake_live_source.dart';
import '../test/support/test_app.dart';
import 'shot_kit.dart';

final String _out = Platform.environment['OUT'] ?? 'out';
final String _photo = Platform.environment['PHOTO'] ?? 'assets/ai_covers/spring_film.webp';

void main() {
  setUpAll(shotFonts);

  testWidgets('찍기 화면 흐름', (tester) async {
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
        LiveCameraEngine(source: source, exporter: DartExporter()),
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
    await shot('1_shoot');
    await tester.tap(find.byKey(const ValueKey('camera.pickerOpen')));
    await rest(60);
    await shot('2_pick');
    await tester.tap(find.byKey(const ValueKey('camera.pick.camera:digicam')));
    await rest(20);
    await shot('3_picked');
    await tester.tap(find.byKey(const ValueKey('camera.picker.tab.portrait')));
    await rest(60);
    await shot('4_filters');
    await tester.tap(find.byKey(const ValueKey('camera.picker.tab.camera')));
    await rest(10);
    await tester.tap(find.byKey(const ValueKey('camera.pick.camera:digicam')));
    await rest(10);
    await tester.tapAt(const Offset(200, 100));
    await rest(20);
    await shot('5_ready');
    await tester.tap(find.bySemanticsLabel(RegExp('촬영')).first);
    await rest(80);
    await tester.runAsync(() async {
      for (final e in find.byType(Image).evaluate()) {
        await precacheImage((e.widget as Image).image, e);
      }
    });
    await rest(10);
    await shot('6_review');
    await tester.pumpWidget(const SizedBox());
  });
}
