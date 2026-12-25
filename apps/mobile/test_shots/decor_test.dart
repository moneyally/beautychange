// 꾸미기 눈 확인: 실제 화면을 손가락으로 만져서 찍는다 (전체 시험에 안 들어감).
//   FACES_JSON=/path/faces_all.json PHOTO=studio_profile flutter test test_shots/decor_test.dart --update-goldens
// 결과: test_shots/out/dc_*.png (저장소에 안 넣음).
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/face_locator.dart';
import 'package:beautychange/features/editor/live/live_decor.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import '../test/support/test_app.dart';
import 'shot_kit.dart';

void main() {
  final path = Platform.environment['FACES_JSON'];
  final photo = Platform.environment['PHOTO'] ?? 'studio_profile';
  final dark = Platform.environment['DARK'] != null;
  setUpAll(shotFonts);

  testWidgets('꾸미기', skip: path == null, (tester) async {
    tester.platformDispatcher.localesTestValue = const [Locale('ko', 'KR')];
    tester.platformDispatcher.localeTestValue = const Locale('ko', 'KR');
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    tester.view
      ..devicePixelRatio = 2
      ..physicalSize = const Size(780, 1688);
    addTearDown(tester.view.reset);
    final dir = Directory('test_shots/out')..createSync(recursive: true);
    final src = '${dir.absolute.path}/dc_src.png';
    File(src).writeAsBytesSync(
      img.encodePng(img.decodeWebP(File('assets/ai_covers/$photo.webp').readAsBytesSync())!),
    );
    final shot = (jsonDecode(File(path!).readAsStringSync()) as List)
        .cast<Map<String, dynamic>>()
        .firstWhere((s) => (s['file'] as String).contains(photo));
    final t = DateTime(2026, 12, 24);
    final locator = ShotFaces([
      for (final f in shot['faces'] as List) shotGeom((f as Map)['geom'] as Map<String, dynamic>),
    ]);
    final app = TestApp(
      settings: AppSettings(
        onboardingDone: true,
        birthYear: 1998,
        themeMode: dark ? AppThemeMode.dark : AppThemeMode.light,
      ),
      fullEngine: false,
      faceLocator: locator,
      projects: [
        Project(id: 'p1', sourcePath: src, stack: EditStack.empty, createdAt: t, updatedAt: t),
      ],
    );
    await app.pump(
      tester,
      location: Routes.editorWith(project: 'p1', category: ToolCategory.decor),
    );
    const args = EditorArgs(projectId: 'p1', category: ToolCategory.decor);
    Future<void> settle([int n = 12]) async {
      for (var i = 0; i < n; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    Future<void> snap(String name) =>
        expectLater(find.byType(MaterialApp), matchesGoldenFile('out/dc_$name.png'));
    Future<void> tap(String key) async {
      await tester.ensureVisible(find.byKey(ValueKey(key)));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byKey(ValueKey(key)));
      await settle();
    }

    await settle(40);
    await snap('0_open');
    final c = app.container.read(editorControllerProvider(args).notifier);
    Rect box() => tester.getRect(find.byKey(const ValueKey('decor.stage')));
    Offset at(double x, double y) => box().topLeft + Offset(box().width * x, box().height * y);
    Future<void> drag(Offset a, Offset b) async {
      final g = await tester.startGesture(a);
      for (var i = 1; i <= 10; i++) {
        await g.moveTo(Offset.lerp(a, b, i / 10)!);
        await tester.pump(const Duration(milliseconds: 16));
      }
      await g.up();
      await settle(4);
    }

    // 글자
    await tester.runAsync(() => c.switchTool(ToolRegistry.builtIn['overlay.text']!));
    await settle();
    await snap('1_text_empty');
    await tap('decor.text.add');
    await tester.enterText(find.byKey(const ValueKey('decor.input')), '오늘의 기록');
    await settle(4);
    await snap('2_text_input');
    await tap('decor.input.done');
    await snap('3_text_added');
    await drag(at(0.5, 0.78), at(0.5, 0.9));
    await tap('decor.font.pen');
    await tap('decor.tab.color');
    await snap('4_text_color');
    await tap('decor.tab.style');
    await tap('decor.style.outline');
    await snap('5_text_outline');
    await tap('decor.tab.opacity');
    await snap('6_text_opacity');
    // 스티커
    await tap('deck.tool.overlay.sticker');
    await snap('7_sticker_empty');
    await tap('decor.sticker.${builtInStickers.first.id}');
    await snap('8_sticker_added');
    await tap('decor.group.heart');
    await tap('decor.sticker.${builtInStickers.firstWhere((s) => s.group == 'heart').id}');
    final knob = tester.getCenter(find.byKey(const ValueKey('decor.resize')));
    await drag(knob, knob + const Offset(50, 10));
    await drag(at(0.53, 0.53), at(0.8, 0.2));
    await snap('9_sticker_heart');
    // 모자이크
    await tap('deck.tool.overlay.mosaic');
    await snap('a_mosaic_open');
    await tap('mosaic.faces');
    await snap('b_mosaic_faces');
    // 프레임
    await tap('deck.tool.overlay.frame');
    for (final k in ['thin', 'instant', 'round', 'film', 'stitch', 'scallop', 'tape']) {
      await tap('decor.frame.$k');
      await snap('f_$k');
    }
    c.setParam('frame', 'instant');
    await settle();
    await tap('editor.tool.done');
    await settle();
    await snap('z_done');
    await tester.runAsync(() async {
      await DartExporter(luts: c.luts, faces: FaceStore(locator)).export(
        ExportRequest(
          sourcePath: src,
          plan: c.previewPlan,
          outPath: '${dir.absolute.path}/dc_saved.png',
          format: ImageFormat.png,
        ),
      );
    });
  });

  // 글꼴 × 모양 한 장 (여러 줄·긴 글·글꼴에 없는 글자까지).
  testWidgets('글꼴과 모양', (tester) async {
    await tester.runAsync(() async {
      const w = 2200;
      final h = 190 * builtInDecorFonts.length;
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec)..drawColor(const Color(0xFF8E7F86), BlendMode.src);
      final layers = [
        for (final (i, f) in builtInDecorFonts.indexed)
          for (final (j, st) in DecorStyle.values.indexed)
            (
              tool: 'overlay.text',
              layer: DecorLayer(
                n: i * 10 + j,
                x: (j + 0.5) / DecorStyle.values.length,
                y: (i + 0.5) / builtInDecorFonts.length,
                size: 46 / h,
                text: j.isEven ? '오늘 하루 Hi 12' : '우리 둘이\nlove 봄날',
                font: f.id,
                style: st,
                color: const ['#FFFFFF', '#FF4D7D', '#FFD84D', '#111114', '#7DB8FF'][j],
              ),
            ),
      ];
      paintDecor(
        canvas,
        DecorSpace(
          recipe: LiveRecipe.from(RenderPlan.build(EditStack.empty)),
          baseW: w,
          baseH: h,
          outer: Size(w.toDouble(), h.toDouble()),
        ),
        layers,
      );
      final im = await rec.endRecording().toImage(w, h);
      final png = await im.toByteData(format: ui.ImageByteFormat.png);
      File('test_shots/out/dc_fonts.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  });
}
