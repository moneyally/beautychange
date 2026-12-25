import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/features/editor/decor_stage.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/live/face_locator.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_decor.dart';
import 'package:beautychange/features/editor/live/live_draw.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:beautychange/features/editor/live/live_mosaic.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import 'support/face_fixture.dart';
import 'support/screen_sweep.dart' show devices;
import 'support/test_app.dart';

class _Faces implements FaceLocator {
  const new(this.faces);

  final List<FaceGeometry> faces;

  @override
  Future<List<FaceGeometry>> locate(ui.Image upright) async => faces;
}

/// 꾸미기를 편집기에서 (ADR 0042): 손가락으로 넣고 옮기고 다시 고치고 되돌린다.
void main() {
  final t = DateTime(2026, 12, 25);
  const args = EditorArgs(projectId: 'p1', category: ToolCategory.decor);
  Finder key(String k) => find.byKey(ValueKey(k));
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('decor'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<(TestApp, EditorController)> open(
    WidgetTester tester, {
    List<FaceGeometry> faces = const [],
    EditStack? stack,
    int birthYear = 1998,
  }) async {
    final path = '${dir.path}/p.png';
    File(path).writeAsBytesSync(
      img.encodePng(img.Image(width: 300, height: 400)..clear(img.ColorRgb8(120, 130, 140))),
    );
    final app = TestApp(
      fullEngine: false,
      faceLocator: _Faces(faces),
      settings: AppSettings(onboardingDone: true, birthYear: birthYear),
      projects: [
        Project(
          id: 'p1',
          sourcePath: path,
          stack: stack ?? EditStack.empty,
          createdAt: t,
          updatedAt: t,
        ),
      ],
    );
    await app.pump(
      tester,
      location: Routes.editorWith(project: 'p1', category: ToolCategory.decor),
    );
    for (var i = 0; i < 60; i++) {
      if (app.container.read(editorControllerProvider(args)).faces != null &&
          key('editor.live').evaluate().isNotEmpty) {
        break;
      }
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    return (app, app.container.read(editorControllerProvider(args).notifier));
  }

  EditorState st(TestApp app) => app.container.read(editorControllerProvider(args));
  Future<void> tap(WidgetTester tester, String k) async {
    await tester.ensureVisible(key(k));
    await tester.pumpAndSettle();
    await tester.tap(key(k));
    await tester.pumpAndSettle();
  }

  Rect stage(WidgetTester tester) => tester.getRect(key('decor.stage'));
  Offset center(WidgetTester tester, TestApp app, DecorLayer l) {
    final r = stage(tester);
    final frame = frameOf(app.container.read(editorControllerProvider(args).notifier).previewPlan);
    // 자르기·돌리기 없는 사진에서만 쓴다.
    final inner = photoIn(frame, const Size(300, 400), r.size);
    return r.topLeft + inner.topLeft + Offset(l.x * inner.width, l.y * inner.height);
  }

  Future<void> write(WidgetTester tester, String text) async {
    await tester.enterText(key('decor.input'), text);
    await tap(tester, 'decor.input.done');
  }

  Future<void> drag(WidgetTester tester, Offset a, Offset b) async {
    final g = await tester.startGesture(a);
    for (var i = 1; i <= 8; i++) {
      await g.moveTo(Offset.lerp(a, b, i / 8)!);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await tester.pumpAndSettle();
  }

  testWidgets('글자: 쓰고 → 옮기고 → 완료 → 사진 위 글자를 눌러 다시 고친다', (tester) async {
    final (app, c) = await open(tester);
    await tap(tester, 'editor.tool.$textTool');
    await tap(tester, 'decor.text.add');
    await write(tester, '봄날의 기록');
    var l = c.layers.single;
    expect((l.text, st(app).picked), ('봄날의 기록', l.n));
    // 넣은 자리는 사진 안.
    expect(stage(tester).contains(center(tester, app, l)), isTrue);

    await drag(tester, center(tester, app, l), stage(tester).topLeft + const Offset(90, 60));
    l = c.layers.single;
    expect(
      (center(tester, app, l) - stage(tester).topLeft - const Offset(90, 60)).distance,
      lessThan(12),
    );

    await tap(tester, 'decor.tab.font');
    await tap(tester, 'decor.font.jua');
    await tap(tester, 'decor.tab.style');
    await tap(tester, 'decor.style.box');
    await tap(tester, 'decor.tab.color');
    await tap(tester, 'editor.swatch.${decorColors[2]}');
    await tap(tester, 'decor.align');
    l = c.layers.single;
    expect(
      (l.font, l.style, l.color, l.align),
      ('jua', DecorStyle.box, decorColors[2], DecorAlign.right),
    );

    await tap(tester, 'editor.tool.done');
    expect(st(app).draft, isNull);
    expect(st(app).stack.active.single.type, textTool);

    // 도구를 열지 않고 글자를 누르면 그 글자를 고친다.
    await tester.tapAt(center(tester, app, l));
    await tester.pumpAndSettle();
    expect((st(app).draft?.tool.id, st(app).picked), (textTool, l.n));
    await tap(tester, 'decor.corner');
    await write(tester, '여름');
    expect(c.layers.single.text, '여름');
    expect(c.layers.single.font, 'jua');
    await tap(tester, 'editor.tool.done');

    // 되돌리기 한 번 = 고치기 전 글자.
    await tester.runAsync(c.undo);
    await tester.pumpAndSettle();
    expect(decorLayersOf(c.previewPlan).single.layer.text, '봄날의 기록');
  });

  testWidgets('글자 느낌: 쓰면서 고르면 그대로 놓이고, 다음 글자도 이어 쓰고, 나중에 바꿔도 자리는 그대로', (tester) async {
    final (_, c) = await open(tester);
    await tap(tester, 'editor.tool.$textTool');
    (String, DecorStyle, String) worn(DecorLayer l) => (l.font, l.style, l.color);
    (String, DecorStyle, String) of(TextLook k) => (k.font, k.style, k.color);
    TextLook look(String id) => builtInTextLooks.firstWhere((k) => k.id == id);

    // 안 고르면 첫 느낌(자막), 아래쪽에.
    await tap(tester, 'decor.text.add');
    await write(tester, '첫 줄');
    expect(worn(c.layers.single), of(builtInTextLooks.first));
    expect(c.layers.single.y, greaterThan(0.8));

    await tap(tester, 'decor.text.more');
    await tap(tester, 'decor.input.look.bubble');
    await write(tester, '안녕');
    final bubble = c.layers.last;
    expect(worn(bubble), of(look('bubble')));
    expect(bubble.y, lessThan(0.4));
    // 다음 글자는 앞에 쓰던 모습.
    await tap(tester, 'decor.text.more');
    await write(tester, '또 안녕');
    expect(worn(c.layers.last), of(look('bubble')));

    // 판에서 바꾸면 자리는 그대로, 글꼴·모양·색·크기만.
    final before = c.pickedLayer!;
    await tap(tester, 'decor.look.hand');
    final after = c.pickedLayer!;
    expect(worn(after), of(look('hand')));
    expect((after.x, after.y, after.text), (before.x, before.y, '또 안녕'));
    expect(after.size, greaterThan(before.size));
    // 쓰기 화면에서 다시 열어 바꿔도 같다.
    await tap(tester, 'decor.corner');
    await tap(tester, 'decor.input.look.caption');
    await write(tester, '바꿈');
    expect(worn(c.pickedLayer!), of(look('caption')));
    expect(c.pickedLayer!.text, '바꿈');
  });

  testWidgets('어느 느낌으로 긴 글을 넣어도 사진 밖으로 나가지 않는다', (tester) async {
    final (_, c) = await open(tester);
    await tap(tester, 'editor.tool.$textTool');
    const photo = Size(300, 400);
    for (final look in builtInTextLooks) {
      for (final text in ['아', '오늘 하루도 정말 길었다 그래도 좋았다', '첫 줄\n둘째 줄\n셋째 줄']) {
        c.addText(text, look: look);
        final l = c.pickedLayer!;
        final box = DecorSpace(
          recipe: LiveRecipe.from(c.previewPlan),
          outer: photo,
          baseW: photo.width.round(),
          baseH: photo.height.round(),
        ).boxOf(l);
        final reason = '${look.id} "$text"';
        for (final corner in [
          Offset(-box.size.width, -box.size.height) / 2,
          Offset(box.size.width, -box.size.height) / 2,
          Offset(-box.size.width, box.size.height) / 2,
          Offset(box.size.width, box.size.height) / 2,
        ]) {
          expect((Offset.zero & photo).contains(box.global(corner)), isTrue, reason: reason);
        }
        c.deleteLayer();
      }
    }
  });

  testWidgets('다 지우면 사진에서도 없어지고, 아무것도 안 넣으면 기록이 남지 않는다', (tester) async {
    final (app, c) = await open(tester);
    await tap(tester, 'editor.tool.$textTool');
    await tap(tester, 'editor.tool.done');
    expect(st(app).stack.active, isEmpty);

    await tap(tester, 'editor.tool.$textTool');
    await tap(tester, 'decor.text.add');
    await write(tester, '   ');
    expect(c.layers, isEmpty);
    await tap(tester, 'decor.text.add');
    await write(tester, '안녕');
    await tap(tester, 'editor.tool.done');
    await tap(tester, 'editor.tool.$textTool');
    await tester.tapAt(center(tester, app, c.layers.single));
    await tester.pumpAndSettle();
    await tap(tester, 'decor.delete');
    expect(c.layers, isEmpty);
    await tap(tester, 'editor.tool.done');
    expect(decorLayersOf(c.previewPlan), isEmpty);

    // 취소하면 열기 전으로.
    await tester.runAsync(c.undo);
    await tester.pumpAndSettle();
    await tap(tester, 'editor.tool.$textTool');
    await tester.tapAt(center(tester, app, c.layers.single));
    await tester.pumpAndSettle();
    await tap(tester, 'decor.delete');
    await tap(tester, 'editor.tool.cancel');
    expect(decorLayersOf(c.previewPlan), hasLength(1));
  });

  testWidgets('두 손가락은 고른 스티커를 키우고 돌린다 — 사진은 그대로, 안 골랐으면 사진이 커진다', (tester) async {
    final (app, c) = await open(tester);
    await tap(tester, 'editor.tool.$stickerTool');
    await tap(tester, 'decor.sticker.${builtInStickers.first.id}');
    final before = c.layers.single;
    final shown = stage(tester);

    Future<void> pinch(Offset at) async {
      final a = await tester.startGesture(at - const Offset(30, 0), pointer: 7);
      await tester.pump(const Duration(milliseconds: 16));
      final b = await tester.startGesture(at + const Offset(30, 0), pointer: 8);
      for (var i = 1; i <= 8; i++) {
        final arm = Offset.fromDirection(i * 0.05, 30 + i * 4);
        await a.moveTo(at - arm);
        await b.moveTo(at + arm);
        await tester.pump(const Duration(milliseconds: 16));
      }
      await a.up();
      await b.up();
      await tester.pumpAndSettle();
    }

    await pinch(center(tester, app, before));
    final after = c.layers.single;
    expect(after.size / before.size, closeTo(62 / 30, 0.1));
    expect(after.turn, closeTo(0.4, 0.03));
    expect(stage(tester), shown, reason: '사진이 같이 커지면 안 된다');

    await tester.tapAt(shown.topLeft + const Offset(6, 6));
    await tester.pumpAndSettle();
    expect(st(app).picked, isNull);
    await pinch(shown.topCenter + const Offset(0, 40));
    expect(stage(tester).width, greaterThan(shown.width * 1.5));
    expect(c.layers.single, after);
  });

  testWidgets('손잡이 한 손으로 크기, 하나 더, 뒤집기, 맨 앞으로 (글자와 스티커를 함께 센다)', (tester) async {
    final (app, c) = await open(tester);
    await tap(tester, 'editor.tool.$stickerTool');
    await tap(tester, 'decor.sticker.${builtInStickers.first.id}');
    final one = c.layers.single;
    final mid = center(tester, app, one);
    final knob = tester.getCenter(key('decor.resize'));
    await drag(tester, knob, mid + (knob - mid) * 1.5);
    expect(c.layers.single.size / one.size, closeTo(1.5, 0.15));
    expect((c.layers.single.turn + math.pi) % (2 * math.pi) - math.pi, closeTo(0, 0.02));

    await tap(tester, 'decor.corner');
    expect(c.layers.single.flip, isTrue);
    await tap(tester, 'decor.duplicate');
    expect(c.layers, hasLength(2));
    expect(st(app).picked, c.layers.last.n);
    expect(c.layers.first.n, isNot(c.layers.last.n));

    // 글자를 넣으면 스티커 위, 스티커를 맨 앞으로 보내면 글자 위.
    await tap(tester, 'deck.tool.$textTool');
    await tap(tester, 'decor.text.add');
    await write(tester, '위');
    expect(decorLayersOf(c.previewPlan).last.tool, textTool);
    await tap(tester, 'deck.tool.$stickerTool');
    await tester.runAsync(() => c.pickLayer(stickerTool, c.layers.first.n));
    await tester.pumpAndSettle();
    await tap(tester, 'decor.front');
    expect(decorLayersOf(c.previewPlan).last.tool, stickerTool);
  });

  testWidgets('가운데 줄에 가까우면 딱 붙는다', (tester) async {
    final (app, c) = await open(tester);
    await tap(tester, 'editor.tool.$stickerTool');
    await tap(tester, 'decor.sticker.${builtInStickers.first.id}');
    final from = center(tester, app, c.layers.single);
    await drag(tester, from, from + const Offset(50, 50));
    expect(c.layers.single.x, isNot(closeTo(0.5, 0.001)));
    final off = center(tester, app, c.layers.single);
    await drag(tester, off, Offset(stage(tester).center.dx + 4, off.dy));
    expect(c.layers.single.x, closeTo(0.5, 1e-6));
  });

  testWidgets('${DecorLayer.maxLayers}개가 차면 더 넣지 않고 알려 준다', (tester) async {
    final full = EditStack.empty.apply(
      EditOp(
        id: 'a',
        type: stickerTool,
        params: {
          'layers': [
            for (var i = 0; i < DecorLayer.maxLayers; i++)
              DecorLayer(
                n: i + 1,
                x: 0.5,
                y: 0.5,
                size: 0.1,
                sticker: builtInStickers.first.id,
              ).toJson(),
          ],
        },
        createdAt: t,
      ),
    );
    final (_, c) = await open(tester, stack: full);
    await tap(tester, 'editor.tool.$stickerTool');
    await tap(tester, 'decor.sticker.${builtInStickers.first.id}');
    expect(c.layers, hasLength(DecorLayer.maxLayers));
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('만지는 동안 조절판 높이가 바뀌지 않는다 (사진이 출렁이면 자리가 어긋난다)', (tester) async {
    final (app, c) = await open(tester);
    for (final (tool, add) in [
      (textTool, () => c.addText('안녕')),
      (stickerTool, () => c.addSticker(builtInStickers.first.id)),
      (stickerTool, () => c.addSticker(builtInStickers.firstWhere((s) => s.group == 'heart').id)),
    ]) {
      await tester.runAsync(() => c.switchTool(ToolRegistry.builtIn[tool]!));
      await tester.pumpAndSettle();
      final before = stage(tester);
      add();
      await tester.pumpAndSettle();
      expect(st(app).picked, isNotNull);
      expect(stage(tester), before, reason: tool);
    }
  });

  testWidgets('그리기: 긋는 대로 남고, 톡 누르면 점, 펜·색은 다음 획부터, 되돌리기·지우개·이어 그리기', (tester) async {
    final (app, c) = await open(tester);
    await tap(tester, 'editor.tool.$drawTool');
    List<DrawStroke> now() => drawOf(c.previewPlan);
    final photo = tester.getRect(key('editor.live.push'));
    Offset at(double x, double y) => photo.topLeft + Offset(photo.width * x, photo.height * y);

    // 아무것도 안 그렸는데 지우개부터면 남길 게 없다.
    await tap(tester, 'draw.mode.erase');
    await drag(tester, at(0.2, 0.2), at(0.6, 0.2));
    expect(now(), isEmpty);
    await tap(tester, 'draw.mode.pen');

    await drag(tester, at(0.2, 0.3), at(0.8, 0.3));
    expect(now().single.pen, DrawPen.pen);
    expect(now().single.points.first.dx, closeTo(0.2, 0.02));
    expect(now().single.points.last.dx, closeTo(0.8, 0.02));
    expect(now().single.points.first.dy, closeTo(0.3, 0.02));

    await tester.tapAt(at(0.5, 0.6));
    await tester.pumpAndSettle();
    expect(now(), hasLength(2), reason: '톡 누르면 점');

    c.setParam('color', '#FF4D79');
    await tap(tester, 'draw.mode.crayon');
    await drag(tester, at(0.3, 0.5), at(0.7, 0.7));
    expect(now().last.pen, DrawPen.crayon);
    expect(now().last.color, const Color(0xFFFF4D79));
    expect(now().first.color, const Color(0xFFFFFFFF), reason: '앞에 그린 건 그대로');

    await tap(tester, 'draw.undo');
    expect(now(), hasLength(2));

    await tap(tester, 'editor.tool.done');
    expect(drawOf(c.previewPlan), hasLength(2));
    // 다시 열면 이어서 그린다 (기록이 둘로 늘지 않는다).
    await tap(tester, 'editor.tool.$drawTool');
    await drag(tester, at(0.1, 0.8), at(0.9, 0.8));
    await tap(tester, 'editor.tool.done');
    expect(drawOf(c.previewPlan), hasLength(3));
    expect(
      st(app).stack.active.where((o) => o.type == drawTool).last.params['strokes'],
      hasLength(3),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('모자이크: 톡 눌러도 가려지고, 얼굴은 한 번에, 지우개·되돌리기', (tester) async {
    final (app, c) = await open(tester, faces: [testFace(size: 0.5)]);
    List<MosaicStroke> strokes() => mosaicOf(c.previewPlan);
    await tap(tester, 'editor.tool.$mosaicTool');
    final box = tester.getRect(key('editor.live.push'));
    // 가린 게 없는데 지우개부터는 아무 일도 없다.
    await tap(tester, 'mosaic.mode.erase');
    await tester.tapAt(box.center);
    await tester.pumpAndSettle();
    expect(strokes(), isEmpty);

    await tap(tester, 'mosaic.mode.pixel');
    await tester.tapAt(box.topLeft + const Offset(40, 40));
    await tester.pumpAndSettle();
    expect(strokes(), hasLength(1));
    await tap(tester, 'mosaic.faces');
    expect(strokes(), hasLength(2));
    expect(key('editor.live.mosaic'), findsOneWidget);
    await tap(tester, 'mosaic.mode.erase');
    await drag(tester, box.center, box.center + const Offset(30, 0));
    expect(strokes().last.mode, MosaicMode.erase);
    await tap(tester, 'mosaic.undo');
    expect(strokes(), hasLength(2));
    await tap(tester, 'editor.tool.done');

    // 다시 열면 이어서 고치고, 다 걷어 내면 사진이 돌아온다.
    await tap(tester, 'editor.tool.$mosaicTool');
    expect(strokes(), hasLength(2));
    await tap(tester, 'mosaic.undo');
    await tap(tester, 'mosaic.undo');
    await tap(tester, 'editor.tool.done');
    expect(strokes(), isEmpty);
    expect(key('editor.live.mosaic'), findsNothing);
    expect(st(app).stack.active, isNotEmpty);
  });

  testWidgets('프레임을 고르면 색·두께가 나오고, 없음이면 사라진다', (tester) async {
    final (app, c) = await open(tester);
    await tap(tester, 'editor.tool.$frameTool');
    expect(key('editor.swatches'), findsNothing);
    await tap(tester, 'editor.tool.done');
    expect(st(app).stack.active, isEmpty);

    await tap(tester, 'editor.tool.$frameTool');
    await tap(tester, 'decor.frame.instant');
    expect(key('editor.swatches'), findsOneWidget);
    expect(key('editor.live.frame'), findsOneWidget);
    await tap(tester, 'editor.swatch.#FFD9E3');
    expect(frameOf(c.previewPlan)!.color, const Color(0xFFFFD9E3));
    c.setParam('frame', 'film');
    await tester.pumpAndSettle();
    expect(key('editor.swatches'), findsNothing);
    c.setParam('frame', 'none');
    await tester.pumpAndSettle();
    expect(key('editor.live.frame'), findsNothing);
  });

  testWidgets('길게 누르면 원본 비교 — 글자를 고르지 않는다', (tester) async {
    final (app, c) = await open(tester);
    await tap(tester, 'editor.tool.$stickerTool');
    await tap(tester, 'decor.sticker.${builtInStickers.first.id}');
    final at = center(tester, app, c.layers.single);
    await tap(tester, 'editor.tool.done');
    final g = await tester.startGesture(at);
    await tester.pump(const Duration(milliseconds: 700));
    expect(st(app).comparing, isTrue);
    await g.up(timeStamp: const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
    expect(st(app).comparing, isFalse);
    expect(st(app).draft, isNull);
  });

  for (final device in devices) {
    testWidgets('${device.name}: 판이 넘치지 않고 단추가 다 눌린다', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = device.text;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.binding.setSurfaceSize(device.size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final (app, c) = await open(tester, faces: [testFace(size: 0.5)]);
      Future<void> go(String tool) async {
        if (st(app).draft == null) {
          c.openTool(ToolRegistry.builtIn[tool]!);
        } else {
          await tester.runAsync(() => c.switchTool(ToolRegistry.builtIn[tool]!));
        }
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: tool);
      }

      await go(textTool);
      await tap(tester, 'decor.text.add');
      await write(tester, '아주 길게 쓴 글자가 두 줄로 넘어가는 경우까지 본다');
      for (final tab in ['font', 'color', 'style', 'opacity']) {
        await tap(tester, 'decor.tab.$tab');
        expect(tester.takeException(), isNull, reason: tab);
      }
      // 긴 글자도 처음엔 사진 폭 안에.
      final space = tester.widget<DecorStage>(find.byType(DecorStage)).space;
      expect(space.boxOf(c.layers.single).size.width, lessThan(space.inner.width));
      await go(stickerTool);
      await tap(tester, 'decor.sticker.${builtInStickers.first.id}');
      await tap(tester, 'decor.fade');
      await tap(tester, 'decor.group.life');
      await go(mosaicTool);
      await tap(tester, 'mosaic.faces');
      await go(frameTool);
      await tap(tester, 'decor.frame.thin');
      expect(tester.takeException(), isNull);
      // 사진이 조절판에 밀려 사라지지 않는다.
      expect(tester.getSize(key('editor.live')).shortestSide, greaterThan(90));
    });
  }
}
