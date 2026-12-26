// 앨범 영상 보정 화면을 찍는다. PHOTO=영상 대신 보일 그림, OUT=출력 폴더, W·H=화면 크기.
import 'dart:io';

import 'package:beauty_engine/testing.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/widgets/photo_source.dart';
import 'package:beautychange/features/camera/video/video_stage.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import '../test/support/fake_video.dart';
import '../test/support/test_app.dart';
import 'shot_kit.dart';

final Map<String, String> _env = Platform.environment;
final String _out = _env['OUT'] ?? 'out';
final String _photo = _env['PHOTO'] ?? 'assets/ai_covers/spring_film.webp';

void main() {
  setUpAll(shotFonts);

  testWidgets('영상 보정 화면 흐름', (tester) async {
    tester.platformDispatcher.localesTestValue = const [Locale('ko', 'KR')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    final w = double.parse(_env['W'] ?? '390');
    final h = double.parse(_env['H'] ?? '844');
    tester.view
      ..physicalSize = Size(w * 2, h * 2)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final photo = img.decodeImage(File(_photo).readAsBytesSync())!;
    final picture = MemoryImage(img.encodePng(photo));
    final app = TestApp(
      extraOverrides: [
        videoRendererProvider.overrideWithValue(FakeVideoRenderer()),
        systemVideoPickerProvider.overrideWithValue(() async => '/fake/a.mp4'),
        albumStageProvider.overrideWithValue(
          (path) => FakeVideoStage(
            path,
            size: Size(photo.width.toDouble(), photo.height.toDouble()),
            length: const Duration(seconds: 95),
            picture: Image(image: picture, fit: BoxFit.cover),
          )..position.value = const Duration(seconds: 12),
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
      matchesGoldenFile(File('$_out/video_${name}_${w.round()}.png').absolute.uri),
    );
    await app.pump(tester);
    await tester.binding.setSurfaceSize(Size(w, h));
    await rest();
    await shot('0home');
    await tester.runAsync(
      () => precacheImage(picture, tester.element(find.byType(Scaffold).first)),
    );
    await tester.tap(find.byKey(const ValueKey('home.go.video')));
    await rest(40);
    await shot('1filter');
    await tester.tap(find.text('살구').first);
    await rest(10);
    await shot('2picked');
    await tester.tap(find.byKey(const ValueKey('video.tab.skin')));
    await rest(8);
    await shot('3skin');
    await tester.tap(find.byKey(const ValueKey('video.tab.text')));
    await rest(8);
    await shot('3text0');
    await tester.tap(find.byKey(const ValueKey('decor.text.add')));
    await rest(10);
    await tester.enterText(find.byKey(const ValueKey('decor.input')), '오늘 하루 끝');
    await rest(8);
    await shot('3text1');
    await tester.tap(find.byKey(const ValueKey('decor.input.done')));
    await rest(10);
    await shot('3text2');
    await tester.tap(find.byKey(const ValueKey('video.tab.sticker')));
    await rest(20);
    await shot('3sticker0');
    await tester.tap(find.byKey(ValueKey('decor.sticker.${builtInStickers.first.id}')));
    await rest(20);
    await shot('3sticker1');
    await tester.tap(find.byKey(const ValueKey('video.tab.trim')));
    await rest(8);
    await shot('4trim');
    await tester.tap(find.byKey(const ValueKey('video.tab.speed')));
    await rest(8);
    await tester.tap(find.byKey(const ValueKey('video.speed.0.5')));
    await rest(8);
    await shot('5speed');
    await tester.tap(find.byKey(const ValueKey('video.tab.ratio')));
    await rest(8);
    await tester.tap(find.byKey(const ValueKey('video.ratio.1:1')));
    await rest(12);
    await shot('6ratio');
  });
}
