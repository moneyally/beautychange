import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/face_locator.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_heal.dart';
import 'package:beautychange/features/editor/live/live_makeup.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:beautychange/features/editor/live/mlkit_face_locator.dart';
import 'package:beautychange/features/editor/live/per_face.dart';
import 'package:beautychange/features/editor/live/warp_render.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import 'support/face_fixture.dart';
import 'support/test_app.dart';

/// 여러 명 사진에서 한 사람만 고치기 (ADR 0037).
class _Faces implements FaceLocator {
  const new(this.faces);

  final List<FaceGeometry> faces;

  @override
  Future<List<FaceGeometry>> locate(ui.Image upright) async => faces;
}

const _n = 480;
final DateTime _t = DateTime(2026, 12, 24);
final FaceGeometry _left = testFace(cx: 0.27, size: 0.6);
final FaceGeometry _right = testFace(cx: 0.73, size: 0.6);
final int _leftId = faceIdOf(_left);
final int _rightId = faceIdOf(_right);

RenderPlan _plan(List<(String, Map<String, Object?>, int?)> ops) => RenderPlan.build(
  EditStack(
    ops: [
      for (final (i, (type, params, face)) in ops.indexed)
        EditOp(
          id: '$i',
          type: type,
          params: params,
          target: OpTarget(faceId: face),
          createdAt: _t,
        ),
    ],
  ),
);

/// 살구색 바탕에 가는 세로 줄 (휘면 줄이 움직인 게 보인다).
String _photo(Directory dir) {
  final im = img.Image(width: _n, height: _n);
  for (final p in im) {
    final line = p.x % 12 < 2;
    p.setRgb(line ? 190 : 214, line ? 150 : 172, line ? 130 : 150);
  }
  final path = '${dir.path}/two.png';
  File(path).writeAsBytesSync(img.encodePng(im));
  return path;
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('per_face'));
  tearDown(() => dir.deleteSync(recursive: true));

  group('얼굴 번호', () {
    test('자리로 매겨서 찾은 순서가 바뀌거나 하나가 빠져도 같은 사람이다', () {
      expect(_leftId, isNot(_rightId));
      expect(faceById(_leftId, [_right, _left]), same(_left));
      expect(faceById(_rightId, [_right]), same(_right));
      expect(faceById(_leftId, [_right]), isNull, reason: '없는 사람 대신 옆 사람에게 걸지 않는다');
    });

    test('얼굴이 조금 다르게 잡혀도 이어지고, 멀리 떨어지면 다른 사람이다', () {
      final moved = testFace(cx: 0.285, cy: 0.46, size: 0.6);
      expect(faceIdOf(moved), isNot(_leftId));
      expect(faceById(_leftId, [moved, _right]), same(moved));
      expect(faceById(_leftId, [testFace(cx: 0.4, size: 0.6)]), isNull);
    });

    test('누른 자리의 얼굴, 얼굴 밖이면 없음', () {
      final all = [_left, _right];
      expect(faceAt(_left.center, all), same(_left));
      expect(faceAt(_right.center, all), same(_right));
      expect(faceAt(const Offset(0.5, 0.95), all), isNull);
    });

    test('줄 순서는 사진 왼쪽부터, 윤곽이 모자란 얼굴은 뺀다', () {
      const broken = FaceGeometry(oval: [Offset(0.1, 0.1)], leftEye: [], rightEye: []);
      expect(pickableFaces([_right, broken, _left]), [_left, _right]);
      expect(pickableFaces(null), isEmpty);
    });
  });

  group('여러 명 찾기 계산', () {
    test('얼굴 칸을 넉넉히 자르되 사진 밖으로 안 나가고, 잰 점은 사진 자리로 돌아온다', () {
      const size = Size(1000, 600);
      const box = Rect.fromLTWH(20, 100, 200, 240);
      final area = faceCropRect(box, size);
      expect(area.left, 0);
      expect(area.right, 270);
      const cut = Size(405, 540);
      // 자른 그림의 구석 두 개 = 칸의 구석.
      expect(cropToWhole(Offset.zero, area, cut, size), Offset(0, area.top / 600));
      final end = cropToWhole(const Offset(405, 540), area, cut, size);
      expect(end.dx, closeTo(0.27, 1e-9));
      expect(end.dy, closeTo(area.bottom / 600, 1e-9));
    });

    test('큰 얼굴부터 상한까지', () {
      final boxes = [for (var i = 1; i <= 12; i++) Rect.fromLTWH(0, 0, i * 10, i * 10)];
      final picked = biggestFaces(boxes);
      expect(picked, hasLength(maxFaces));
      expect(picked.first.width, 120);
      expect(picked.last.width, 50);
    });
  });

  group('값', () {
    test('한 얼굴에만 건 값은 그 얼굴만, 나머지는 모두에게 건 값', () {
      final r = LiveRecipe.from(
        _plan([
          ('face.shape.slim', {'amount': 20}, null),
          ('face.shape.slim', {'amount': 80}, _leftId),
          ('makeup.lip', {'color': '#C8506A', 'amount': 60, 'finish': 'matte'}, _rightId),
          ('skin.smooth', {'amount': 50, 'texture': 40}, _rightId),
        ]),
      );
      expect(r.reshape['face.shape.slim'], 0.2);
      expect(r.reshapeOwn.of(_left, r.reshape)['face.shape.slim'], 0.8);
      expect(r.reshapeOwn.of(_right, r.reshape)['face.shape.slim'], 0.2);
      expect(r.makeup.isEmpty, isTrue);
      expect(r.makeupOwn.of(_left, r.makeup).isEmpty, isTrue);
      expect(r.makeupOwn.of(_right, r.makeup).lip?.amount, 0.6);
      expect(r.hasMakeup, isTrue);
      expect(r.skin, noSkin);
      expect(r.skinOwn.of(_right, r.skin).smooth, 0.5);
      expect(r.hasTone, isTrue, reason: '한 사람만 매끈하게 해도 피부 단계가 돈다');
      expect(r.needsBlur, isTrue);
    });

    test('나중에 모두에게 다시 걸면 그 값이 모두를 덮는다', () {
      final r = LiveRecipe.from(
        _plan([
          ('face.shape.slim', {'amount': 80}, _leftId),
          ('face.shape.slim', {'amount': 30}, null),
        ]),
      );
      expect(r.reshape['face.shape.slim'], 0.3);
      expect(r.reshapeOwn.isEmpty, isTrue);
    });

    test('한 사람만 0 으로 낮출 수 있다', () {
      final r = LiveRecipe.from(
        _plan([
          ('face.shape.slim', {'amount': 60}, null),
          ('face.shape.slim', {'amount': 0}, _leftId),
        ]),
      );
      expect(r.reshapeOwn.of(_left, r.reshape), noReshape);
      expect(r.reshapeOwn.of(_right, r.reshape)['face.shape.slim'], 0.6);
    });

    test('잡티 자동·주름은 고른 얼굴의 자리만', () {
      const b = Blemish(0.3, 0.5, 0.01, 0.5);
      const c = Blemish(0.7, 0.5, 0.01, 0.5);
      final faces = [
        _left.withMarks(blemishes: [b]),
        _right.withMarks(blemishes: [c]),
      ];
      final h = healOf(
        _plan([
          ('skin.blemish.auto', {'amount': 60}, _leftId),
          ('skin.wrinkle', {'amount': 40}, _rightId),
        ]),
      );
      expect(h.isEmpty, isFalse);
      final job = h.jobFor(faces);
      expect(job.spots.single.x, 0.3);
      expect(job.wrinkles.single.face.center.dx, greaterThan(0.5));
      expect(job.wrinkles.single.amount, 0.4);
      expect(
        h,
        healOf(
          _plan([
            ('skin.blemish.auto', {'amount': 60}, _leftId),
            ('skin.wrinkle', {'amount': 40}, _rightId),
          ]),
        ),
        reason: '같은 값이면 같다 (막대를 안 움직이는데 흐린 그림으로 바뀌지 않게)',
      );
    });

    test('사람을 고르는 도구는 실제 얼굴 도구이고, 화장·얼굴형 도구가 빠지지 않는다', () {
      for (final id in perFaceTools) {
        expect(ToolRegistry.builtIn[id], isNotNull, reason: id);
        expect(liveTools, contains(id));
      }
      expect(perFaceTools, containsAll(reshapeTools));
      expect(perFaceTools, containsAll(makeupTools));
      expect(perFaceTools, isNot(contains('skin.blemish.manual')));
      expect(perFaceTools, isNot(contains('filter.lut')));
    });
  });

  group('그림', () {
    Future<Uint8List> export(WidgetTester tester, RenderPlan plan) async => (await tester.runAsync(
      () async {
        final out = '${dir.path}/out.png';
        await DartExporter(faces: FaceStore(_Faces([_left, _right]))).export(
          ExportRequest(sourcePath: _photo(dir), plan: plan, outPath: out, format: ImageFormat.png),
        );
        final im = img.decodePng(File(out).readAsBytesSync())!;
        return im.getBytes(order: img.ChannelOrder.rgb);
      },
    ))!;

    /// 왼쪽 반·오른쪽 반에서 원본과 달라진 픽셀 수.
    (int, int) changed(Uint8List a, Uint8List b) {
      var l = 0;
      var r = 0;
      for (var y = 0; y < _n; y++) {
        for (var x = 0; x < _n; x++) {
          final i = (y * _n + x) * 3;
          final d = [
            0,
            1,
            2,
          ].map((c) => (a[i + c] - b[i + c]).abs()).reduce((p, q) => p > q ? p : q);
          if (d <= 3) continue;
          x < _n / 2 ? l++ : r++;
        }
      }
      return (l, r);
    }

    for (final (name, tool, params) in [
      ('얼굴형', 'face.shape.slim', {'amount': 100}),
      // 립은 민무늬 사진에선 '입술이 가려짐'으로 보고 안 칠한다 → 블러셔로.
      ('블러셔', 'makeup.blush', {'color': '#F08C8C', 'amount': 100}),
      ('피부 밝기', 'skin.tone', {'warmth': 0, 'brightness': 50}),
    ]) {
      testWidgets('$name: 고른 사람만 바뀌고 옆 사람은 한 픽셀도 안 바뀐다', (tester) async {
        final before = await export(tester, _plan(const []));
        final left = changed(before, await export(tester, _plan([(tool, params, _leftId)])));
        expect(left.$1, greaterThan(60), reason: '고른 사람은 바뀐다');
        expect(left.$2, 0, reason: '옆 사람은 그대로');
        final right = changed(before, await export(tester, _plan([(tool, params, _rightId)])));
        expect(right.$1, 0);
        expect(right.$2, greaterThan(60));
        final both = changed(before, await export(tester, _plan([(tool, params, null)])));
        expect(both.$1, greaterThan(60));
        expect(both.$2, greaterThan(60));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('미리보기 휘기도 고른 사람만 (저장과 같은 그림)', (tester) async {
      await tester.runAsync(() async {
        final program = (await liveWarpProgram())!;
        final src = await decodePhoto(_photo(dir), maxLongEdge: 0);
        final r = LiveRecipe.from(
          _plan([
            ('face.shape.slim', {'amount': 100}, _leftId),
          ]),
        );
        final faces = [_left, _right];
        expect(hasWarp(faces, r.reshape), isFalse, reason: '모두에게 건 얼굴형은 없다');
        expect(hasWarp(faces, r.reshape, own: r.reshapeOwn), isTrue);
        Future<Uint8List> rgb(ui.Image im) async {
          final d = (await im.toByteData())!.buffer.asUint8List();
          return Uint8List.fromList([
            for (var i = 0; i < d.length; i += 4) ...[d[i], d[i + 1], d[i + 2]],
          ]);
        }

        final plain = await rgb(src);
        final fast = await rgb(warpImageSync(program, src, faces, r.reshape, own: r.reshapeOwn));
        final saved = await rgb(await warpImage(program, src, faces, r.reshape, own: r.reshapeOwn));
        expect(changed(plain, fast).$1, greaterThan(60));
        expect(changed(plain, fast).$2, 0);
        expect(fast, saved);
      });
    });

    testWidgets('한 사람만 피부 보정: 얼굴 안만 바뀌고 테두리는 서서히 (오려 붙인 선이 없다)', (tester) async {
      final before = await export(tester, _plan(const []));
      final after = await export(
        tester,
        _plan([
          ('skin.tone', {'warmth': 0, 'brightness': 50}, _leftId),
        ]),
      );
      int gain(double x, double y) {
        final i = ((y * _n).round() * _n + (x * _n).round()) * 3;
        return after[i] + after[i + 1] + after[i + 2] - before[i] - before[i + 1] - before[i + 2];
      }

      final box = faceBox(_left);
      final mid = gain(box.center.dx, box.center.dy);
      expect(mid, greaterThan(12));
      expect(gain(0.02, 0.95), 0, reason: '얼굴에서 먼 곳');
      expect(gain(box.left - 0.02, box.top - 0.02), 0, reason: '얼굴을 감싼 네모의 구석 (네모로 덮지 않는다)');
      // 얼굴 가운데는 모두에게 걸었을 때와 같은 색 (다른 색이 덧칠되지 않는다).
      final all = await export(
        tester,
        _plan([
          ('skin.tone', {'warmth': 0, 'brightness': 50}, null),
        ]),
      );
      final at = ((box.center.dy * _n).round() * _n + (box.center.dx * _n).round()) * 3;
      for (var c = 0; c < 3; c++) {
        expect(after[at + c], closeTo(all[at + c], 2));
      }
      // 왼쪽 테두리를 지나며: 한 칸(약 1 픽셀) 사이에 확 뛰지 않는다.
      var jump = 0;
      var last = gain(box.left - 0.08, box.center.dy);
      for (var x = box.left - 0.08; x < box.left + 0.08; x += 1 / _n) {
        final g = gain(x, box.center.dy);
        if ((g - last).abs() > jump) jump = (g - last).abs();
        last = g;
      }
      expect(jump, lessThan(mid * 0.45));
    });
  });

  group('화면', () {
    const args = EditorArgs(projectId: 'p1', category: ToolCategory.reshape);

    Future<EditorController> open(WidgetTester tester, List<FaceGeometry> faces) async {
      final app = TestApp(
        fullEngine: false,
        faceLocator: _Faces(faces),
        projects: [
          Project(
            id: 'p1',
            sourcePath: _photo(dir),
            stack: EditStack.empty,
            createdAt: _t,
            updatedAt: _t,
          ),
        ],
      );
      await app.pump(
        tester,
        location: Routes.editorWith(project: 'p1', category: ToolCategory.reshape),
      );
      for (var i = 0; i < 60; i++) {
        final ready =
            app.container.read(editorControllerProvider(args)).faces != null &&
            find.byKey(const ValueKey('editor.live')).evaluate().isNotEmpty;
        if (ready) break;
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      final c = app.container.read(editorControllerProvider(args).notifier);
      return c;
    }

    ToolDef tool(String id) => ToolRegistry.builtIn[id]!;
    Finder key(String k) => find.byKey(ValueKey(k));

    testWidgets('얼굴 하나면 고르는 줄이 없고, 값은 예전처럼 대상 없이 남는다', (tester) async {
      final c = await open(tester, [testFace()]);
      c.openTool(tool('face.shape.slim'));
      await tester.pumpAndSettle();
      expect(key('editor.faces'), findsNothing);
      expect(key('editor.live.tap'), findsNothing);
      c.setParam('amount', 40);
      await c.applyTool();
      expect(c.state.stack.active.single.target, OpTarget.none);
    });

    testWidgets('두 명이면 [모두]부터, 얼굴을 고르고 고치면 그 사람에게만 남는다', (tester) async {
      final c = await open(tester, [_right, _left]);
      c.openTool(tool('face.shape.slim'));
      await tester.pumpAndSettle();
      expect(key('editor.face.all'), findsOneWidget);
      expect(c.state.faceId, isNull);
      c.setParam('amount', 20);
      await tester.tap(key('editor.face.0'));
      await tester.pumpAndSettle();
      expect(c.state.faceId, _leftId, reason: '줄의 첫 얼굴 = 사진 왼쪽 사람');
      expect(c.state.draft!.params['amount'], 20, reason: '모두에게 건 값에서 시작한다');
      c.setParam('amount', 70);
      await tester.tap(key('editor.face.1'));
      await tester.pumpAndSettle();
      expect(c.state.draft!.params['amount'], 20, reason: '옆 사람은 모두에게 건 값 그대로');
      await tester.tap(key('editor.tool.done'));
      await tester.pumpAndSettle();
      final ops = c.state.stack.active;
      expect(
        [for (final o in ops) (o.target.faceId, o.params['amount'])],
        [(null, 20), (_leftId, 70)],
      );
      expect(c.state.faceId, isNull, reason: '다음 도구는 다시 모두에게서');
      expect(tester.takeException(), isNull);
    });

    testWidgets('사진에서 얼굴을 눌러 고르고, 한 번 더 누르면 모두로 돌아간다', (tester) async {
      final c = await open(tester, [_left, _right]);
      c.openTool(tool('face.eyes.size'));
      await tester.pumpAndSettle();
      final area = tester.getRect(key('editor.live.tap'));
      Offset at(Offset p) => area.topLeft + Offset(p.dx * area.width, p.dy * area.height);
      await tester.tapAt(at(_right.center));
      await tester.pump(const Duration(milliseconds: 400));
      expect(c.state.faceId, _rightId);
      expect(key('editor.live.ring.$_rightId'), findsOneWidget);
      await tester.tapAt(at(const Offset(0.5, 0.97)));
      await tester.pump(const Duration(milliseconds: 400));
      expect(c.state.faceId, _rightId, reason: '빈 곳을 눌러도 그대로');
      await tester.tapAt(at(_right.center));
      await tester.pumpAndSettle();
      expect(c.state.faceId, isNull);
    });

    testWidgets('취소하면 고른 사람에게 건 것까지 묶음 전체가 되돌아간다', (tester) async {
      final c = await open(tester, [_left, _right]);
      c.openTool(tool('face.shape.slim'));
      await tester.pumpAndSettle();
      await tester.tap(key('editor.face.0'));
      await tester.pumpAndSettle();
      c.setParam('amount', 70);
      await tester.tap(key('editor.face.1'));
      await tester.pumpAndSettle();
      expect(c.state.stack.active, hasLength(1));
      await tester.tap(key('editor.tool.cancel'));
      await tester.pumpAndSettle();
      expect(c.state.stack.active, isEmpty);
      expect(c.state.faceId, isNull);
    });

    testWidgets('사진 전체 도구(필터)에는 고르는 줄이 없다', (tester) async {
      final c = await open(tester, [_left, _right]);
      c.openTool(tool('filter.lut'));
      await tester.pumpAndSettle();
      expect(key('editor.faces'), findsNothing);
    });
  });
}
