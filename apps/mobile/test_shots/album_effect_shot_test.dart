// 앨범 영상 얼굴 효과 화면을 찍는다 — 얼굴 찾기는 진짜 모델로 (TFLITE_LIB_PATH 를 알려 줘야 한다). PHOTO=영상 대신 보일 그림,
// OUT=출력 폴더, FX=효과 id 들(쉼표). MINE=1 이면 직접 만들어 저장한 내 효과 셋을 넣고 첫 것을 입힌다.
import 'dart:io';
import 'dart:typed_data';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/testing.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/widgets/photo_source.dart';
import 'package:beautychange/features/camera/live/mesh_faces.dart';
import 'package:beautychange/features/camera/video/video_stage.dart';
import 'package:beautychange/features/my_effects/my_effect_store.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import '../test/camera_live_test.dart' show FakeFaces;
import '../test/support/fake_video.dart';
import '../test/support/test_app.dart';
import 'shot_kit.dart';

final Map<String, String> _env = Platform.environment;
final String _out = _env['OUT'] ?? 'out';
final String _photo = _env['PHOTO'] ?? 'assets/ai_covers/studio_profile.webp';

void main() {
  setUpAll(shotFonts);

  testWidgets('영상에 얼굴 효과', (tester) async {
    tester.platformDispatcher.localesTestValue = const [Locale('ko', 'KR')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    tester.view
      ..physicalSize = const Size(780, 1688)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final photo = img.decodeImage(File(_photo).readAsBytesSync())!.convert(numChannels: 4);
    final small = img.copyResize(photo, height: 640, interpolation: img.Interpolation.average);
    final bytes = Uint8List.fromList(small.getBytes(order: img.ChannelOrder.bgra));
    final picture = MemoryImage(img.encodePng(photo));
    final app = TestApp(
      extraOverrides: [
        videoRendererProvider.overrideWithValue(FakeVideoRenderer()),
        videoScannerProvider.overrideWithValue(
          FakeVideoScanner(
            scene: (at) => VideoScene(
              at: at,
              width: small.width,
              height: small.height,
              bytesPerRow: small.width * 4,
              rotation: 0,
              bgra: true,
              bytes: bytes,
            ),
          ),
        ),
        videoFaceFinderProvider.overrideWithValue(
          () => MeshFrameFaceFinder(fallback: FakeFaces(const [])),
        ),
        systemVideoPickerProvider.overrideWithValue(() async => '/fake/a.mp4'),
        albumStageProvider.overrideWithValue(
          (path) => FakeVideoStage(
            path,
            size: Size(photo.width.toDouble(), photo.height.toDouble()),
            length: const Duration(seconds: 6),
            picture: Image(image: picture, fit: BoxFit.cover),
          )..position.value = const Duration(milliseconds: 500),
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
      matchesGoldenFile(File('$_out/$name.png').absolute.uri),
    );
    if (_env['MINE'] != null) {
      final store = MyEffectStore(app.db);
      for (final (i, (name, mix)) in [
        ('핑크 이슬', {MixSlot.glitter: const MixPiece('silver_dew', color: '#FF8FC4', amount: 70)}),
        ('하늘 안경', {MixSlot.glasses: const MixPiece('geek', color: '#8FCBFF')}),
        ('아기곰', {MixSlot.charm: const MixPiece('bear')}),
      ].indexed) {
        await store.add(
          SavedLook(id: 'm$i', name: name, faceEffect: EffectMix(mix).id),
          at: DateTime.utc(2026, 12, 26 - i),
        );
      }
    }
    await app.pump(tester);
    await tester.binding.setSurfaceSize(const Size(390, 844));
    await rest(10);
    await tester.runAsync(
      () => precacheImage(picture, tester.element(find.byType(Scaffold).first)),
    );
    await tester.tap(find.byKey(const ValueKey('home.go.video')));
    await rest(20);
    await tester.tap(find.byKey(const ValueKey('video.tab.effect')));
    await rest(15);
    await shot('e0');
    if (_env['MINE'] != null) {
      for (final i in [0, 1]) {
        await tester.tap(find.byKey(ValueKey('video.effect.mine.$i')));
        await rest(80);
        await shot('mine_$i');
      }
      return;
    }
    for (final (i, id) in (_env['FX'] ?? 'silver_dew,browline').split(',').indexed) {
      final e = builtInFaceEffects.firstWhere((x) => x.id == id);
      await tester.tap(find.byKey(ValueKey('video.effect.tab.${e.group}')));
      await rest(15);
      await tester.dragUntilVisible(
        find.byKey(ValueKey('video.effect.$id')),
        find.byKey(const ValueKey('video.effects')),
        const Offset(-150, 0),
      );
      await tester.tap(find.byKey(ValueKey('video.effect.$id')));
      if (i == 0) {
        await rest(4);
        await shot('e1_finding');
      }
      await rest(80);
      await shot('e${i + 2}_$id');
    }
  });
}
