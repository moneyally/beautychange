import 'dart:io';
import 'dart:ui' as ui;

import 'package:beautychange/app/router.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/live/baked.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_draw.dart';
import 'package:beautychange/features/editor/live/live_effects.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:beautychange/features/editor/live/open_photo.dart';
import 'package:beautychange/features/editor/live/push_field.dart';
import 'package:beautychange/features/editor/live/push_layer.dart';
import 'package:beautychange/features/editor/live/warp_render.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import 'support/face_fixture.dart';
import 'support/test_app.dart';

/// 막대를 끌고 획을 긋는 동안 사진 전체를 몇 번 다시 그리나 (감사 2026-12-26, 오너 "렉·발열").
void main() {
  late Directory dir;
  final t = DateTime(2026, 12, 26);
  late LutCache luts;
  final faces = [testFace()];
  Finder key(String k) => find.byKey(ValueKey(k));

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await liveToneProgram();
    await liveWarpProgram();
  });
  setUp(() {
    dir = Directory.systemTemp.createTempSync('redraw');
    luts = LutCache();
    resetGrainTiles();
  });
  tearDown(() => dir.deleteSync(recursive: true));

  String photo({int w = 900, int h = 1200}) {
    final path = '${dir.path}/p.png';
    if (!File(path).existsSync()) {
      File(path).writeAsBytesSync(
        img.encodePng(img.Image(width: w, height: h)..clear(img.ColorRgb8(214, 172, 150))),
      );
    }
    return path;
  }

  RenderPlan plan(List<(String, Map<String, Object?>)> ops) => RenderPlan.build(
    EditStack(
      ops: [
        for (final (i, (type, params)) in ops.indexed)
          EditOp(id: 'o$i', type: type, params: params, createdAt: t),
      ],
    ),
  );

  Future<void> show(
    WidgetTester tester,
    RenderPlan p, {
    PushBrush? brush,
    List<FaceGeometry>? on,
    bool wait = true,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 300,
            height: 400,
            child: LivePhoto(
              sourcePath: photo(),
              plan: p,
              luts: luts,
              faces: on ?? faces,
              brush: brush,
            ),
          ),
        ),
      ),
    );
    for (var i = 0; wait && i < 14; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  RenderBaked baked(WidgetTester tester, String k) => tester.renderObject<RenderBaked>(key(k));
  Object painter(WidgetTester tester) => tester.widget<CustomPaint>(key('editor.live')).painter!;
  // 그리는 붓은 비공개라 든 그림만 꺼내 본다.
  ui.Image mid(WidgetTester tester) => (painter(tester) as dynamic).mid as ui.Image;
  ui.Image base(WidgetTester tester) => (painter(tester) as dynamic).base as ui.Image;
  ui.Image? filtered(WidgetTester tester) => (painter(tester) as dynamic).filtered as ui.Image?;

  /// 선명한 필터 그림이 구워질 때까지.
  /// 그 사이 보인 필터 그림(작은 것 포함)을 돌려준다.
  Future<Set<ui.Image>> cooked(WidgetTester tester, {ui.Image? not}) async {
    final seen = <ui.Image>{};
    bool ready() {
      if (key('editor.live').evaluate().isEmpty) return false;
      final now = filtered(tester);
      if (now != null) seen.add(now);
      return now?.width == 900 && !identical(now, not);
    }

    for (var i = 0; i < 150 && !ready(); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 30));
    }
    expect(ready(), isTrue);
    return seen;
  }

  const skin = ('skin.smooth', <String, Object?>{'amount': 60, 'texture': 40});

  testWidgets('펜으로 긋는 동안 피부·화장까지 끝난 사진은 다시 그리지 않는다', (tester) async {
    final done = <PushStroke>[];
    final brush = PushBrush(
      mode: PushMode.push,
      size: 0.5,
      strength: 1,
      zoom: ValueNotifier(1),
      onStroke: done.add,
      draw: (s) => DrawStroke.from(s, pen: DrawPen.pen, color: const Color(0xFF112233)),
    );
    await show(
      tester,
      plan([
        skin,
        ('makeup.look', {'look': 'glam', 'amount': 100}),
      ]),
      brush: brush,
    );
    final photoBakes = baked(tester, 'editor.live.baked').bakes;
    final passes = tonePasses;
    final g = await tester.startGesture(tester.getCenter(key('editor.live.push')));
    for (var i = 0; i < 12; i++) {
      await g.moveBy(const Offset(6, 3));
      await tester.pump();
    }
    expect(baked(tester, 'editor.live.over').bakes, greaterThan(8), reason: '획은 바로 보인다');
    expect(baked(tester, 'editor.live.baked').bakes, photoBakes);
    expect(tonePasses, passes);
    await g.up();
    await tester.pump();
    expect(done.single.points.length, greaterThan(8), reason: '첫 점에서 층이 생겨도 획이 끊기지 않는다');
  });

  testWidgets('화장·효과 막대를 끄는 동안 피부 셰이더를 다시 돌리지 않는다', (tester) async {
    RenderPlan at(int lip, {int smooth = 60}) => plan([
      ('skin.smooth', {'amount': smooth, 'texture': 40}),
      ('makeup.lip', {'color': '#C8506A', 'amount': lip}),
      ('effect.soft', {'amount': 60, 'size': 40}),
    ]);
    await show(tester, at(10));
    final before = tonePasses;
    final bakes = baked(tester, 'editor.live.baked').bakes;
    for (var i = 1; i <= 5; i++) {
      await show(tester, at(10 + i * 10), wait: false);
    }
    expect(baked(tester, 'editor.live.baked').bakes, bakes + 5);
    expect(tonePasses, before);
    // 피부 값이 바뀌면 한 번만 (살짝 흐리게가 사진을 한 번 더 그려도).
    await show(tester, at(60, smooth: 61), wait: false);
    expect(tonePasses, before + 1);
  });

  testWidgets('피부를 켠 채 밝기 막대를 끄는 동안은 작은 그림으로 작게 굳히고, 멈추면 선명하게', (tester) async {
    RenderPlan at(int v) => plan([
      skin,
      ('adjust.basic', {'brightness': v}),
    ]);
    await show(tester, at(5));
    final sharp = baked(tester, 'editor.live.baked').edge;
    expect(mid(tester).width, 900);
    await show(tester, at(6), wait: false);
    expect(mid(tester).height, LivePhoto.quickLongEdge);
    expect(
      baked(tester, 'editor.live.baked').edge,
      allOf(lessThan(sharp), lessThanOrEqualTo(LivePhoto.quickBakeEdge)),
    );
    await show(tester, at(6));
    expect(mid(tester).width, 900);
    expect(baked(tester, 'editor.live.baked').edge, sharp);
  });

  testWidgets('피부가 없으면 밝기 막대는 처음부터 선명한 그림 그대로 (가볍다)', (tester) async {
    RenderPlan at(int v) => plan([
      ('adjust.basic', {'brightness': v}),
    ]);
    await show(tester, at(5));
    await show(tester, at(6), wait: false);
    expect(base(tester).width, 900);
  });

  testWidgets('얼굴형 막대를 끄는 동안 필터 그림도 작은 것을 휜다', (tester) async {
    final id = builtInFilters.first.id;
    RenderPlan at(int v) => plan([
      ('filter.lut', {'filter': id, 'amount': 80}),
      ('face.shape.slim', {'amount': v}),
    ]);
    await show(tester, at(20));
    await cooked(tester);
    await show(tester, at(30), wait: false);
    expect(base(tester).height, LivePhoto.quickLongEdge);
    expect(filtered(tester)!.height, LivePhoto.quickLongEdge);
  });

  testWidgets('필터를 바꾸면 앞 필터의 그림을 놓는다', (tester) async {
    RenderPlan at(int i) => plan([
      ('filter.lut', {'filter': builtInFilters[i].id, 'amount': 80}),
    ]);
    await show(tester, at(0));
    await cooked(tester);
    final first = filtered(tester)!;
    // 기다리는 동안 보인 작은 그림까지 모은다.
    await show(tester, at(1), wait: false);
    final seen = await cooked(tester, not: first);
    final second = filtered(tester)!;
    await tester.pump();
    expect(seen.length, greaterThan(2), reason: '앞 필터 → 작은 그림 → 선명한 그림');
    expect(second, isNot(same(first)));
    expect(
      [
        for (final i in seen)
          if (!i.debugDisposed) i,
      ],
      [second],
    );
    await tester.pumpWidget(const SizedBox());
    expect(second.debugDisposed, isTrue, reason: '닫으면 놓는다');
    expect(tester.takeException(), isNull);
  });

  testWidgets('작은 그림은 파일을 또 풀지 않고 풀어 둔 사진에서 만든다', (tester) async {
    final path = photo();
    late VoidCallback letGo;
    await tester.runAsync(() async {
      letGo = openPhotos.keep(path);
      (await openPhotos.take(path)).dispose();
    });
    RenderPlan at(int v) => plan([
      ('skin.smooth', {'amount': v}),
    ]);
    Future<void> still(int v, {required bool wait}) async {
      File(path).writeAsBytesSync([1, 2, 3]); // 다시 풀면 실패하는 파일.
      await show(tester, at(v), wait: wait);
    }

    await still(20, wait: true);
    await still(30, wait: false);
    expect(mid(tester).height, LivePhoto.quickLongEdge);
    letGo();
  });

  testWidgets('얼굴이 나중에 찾히면 모자이크 칸 색을 화장까지 넣어 다시 만든다', (tester) async {
    final p = plan([
      ('makeup.lip', {'color': '#C8506A', 'amount': 90}),
      (
        'overlay.mosaic',
        {
          'strokes': [
            {
              'm': 'pixel',
              'r': 0.1,
              'c': 30,
              'p': [0.4, 0.6, 0.6, 0.6],
            },
          ],
        },
      ),
    ]);
    Object tiles() =>
        (tester.widget<CustomPaint>(key('editor.live.mosaic')).painter as dynamic).tiles as Object;
    await show(tester, p, on: const []);
    final before = tiles();
    await show(tester, p, on: const []);
    expect(tiles(), same(before));
    await show(tester, p);
    expect(tiles(), isNot(same(before)));
  });

  testWidgets('밀기: 손을 떼 기록에 들어가도 그물을 처음부터 다시 계산하지 않는다', (tester) async {
    final strokes = <Map<String, Object?>>[];
    late PushBrush brush;
    Future<void> frame() => show(
      tester,
      plan([
        if (strokes.isNotEmpty) (pushTool, {'strokes': strokes}),
      ]),
      brush: brush,
      on: const [],
      wait: false,
    );
    brush = PushBrush(
      mode: PushMode.push,
      size: 0.37,
      strength: 0.53,
      zoom: ValueNotifier(1.3),
      onStroke: (s) => strokes.add(s.toJson()),
    );
    await show(tester, plan(const []), brush: brush, on: const []);
    for (var n = 1; n <= 3; n++) {
      final g = await tester.startGesture(
        tester.getCenter(key('editor.live.push')) + Offset(0, 17.0 * n),
      );
      for (var i = 0; i < 6; i++) {
        await g.moveBy(const Offset(7.3, 2.1));
        await tester.pump();
      }
      final live = base(tester);
      await g.up();
      await frame();
      expect(strokes, hasLength(n));
      expect(base(tester), same(live), reason: '이어 쓰면 새 그림도 안 만든다');
    }
  });

  testWidgets('자르기에 드나들어도 구워 둔 필터가 그대로 보인다', (tester) async {
    const args = EditorArgs(projectId: 'p1', category: ToolCategory.edit);
    final app = TestApp(
      fullEngine: false,
      projects: [
        Project(
          id: 'p1',
          sourcePath: photo(),
          stack: EditStack.empty.apply(
            EditOp(
              id: 'f',
              type: 'filter.lut',
              params: {'filter': builtInFilters.first.id, 'amount': 80},
              createdAt: t,
            ),
          ),
          createdAt: t,
          updatedAt: t,
        ),
      ],
    );
    await app.pump(
      tester,
      location: Routes.editorWith(project: 'p1', category: ToolCategory.edit),
    );
    await cooked(tester);
    final was = filtered(tester);
    final c = app.container.read(editorControllerProvider(args).notifier)
      ..openTool(ToolRegistry.builtIn['edit.crop']!);
    await tester.pump();
    expect(filtered(tester), same(was), reason: '들어가는 첫 화면부터');
    c.cancelTool();
    await tester.pump();
    expect(filtered(tester), same(was), reason: '나오는 첫 화면부터');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
