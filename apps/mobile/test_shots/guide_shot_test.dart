// 구도 도우미가 켜진 찍기 화면을 진짜 모델로 찍는다 (ADR 0067). PHOTO=세로 사진 경로, OUT=출력 폴더, TFLITE_LIB_PATH 필요.
// 사진을 한쪽으로 밀어 놓고 시작해 점을 따라 옮긴다.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/testing.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/features/camera/guide/view_guide.dart';
import 'package:beautychange/features/camera/guide/view_net.dart';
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
    // 폰에 보이는 만큼(3:4)을 사진의 [k] 만큼 잘라 (x, y) 자리에서 본다.
    final k = double.parse(Platform.environment['K'] ?? '0.72');
    final w = (math.min(photo.width, photo.height * 3 / 4) * k).floor();
    final h = w * 4 ~/ 3;
    var at = (
      double.parse(Platform.environment['X'] ?? '0'),
      double.parse(Platform.environment['Y'] ?? '0.5'),
    );
    img.Image seen() => img.copyCrop(
      photo,
      x: (at.$1 * (photo.width - w)).round(),
      y: (at.$2 * (photo.height - h)).round(),
      width: w,
      height: h,
    );
    final picture = ValueNotifier<Uint8List>(img.encodePng(seen()));
    final source = FakeCameraSource(
      width: w,
      height: h,
      picture: ValueListenableBuilder(
        valueListenable: picture,
        builder: (_, png, _) => Image.memory(png, fit: BoxFit.cover, gaplessPlayback: true),
      ),
    );
    CameraFrame frame() => CameraFrame(
      width: w,
      height: h,
      format: FrameFormat.bgra8888,
      planes: [
        FramePlane(
          Uint8List.fromList(seen().getBytes(order: img.ChannelOrder.bgra)),
          bytesPerRow: w * 4,
          bytesPerPixel: 4,
        ),
      ],
    );
    final live = LiveCameraEngine(
      source: source,
      exporter: DartExporter(),
      clips: FakeVideoRenderer(),
      views: LiteRtViewFinder.new,
    );
    final app = TestApp(
      cameraEngine: FallbackCameraEngine(
        FakeCameraEngine(failWith: EngineErrorCode.unsupported),
        live,
      ),
    );
    Future<void> rest([int n = 10]) async {
      for (var i = 0; i < n; i++) {
        source.onFrame?.call(frame());
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 70)));
        await tester.pump(const Duration(milliseconds: 70));
      }
    }

    Future<void> shot(String name) => expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('${Directory(_out).absolute.path}/$name.png'),
    );
    Future<void> look() async {
      final png = picture.value = img.encodePng(seen());
      await tester.runAsync(
        () => precacheImage(MemoryImage(png), tester.element(find.byType(Scaffold).first)),
      );
    }

    await app.pump(tester, location: Routes.camera);
    await rest();
    await look();
    await tester.tap(find.byKey(const ValueKey('camera.more')));
    await rest(6);
    await tester.tap(find.byKey(const ValueKey('camera.guide')));
    await rest(3);
    await shot('1_on');
    await rest(80);
    await shot('2_dot');
    final guide = live.liveLook.guide!;
    // 점 쪽으로 폰을 조금씩 옮긴다.
    for (var i = 0; i < 60 && guide.view.value.step == GuideStep.move; i++) {
      final off = guide.view.value.dot! - const Offset(0.5, 0.5);
      final step = off / math.max(1, off.distance / 0.03);
      at = (
        (at.$1 + step.dx * w / math.max(1, photo.width - w)).clamp(0, 1),
        (at.$2 + step.dy * h / math.max(1, photo.height - h)).clamp(0, 1),
      );
      await rest(1);
      if (i == 4) {
        await look();
        await rest(2);
        await shot('3_moving');
      }
    }
    await look();
    await rest(6);
    await shot('4_good');
    // 어디서 멈췄는지 눈으로 견주려고 적는다.
    // ignore: avoid_print
    print('끝 ${guide.view.value.step} 자리 $at');
  });
}
