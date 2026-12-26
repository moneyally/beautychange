// 내 효과 저장 → 동그라미 → 고르는 판 → 이름 바꾸기 (ADR 0059) 를 진짜 엔진(가짜 렌즈)으로 찍는다. PHOTO=세로 사진 경로, OUT=출력 폴더.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/testing.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/features/camera/camera_controller.dart';
import 'package:beautychange/features/camera/live/camera_frame.dart';
import 'package:beautychange/features/camera/live/fallback_camera_engine.dart';
import 'package:beautychange/features/camera/live/frame_faces.dart';
import 'package:beautychange/features/camera/live/live_camera_engine.dart';
import 'package:beautychange/features/camera/live/mesh_faces.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/face_patch.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import '../test/support/fake_live_source.dart';
import '../test/support/test_app.dart';
import 'shot_kit.dart';

final String _out = Platform.environment['OUT'] ?? 'out';
final String _photo = Platform.environment['PHOTO'] ?? 'assets/ai_covers/glow_closeup.webp';

void main() {
  setUpAll(shotFonts);

  testWidgets('내 효과 흐름', (tester) async {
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
        LiveCameraEngine(source: source, exporter: DartExporter(), faces: _Faces()),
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
    final camera = app.container.read(cameraControllerProvider.notifier);
    final effects = app.container.read(faceEffectCatalogProvider);
    Future<void> wear(String id) async {
      unawaited(camera.setFaceEffect(effects.byId(id)));
      source.onFrame!(frame);
      await rest(15);
    }

    await wear('cat_glitter');
    await shot('m1_wear');
    await tester.tap(find.byKey(const ValueKey('camera.saveLook')));
    await rest(12);
    await shot('m2_saved');
    for (final (id, look) in const [('eyehole', 1), ('heart_cheeks', 0), ('heart_sun', 3)]) {
      final s = app.container.read(cameraControllerProvider);
      unawaited(camera.selectIndex(s.order.originalIndex + look));
      await rest(10);
      await wear(id);
      await tester.tap(find.byKey(const ValueKey('camera.saveLook')));
      await rest(12);
    }
    final all = app.container.read(cameraControllerProvider).order;
    unawaited(camera.selectIndex(all.originalIndex - 2));
    source.onFrame!(frame);
    await rest(110);
    await shot('m3_swipe');
    await tester.tap(find.byKey(const ValueKey('camera.pickerOpen')));
    await rest(50);
    await shot('m4_picker');
    await tester.tapAt(const Offset(200, 100));
    await rest(20);
    await tester.tap(find.byKey(const ValueKey('camera.editLook')));
    await rest(20);
    await shot('m5_edit');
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
