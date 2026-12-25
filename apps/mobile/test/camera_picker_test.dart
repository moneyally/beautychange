// 카메라 고르는 판 (docs/design/CAMERA_REMODEL_PLAN.md ②): 카메라 묶음과 필터 전부를 내 모습에 입힌 그림으로 고른다.
import 'dart:typed_data';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/testing.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/l10n/camera_labels.g.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/features/camera/camera_controller.dart';
import 'package:beautychange/features/camera/live/camera_frame.dart';
import 'package:beautychange/features/camera/live/fallback_camera_engine.dart';
import 'package:beautychange/features/camera/live/live_camera_engine.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/live_effects.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_live_source.dart';
import 'support/test_app.dart';

Future<void> settle(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.pump(const Duration(seconds: 1));
  await tester.pumpAndSettle();
}

final Finder sheet = find.byKey(const ValueKey('camera.picker'));
Finder card(String id) => find.byKey(ValueKey('camera.pick.$id'));
Finder tab(String id) => find.byKey(ValueKey('camera.picker.tab.$id'));
Finder knob(String id) =>
    find.descendant(of: find.byKey(ValueKey('camera.picker.$id')), matching: find.byType(Slider));

Future<TestApp> openPicker(WidgetTester tester, {TestApp? app}) async {
  final a = app ?? TestApp();
  await a.pump(tester, location: Routes.camera);
  await settle(tester);
  await tester.tap(find.byKey(const ValueKey('camera.pickerOpen')));
  await settle(tester);
  expect(sheet, findsOneWidget);
  return a;
}

void main() {
  CameraViewState stateOf(TestApp a) => a.container.read(cameraControllerProvider);

  testWidgets('이름을 누르면 판이 열리고, 카메라 8개와 원본이 이름과 함께 보인다', (tester) async {
    tester.view
      ..physicalSize = const Size(390, 1200)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await openPicker(tester);
    expect(card('original'), findsOneWidget);
    for (final c in builtInCameras) {
      expect(card('camera:${c.id}'), findsOneWidget);
      expect(find.text(cameraLabel(en, c.id)), findsWidgets);
    }
  });

  testWidgets('카메라를 누르면 판이 안 닫히고 바로 바뀌며, 막대 둘이 그 카메라 값만 움직인다', (tester) async {
    final app = await openPicker(tester);
    expect(find.byType(Slider), findsNothing, reason: '원본엔 조절할 게 없다');
    await tester.tap(card('camera:old_phone'));
    await settle(tester);
    expect(sheet, findsOneWidget);
    expect(stateOf(app).camera!.id, 'old_phone');
    expect(find.text(cameraNote(en, 'old_phone')), findsOneWidget);
    final before = app.camera.left!.ops;

    tester.widget<Slider>(knob('grain')).onChanged!(100);
    await settle(tester);
    final grain = app.camera.left!.ops;
    expect(grain['effect.grain']!['amount'], (before['effect.grain']!['amount']! as int) * 2);
    expect(grain['effect.soft'], before['effect.soft']);

    tester.widget<Slider>(knob('strength')).onChanged!(25);
    await settle(tester);
    expect(app.camera.left!.intensity, 50);
    expect(stateOf(app).intensity, 25);

    // 두 번 누르면 정해 둔 값으로 (공통 약속).
    await tester.tap(knob('strength'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(knob('strength'));
    await settle(tester);
    expect(stateOf(app).intensities.cameraOf(stateOf(app).camera!), (strength: 50, grain: 50));
  });

  testWidgets('옆 탭에는 필터가 하나도 안 빠지고 다 있다', (tester) async {
    final app = await openPicker(tester);
    final order = stateOf(app).order;
    for (final c in builtInFilterCategories) {
      await tester.ensureVisible(tab(c.id));
      await tester.tap(tab(c.id));
      await settle(tester);
      final want = order.slots.where((s) => s.camera == null && s.filter?.category == c.id).length;
      final grid = tester.widget<GridView>(find.byType(GridView));
      expect((grid.childrenDelegate as SliverChildBuilderDelegate).childCount, want, reason: c.id);
    }
  });

  testWidgets('필터를 고르면 세기 막대 하나와 ☆ — ☆ 를 누르면 즐겨찾기 탭이 생기고 고른 필터는 그대로다', (tester) async {
    final app = await openPicker(tester);
    expect(tab('favorite'), findsNothing);
    await tester.ensureVisible(tab('film'));
    await tester.tap(tab('film'));
    await settle(tester);
    final f = builtInFilters.firstWhere((f) => f.category == 'film');
    await tester.tap(card(f.id));
    await settle(tester);
    expect(stateOf(app).filter!.id, f.id);
    expect(find.byType(Slider), findsOneWidget);
    await tester.tap(find.descendant(of: sheet, matching: find.byTooltip(en.filterFavoriteAdd)));
    await settle(tester);
    expect(tab('favorite'), findsOneWidget);
    expect(stateOf(app).filter!.id, f.id);
    expect(app.container.read(appSettingsProvider).favoriteFilters, [f.id]);
  });

  testWidgets('판을 닫았다 다시 열면 고른 것이 있는 탭에서 시작한다', (tester) async {
    final app = await openPicker(tester);
    await tester.ensureVisible(tab('mood'));
    await tester.tap(tab('mood'));
    await settle(tester);
    final f = builtInFilters.firstWhere((f) => f.category == 'mood');
    await tester.tap(card(f.id));
    await settle(tester);
    await tester.tap(find.descendant(of: sheet, matching: find.byTooltip(en.commonClose)));
    await settle(tester);
    expect(sheet, findsNothing);
    await tester.tap(find.byKey(const ValueKey('camera.pickerOpen')));
    await settle(tester);
    expect(card(f.id), findsOneWidget);
    expect(stateOf(app).filter!.id, f.id);
  });

  testWidgets('실시간 카메라면 카드 그림은 지금 비친 내 모습이고, 카메라마다 다르다', (tester) async {
    resetGrainTiles();
    final source = FakeCameraSource();
    final engine = LiveCameraEngine(source: source, exporter: DartExporter());
    final app = TestApp(
      cameraEngine: FallbackCameraEngine(
        FakeCameraEngine(failWith: EngineErrorCode.unsupported),
        engine,
      ),
    );
    await app.pump(tester, location: Routes.camera);
    await settle(tester);
    source.onFrame!(_flat(30, 40, r: 200, g: 120, b: 90));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('camera.pickerOpen')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final pictures = find.descendant(of: sheet, matching: find.byType(RawImage));
    for (var i = 0; i < 200 && pictures.evaluate().length < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
    }
    final images = tester.widgetList<RawImage>(pictures).map((r) => r.image!).toList();
    expect(images.length, greaterThanOrEqualTo(4));
    expect(images.first.width, 330, reason: '견본이 아니라 지금 프레임으로 구운 크기');
    final colors = <int>{};
    await tester.runAsync(() async {
      for (final image in images.take(4)) {
        final px = (await image.toByteData())!;
        colors.add(px.getUint32((image.height ~/ 2 * image.width + image.width ~/ 2) * 4));
      }
    });
    expect(colors.length, 4, reason: '원본·카메라 셋이 서로 다른 색');
    await tester.pumpWidget(const SizedBox());
  });
}

/// 한 가지 색으로 찬 프레임.
CameraFrame _flat(int w, int h, {required int r, required int g, required int b}) {
  final bytes = Uint8List(w * h * 4);
  for (var i = 0; i < bytes.length; i += 4) {
    bytes
      ..[i] = b
      ..[i + 1] = g
      ..[i + 2] = r
      ..[i + 3] = 255;
  }
  return CameraFrame(
    width: w,
    height: h,
    format: FrameFormat.bgra8888,
    planes: [FramePlane(bytes, bytesPerRow: w * 4, bytesPerPixel: 4)],
  );
}
