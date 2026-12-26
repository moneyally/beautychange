// 내 효과 만들기 (ADR 0066): 판 → 안경·글리터·귀 고르고 색 바꾸기 → 저장 을 진짜 엔진(가짜 렌즈)으로 찍는다. PHOTO=세로 사진 경로, OUT=출력 폴더.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/testing.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:beautychange/features/camera/live/camera_frame.dart';
import 'package:beautychange/features/camera/live/fallback_camera_engine.dart';
import 'package:beautychange/features/camera/live/frame_faces.dart';
import 'package:beautychange/features/camera/live/live_camera_engine.dart';
import 'package:beautychange/features/camera/live/mesh_faces.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/face_patch.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import '../test/support/fake_ai_api.dart';
import '../test/support/fake_live_source.dart';
import '../test/support/test_app.dart';
import 'shot_kit.dart';

final String _out = Platform.environment['OUT'] ?? 'out';
final String _photo = Platform.environment['PHOTO'] ?? 'assets/ai_covers/glow_closeup.webp';

void main() {
  setUpAll(shotFonts);

  testWidgets('내 효과 만들기', (tester) async {
    tester.platformDispatcher.localesTestValue = const [Locale('ko', 'KR')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    tester.view
      ..physicalSize = Platform.environment['SMALL'] == null
          ? const Size(780, 1688)
          : const Size(640, 1136)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    if (Platform.environment['SMALL'] != null) {
      tester.platformDispatcher.textScaleFactorTestValue = 1.4;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    }
    if (Platform.environment['DARK'] != null) {
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    }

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
    // 말로 만들기 (WORDS=1): 서버 대신 정해 둔 답.
    final words = Platform.environment['WORDS'] != null;
    final api = FakeAiApi()
      ..wordsAnswer = (
        mix: const EffectMix({
          MixSlot.glasses: MixPiece('heart_sun', color: '#FF8FC4', lens: '#FF8FC4'),
          MixSlot.glitter: MixPiece('silver_dew', amount: 82),
        }),
        leftOut: false,
      );
    final app = TestApp(
      aiApi: words ? api : null,
      cameraEngine: FallbackCameraEngine(
        FakeCameraEngine(failWith: EngineErrorCode.unsupported),
        LiveCameraEngine(
          source: source,
          exporter: DartExporter(),
          clips: FakeVideoRenderer(),
          faces: _Faces(),
        ),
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
    await rest(30);
    Future<void> tap(String key, [int n = 12]) async {
      final f = find.byKey(ValueKey(key));
      if (f.evaluate().isEmpty) {
        await tester.dragUntilVisible(
          f,
          find.byWidgetPredicate(
            (w) =>
                '${w.key}'.contains(key.startsWith('editor') ? 'editor.swatches' : 'maker.pieces'),
          ),
          const Offset(-120, 0),
        );
      }
      await tester.ensureVisible(f);
      await tester.tap(f);
      source.onFrame!(frame);
      await rest(n);
    }

    // 1. 효과 판에 [직접 만들기] → 빈 판.
    await tester.tap(find.byTooltip('얼굴 효과'));
    await rest(40);
    await shot('k1_tray');
    await tap('faceFx.make', 40);
    await shot('k2_blank');
    if (words) {
      await app.container.read(aiWordsConsentProvider.notifier).set(on: true);
      tester.view.viewInsets = const FakeViewPadding(bottom: 600);
      await tap('maker.words', 40);
      await shot('k3_words');
      await tester.enterText(find.byKey(const ValueKey('words.input')), '분홍 하트 안경에 반짝이 많이');
      await rest(4);
      await shot('k4_typed');
      await tap('words.send', 60);
      await shot('k5_made');
      tester.view.resetViewInsets();
      await tap('words.close', 40);
      await shot('k6_pieces');
      await tester.pumpWidget(const SizedBox());
      return;
    }
    // 2. 안경 → 테 색, 글리터 → 양, 볼터치.
    await tap('maker.piece.clear_frame');
    await tap('editor.swatch.#8FCBFF');
    await shot('k3_glasses');
    await tap('maker.slot.glitter', 40);
    await tap('maker.piece.heart_cheeks');
    await tap('maker.tune.size');
    await shot('k4_glitter');
    await tap('maker.slot.charm', 40);
    await tap('maker.piece.cat_glitter');
    await tap('editor.swatch.#C6A2FF');
    await shot('k5_charm');
    await tap('maker.save', 60);
    source.onFrame!(frame);
    await rest(60);
    await shot('k6_saved');
    await tester.pumpWidget(const SizedBox());
  });
}

class _Faces implements FrameFaceFinder {
  @override
  Future<List<FaceGeometry>> find(CameraFrame frame) async {
    // MESH = 효과 공장이 재 둔 표면 점 폴더 (있으면 폰과 같은 그림).
    final dir = Platform.environment['MESH'];
    if (dir == null) {
      return [
        shotGeom(
          jsonDecode(File('test_shots/glow_face.json').readAsStringSync()) as Map<String, dynamic>,
        ),
      ];
    }
    final name = _photo.split('/').last.split('.').first;
    final pts = (jsonDecode(File('$dir/$name.json').readAsStringSync()) as Map)['pts'] as List;
    final m = Float32List.fromList([
      for (final p in pts)
        for (final v in p as List) (v as num).toDouble(),
    ]);
    final (w, h) = (frame.uprightWidth, frame.uprightHeight);
    return [
      geometryOfMesh(
        m,
        patch: FacePatch.of(m, (x, y) => frame.rgbAt((x * w).floor(), (y * h).floor())),
      ),
    ];
  }

  @override
  Future<List<FaceGeometry>> still(ui.Image upright) async => const [];

  @override
  Future<void> close() async {}
}
