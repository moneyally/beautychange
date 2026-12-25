import 'dart:io';
import 'dart:typed_data';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/features/editor/bend_frame.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/live_bend.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import 'support/test_app.dart';

/// 다리 길이·원근 (ADR 0050).
RenderPlan plan(List<(String, Map<String, Object?>)> ops) {
  var stack = EditStack.empty;
  for (final (i, (type, params)) in ops.indexed) {
    stack = stack.apply(EditOp(id: '$i', type: type, params: params, createdAt: DateTime(2026)));
  }
  return RenderPlan.build(stack);
}

const legs = Bend(top: 0.4, bottom: 0.9, stretch: 0.4);

void main() {
  group('자리 계산', () {
    test('아무 값이 없으면 아무것도 안 바뀐다', () {
      final r = LiveRecipe.from(
        plan([
          (legsTool, {'amount': 0}),
          (perspectiveTool, {'vertical': 0, 'horizontal': 0}),
        ]),
      );
      expect(r.bend, Bend.none);
      expect(r.outputSize(300, 400), (w: 300, h: 400));
    });

    test('앞으로 갔다 거꾸로 오면 제자리 (다리·원근·돌리기·자르기를 섞어도)', () {
      for (final r in [
        const LiveRecipe(bend: legs),
        const LiveRecipe(bend: Bend(vertical: 0.8, horizontal: -0.5)),
        const LiveRecipe(
          bend: Bend(top: 0.3, bottom: 0.8, stretch: 0.3, vertical: -1, horizontal: 1),
          angle: 90,
          flipH: true,
          cropRect: {'x': 0.1, 'y': 0.2, 'w': 0.6, 'h': 0.5},
        ),
        const LiveRecipe(bend: legs, angle: 12),
      ]) {
        for (final p in const [Offset(0.3, 0.1), Offset(0.62, 0.55), Offset(0.9, 0.97)]) {
          final o = r.baseToOut(640, 480, const Size(300, 400), p.dx, p.dy);
          final back = r.outToBase(640, 480, const Size(300, 400), o);
          expect((back - p).distance, lessThan(1e-6), reason: '$p');
        }
      }
    });

    test('다리: 띠 위·아래는 크기 그대로, 띠 안만 길어지고 사진이 그만큼 길어진다', () {
      final r = const LiveRecipe(bend: legs).outputSize(1000, 1000);
      expect(r.w, 1000);
      expect(r.h, (1000 * legs.grow).round());
      expect(legs.grow, inInclusiveRange(1.12, 1.2));
      double px(double y) => legs.forward(0.5, y).dy * legs.grow * 1000;
      // 얼굴이 있는 위쪽 300픽셀은 그대로 300픽셀, 발밑도 그대로.
      expect(px(0.3) - px(0), closeTo(300, 1e-6));
      expect(px(1) - px(0.9), closeTo(100, 1e-6));
      expect(px(0.7) - px(0.6), closeTo(140, 1e-6), reason: '띠 가운데는 1.4배');
      // 가로는 안 변한다.
      expect(legs.forward(0.2, 0.6).dx, 0.2);
    });

    test('띠 경계에서 갑자기 꺾이지 않는다', () {
      double slope(double y) =>
          (legs.forward(0.5, y + 0.001).dy - legs.forward(0.5, y - 0.001).dy) / 0.002;
      for (var y = 0.05; y < 0.95; y += 0.005) {
        expect((slope(y + 0.005) - slope(y)).abs(), lessThan(0.04), reason: '$y');
      }
    });

    test('원근: 어떤 값에서도 사진 밖 빈 구석이 안 보인다', () {
      for (final v in [-1.0, -0.4, 0.0, 0.7, 1.0]) {
        for (final h in [-1.0, 0.0, 0.5, 1.0]) {
          final b = Bend(vertical: v, horizontal: h);
          for (final c in const [
            Offset.zero,
            Offset(1, 0),
            Offset(0, 1),
            Offset(1, 1),
            Offset(0.5, 0),
          ]) {
            final p = b.back(c.dx, c.dy);
            expect(p.dx, inInclusiveRange(-1e-9, 1 + 1e-9), reason: '$v $h $c');
            expect(p.dy, inInclusiveRange(-1e-9, 1 + 1e-9), reason: '$v $h $c');
          }
        }
      }
    });

    test('원근 방향: 세로 + 는 위쪽을 넓게, 가로 + 는 왼쪽을 넓게', () {
      const v = Bend(vertical: 1);
      double wide(double y) => v.forward(0.9, y).dx - v.forward(0.1, y).dx;
      expect(wide(0.1), greaterThan(wide(0.9) * 1.4));
      const h = Bend(horizontal: 1);
      double tall(double x) => h.forward(x, 0.9).dy - h.forward(x, 0.1).dy;
      expect(tall(0.1), greaterThan(tall(0.9) * 1.4));
    });

    test('띠 값: 틀리면 처음 자리, 너무 얇으면 넓힌다', () {
      expect(legsBand(null), Bend.legsStart);
      expect(legsBand('x'), Bend.legsStart);
      final (a, b) = legsBand(legsBandValue(0.99, 1));
      expect(b - a, greaterThanOrEqualTo(Bend.minBand - 1e-9));
      expect(b, lessThanOrEqualTo(1));
    });
  });

  group('그리기 (저장)', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('bend'));
    tearDown(() => dir.deleteSync(recursive: true));

    /// 자리마다 색이 다른 사진: 빨강 = 가로, 초록 = 세로.
    String photo() {
      final i = img.Image(width: 200, height: 300);
      for (final p in i) {
        p.setRgb((p.x * 255 / 199).round(), (p.y * 255 / 299).round(), 90);
      }
      final f = File('${dir.path}/p.png')..writeAsBytesSync(img.encodePng(i));
      return f.path;
    }

    Future<(Uint8List, int, int)> render(RenderPlan plan) => DartExporter().render(
      ExportRequest(sourcePath: photo(), plan: plan, outPath: ''),
      lens: CameraLens.rear,
    );

    // 그림을 옮기는 식(캔버스)과 자리를 옮기는 식(얼굴·붓·스티커)이 다르면 화장이 얼굴에서 어긋난다.
    for (final (name, ops) in <(String, List<(String, Map<String, Object?>)>)>[
      (
        '다리',
        [
          (legsTool, {'band': legsBandValue(0.4, 0.9), 'amount': 100}),
        ],
      ),
      (
        '원근',
        [
          (perspectiveTool, {'vertical': 40, 'horizontal': -30}),
        ],
      ),
      (
        '다리 + 원근 + 90도 + 자르기',
        [
          (legsTool, {'band': legsBandValue(0.3, 0.8), 'amount': 60}),
          (perspectiveTool, {'vertical': -35, 'horizontal': 20}),
          ('edit.rotate', {'angle': 90, 'flipH': true, 'flipV': false}),
          (
            'edit.crop',
            {
              'rect': {'x': 0.1, 'y': 0.15, 'w': 0.7, 'h': 0.6},
              'aspect': 'free',
            },
          ),
        ],
      ),
    ]) {
      testWidgets('$name: 그린 그림의 점마다 자리 계산과 같은 곳의 색이다', (tester) async {
        final p = plan(ops);
        final (rgba, w, h) = (await tester.runAsync(() => render(p)))!;
        final r = LiveRecipe.from(p);
        expect((w: w, h: h), r.outputSize(200, 300));
        for (var y = 4; y < h - 4; y += 9) {
          for (var x = 4; x < w - 4; x += 9) {
            final at = r.outToBase(
              200,
              300,
              Size(w.toDouble(), h.toDouble()),
              Offset(x + 0.5, y + 0.5),
            );
            final i = (y * w + x) * 4;
            expect(rgba[i], closeTo(at.dx * 255, 4), reason: '가로 $x,$y');
            expect(rgba[i + 1], closeTo(at.dy * 255, 4), reason: '세로 $x,$y');
            expect(rgba[i + 3], 255);
          }
        }
      });
    }

    testWidgets('필터를 섞어도 다리 늘린 띠에 이음새가 없다', (tester) async {
      final flat = img.Image(width: 120, height: 200)..clear(img.ColorRgb8(150, 120, 110));
      final f = File('${dir.path}/flat.png')..writeAsBytesSync(img.encodePng(flat));
      final (rgba, w, h) = (await tester.runAsync(
        () => DartExporter().render(
          ExportRequest(
            sourcePath: f.path,
            plan: plan([
              (legsTool, {'band': legsBandValue(0.3, 0.9), 'amount': 100}),
              ('filter.lut', {'filter': 'portrait_neutral', 'amount': 50}),
            ]),
            outPath: '',
          ),
          lens: CameraLens.rear,
        ),
      ))!;
      final first = [rgba[0], rgba[1], rgba[2]];
      for (var y = 0; y < h; y++) {
        final i = (y * w + w ~/ 2) * 4;
        for (var c = 0; c < 3; c++) {
          expect((rgba[i + c] - first[c]).abs(), lessThanOrEqualTo(1), reason: '줄 $y');
        }
      }
    });
  });

  group('편집기', () {
    late Directory dir;
    late String photo;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('bend_ui');
      photo = '${dir.path}/p.png';
      File(photo).writeAsBytesSync(img.encodePng(img.Image(width: 300, height: 400)));
    });
    tearDown(() => dir.deleteSync(recursive: true));

    Future<EditorController> open(WidgetTester tester, String tool) async {
      final app = TestApp(
        fullEngine: false,
        projects: [
          Project(
            id: 'p',
            sourcePath: photo,
            stack: EditStack.empty,
            createdAt: DateTime(2026),
            updatedAt: DateTime(2026),
          ),
        ],
      );
      await app.pump(tester, location: Routes.editorWith(project: 'p'));
      for (var i = 0; i < 40; i++) {
        final ready = app.container
            .read(editorControllerProvider(const EditorArgs(projectId: 'p')))
            .faces;
        if (ready != null && find.byKey(const ValueKey('editor.live')).evaluate().isNotEmpty) break;
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      final c = app.container.read(
        editorControllerProvider(const EditorArgs(projectId: 'p')).notifier,
      )..openTool(ToolRegistry.builtIn[tool]!);
      await tester.pumpAndSettle();
      return c;
    }

    testWidgets('얼굴이 없는 사진에서도 다리 길이·원근이 보인다', (tester) async {
      final c = await open(tester, legsTool);
      expect(c.toolsIn(ToolCategory.reshape).map((t) => t.id), contains(legsTool));
      expect(c.toolsIn(ToolCategory.edit).map((t) => t.id), contains(perspectiveTool));
    });

    testWidgets('줄을 끌면 그 줄만 옮겨지고, 줄에서 먼 곳을 끌면 아무 일도 없다', (tester) async {
      final c = await open(tester, legsTool);
      final frame = find.byType(LegsFrame);
      (double, double) band() => legsBand(
        c.previewPlan.steps.where((s) => s.tool.id == legsTool).firstOrNull?.params['band'],
      );
      final box = tester.getRect(frame);
      Offset at(double y) => Offset(box.center.dx, box.top + box.height * y);
      const start = Bend.legsStart;
      await tester.dragFrom(at(start.$1), Offset(0, -box.height * 0.1));
      await tester.pumpAndSettle();
      expect(band().$1, closeTo(start.$1 - 0.1, 0.02));
      expect(band().$2, closeTo(start.$2, 1e-3));
      final now = band();
      await tester.dragFrom(at(0.15), const Offset(0, 40));
      await tester.pumpAndSettle();
      expect(band(), now);
      // 위 줄은 아래 줄을 못 넘는다.
      await tester.dragFrom(at(now.$1), Offset(0, box.height));
      await tester.pumpAndSettle();
      expect(band().$2 - band().$1, greaterThanOrEqualTo(Bend.minBand - 1e-3));
    });

    testWidgets('원근을 열면 격자가 보이고, 닫으면 없어진다', (tester) async {
      final c = await open(tester, perspectiveTool);
      expect(find.byType(TiltGrid), findsOneWidget);
      c.cancelTool();
      await tester.pumpAndSettle();
      expect(find.byType(TiltGrid), findsNothing);
    });
  });
}
