import 'dart:io';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/l10n/labels.g.dart';
import 'package:beautychange/features/editor/crop_frame.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import 'support/test_app.dart';

RenderPlan _plan(List<(String, Map<String, Object?>)> ops) {
  var stack = EditStack.empty;
  for (final (i, (type, params)) in ops.indexed) {
    stack = stack.apply(
      EditOp(id: 'o$i', type: type, params: params, createdAt: DateTime(2026, 12, 21)),
    );
  }
  return RenderPlan.build(stack);
}

/// 왼쪽 절반 빨강, 오른쪽 절반 파랑.
String _halves(Directory dir, int w, int h) {
  final image = img.Image(width: w, height: h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      image.setPixelRgb(x, y, x < w ~/ 2 ? 230 : 20, 20, x < w ~/ 2 ? 20 : 230);
    }
  }
  final path = '${dir.path}/halves.png';
  File(path).writeAsBytesSync(img.encodePng(image));
  return path;
}

void main() {
  group('틀 끌기 계산', () {
    test('옮겨도 크기는 그대로이고 그림 밖으로 나가지 않는다', () {
      const r = CropRect(0.2, 0.2, 0.5, 0.5);
      final moved = moveCrop(r, const Offset(0.9, -0.9));
      expect(moved, const CropRect(0.5, 0, 0.5, 0.5));
    });

    test('자유 비율에서 모서리를 끌면 맞은편 모서리는 그대로다', () {
      const r = CropRect(0.2, 0.2, 0.5, 0.5);
      final next = dragCorner(
        r,
        CropGrip.bottomRight,
        const Offset(0.9, 0.5),
        const Size(300, 300),
      );
      expect(next.x, 0.2);
      expect(next.y, 0.2);
      expect(next.w, closeTo(0.7, 1e-9));
      expect(next.h, closeTo(0.3, 1e-9));
    });

    test('왼쪽 위 모서리를 끌면 오른쪽 아래가 고정점이다', () {
      const r = CropRect(0.2, 0.2, 0.5, 0.5);
      final next = dragCorner(r, CropGrip.topLeft, const Offset(0.1, 0.4), const Size(300, 300));
      expect(next.x + next.w, closeTo(0.7, 1e-9));
      expect(next.y + next.h, closeTo(0.7, 1e-9));
      expect(next.x, closeTo(0.1, 1e-9));
      expect(next.y, closeTo(0.4, 1e-9));
    });

    test('비율을 고르면 모서리를 어디로 끌어도 그 비율로만 바뀐다', () {
      const size = Size(400, 300);
      const r = CropRect(0.1, 0.1, 0.3, 0.4);
      for (final p in const [Offset(0.9, 0.3), Offset(0.3, 0.95), Offset(0.6, 0.6)]) {
        final next = dragCorner(r, CropGrip.bottomRight, p, size, ratio: 4 / 5);
        expect(next.w * size.width / (next.h * size.height), closeTo(0.8, 1e-9), reason: '$p');
        expect(next.x + next.w <= 1 + 1e-9 && next.y + next.h <= 1 + 1e-9, isTrue, reason: '$p');
      }
    });

    test('그림 끝에 닿으면 더 커지지 않는다', () {
      const r = CropRect(0.5, 0.5, 0.2, 0.2);
      final next = dragCorner(r, CropGrip.bottomRight, const Offset(3, 3), const Size(300, 300));
      expect(next.x + next.w, closeTo(1, 1e-9));
      expect(next.y + next.h, closeTo(1, 1e-9));
    });

    test('아주 작게 줄여도 최소 크기는 남는다', () {
      const r = CropRect(0.2, 0.2, 0.5, 0.5);
      final next = dragCorner(
        r,
        CropGrip.bottomRight,
        const Offset(0.2, 0.2),
        const Size(300, 300),
      );
      expect(next.w, minCropSide);
      expect(next.h, minCropSide);
    });
  });

  group('잘라서 저장', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('crop_export'));
    tearDown(() => dir.deleteSync(recursive: true));

    Future<img.Image> export(WidgetTester tester, String src, RenderPlan p) async {
      final out = '${dir.path}/out.png';
      final result = await tester.runAsync(
        () => DartExporter().export(
          ExportRequest(sourcePath: src, plan: p, outPath: out, format: ImageFormat.png),
        ),
      );
      final saved = img.decodePng(File(out).readAsBytesSync())!;
      expect((saved.width, saved.height), (result!.width, result.height));
      return saved;
    }

    testWidgets('오른쪽 절반을 자르면 크기는 절반, 색은 오른쪽(파랑)만 남는다', (tester) async {
      final src = _halves(dir, 40, 20);
      final saved = await export(
        tester,
        src,
        _plan([
          (
            'edit.crop',
            {
              'rect': {'x': 0.5, 'y': 0, 'w': 0.5, 'h': 1},
              'aspect': 'free',
            },
          ),
        ]),
      );
      expect((saved.width, saved.height), (20, 20));
      for (final x in [1, 10, 18]) {
        final px = saved.getPixel(x, 10);
        expect(px.b, greaterThan(200), reason: 'x=$x');
        expect(px.r, lessThan(60), reason: 'x=$x');
      }
    });

    testWidgets('비율만 고르면 가운데에서 가장 크게 자른다 (가로 사진 1:1)', (tester) async {
      final src = _halves(dir, 40, 20);
      final saved = await export(
        tester,
        src,
        _plan([
          ('edit.crop', {'aspect': 'r1_1'}),
        ]),
      );
      expect((saved.width, saved.height), (20, 20));
      // 가운데를 잘랐으니 왼쪽은 빨강, 오른쪽은 파랑.
      expect(saved.getPixel(2, 10).r, greaterThan(200));
      expect(saved.getPixel(17, 10).b, greaterThan(200));
    });

    testWidgets('자른 뒤 90° 돌려도 고른 비율이 그대로다', (tester) async {
      final src = _halves(dir, 40, 20);
      final saved = await export(
        tester,
        src,
        _plan([
          (
            'edit.crop',
            {
              'rect': {'x': 0, 'y': 0, 'w': 0.5, 'h': 1},
              'aspect': 'r4_5',
            },
          ),
          ('edit.rotate', {'angle': 90, 'flipH': false, 'flipV': false}),
        ]),
      );
      expect(saved.width / saved.height, closeTo(0.8, 0.06));
    });

    testWidgets('톤(하이라이트)을 같이 써도 자른 칸 그대로 저장한다', (tester) async {
      final src = _halves(dir, 40, 20);
      final saved = await export(
        tester,
        src,
        _plan([
          ('adjust.basic', {'highlights': 30}),
          (
            'edit.crop',
            {
              'rect': {'x': 0, 'y': 0, 'w': 0.5, 'h': 1},
              'aspect': 'free',
            },
          ),
        ]),
      );
      expect((saved.width, saved.height), (20, 20));
      expect(saved.getPixel(10, 10).r, greaterThan(200), reason: '왼쪽(빨강)만 남는다');
      expect(saved.getPixel(10, 10).b, lessThan(80));
    });
  });

  group('미리보기', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('crop_live'));
    tearDown(() => dir.deleteSync(recursive: true));

    Future<void> show(WidgetTester tester, Widget child) async {
      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: SizedBox(width: 300, height: 300, child: child),
          ),
        );
        for (var i = 0; i < 10; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
          await tester.pump();
        }
      });
      await tester.pump();
    }

    final cropHalf = _plan([
      (
        'edit.crop',
        {
          'rect': {'x': 0, 'y': 0, 'w': 0.25, 'h': 1},
          'aspect': 'free',
        },
      ),
    ]);

    testWidgets('자른 계획이면 그림 칸도 잘린 비율이다', (tester) async {
      final path = _halves(dir, 40, 20);
      await show(tester, LivePhoto(sourcePath: path, plan: cropHalf, luts: LutCache()));
      final box = tester.getSize(find.byKey(const ValueKey('editor.live')));
      expect(box.width / box.height, closeTo(0.5, 0.01));
    });

    testWidgets('틀을 고르는 동안은 자르기 전 전체 그림 위에 틀이 꼭 맞게 얹힌다', (tester) async {
      final path = _halves(dir, 40, 20);
      await show(
        tester,
        LivePhoto(
          sourcePath: path,
          plan: cropHalf,
          luts: LutCache(),
          applyCrop: false,
          overlay: (_, _) => CropFrame(rect: null, aspect: 'free', onChanged: (_) {}),
        ),
      );
      final photo = tester.getRect(find.byKey(const ValueKey('editor.live')));
      final frame = tester.getRect(find.byKey(const ValueKey('crop.frame')));
      expect(photo.width / photo.height, closeTo(2, 0.01));
      expect(frame, photo);
    });

    testWidgets('모서리를 끌면 그 자리로, 가운데를 끌면 옮겨서 값을 알려 준다', (tester) async {
      final changes = <CropRect>[];
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: 200,
              child: CropFrame(
                rect: const CropRect(0.1, 0.1, 0.5, 0.5).toJson(),
                aspect: 'free',
                onChanged: changes.add,
              ),
            ),
          ),
        ),
      );
      // 오른쪽 아래 모서리 (180, 120) → (240, 160).
      await tester.dragFrom(const Offset(180, 120), const Offset(60, 40));
      expect(changes.last.x, closeTo(0.1, 1e-9));
      expect(changes.last.w, closeTo(0.7, 0.02));
      expect(changes.last.h, closeTo(0.7, 0.02));
      changes.clear();
      // 가운데 (105, 70) 를 끌면 크기 그대로 옮긴다.
      await tester.dragFrom(const Offset(105, 70), const Offset(30, 20));
      expect(changes.last.w, closeTo(0.5, 1e-9));
      expect(changes.last.x, closeTo(0.2, 0.02));
      expect(changes.last.y, closeTo(0.2, 0.02));
    });

    testWidgets('틀 밖을 끌면 아무것도 안 바뀐다', (tester) async {
      final changes = <CropRect>[];
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: 200,
              child: CropFrame(
                rect: const CropRect(0.1, 0.1, 0.3, 0.3).toJson(),
                aspect: 'free',
                onChanged: changes.add,
              ),
            ),
          ),
        ),
      );
      await tester.dragFrom(const Offset(280, 190), const Offset(-30, -30));
      expect(changes, isEmpty);
    });
  });

  group('편집기', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('crop_editor'));
    tearDown(() => dir.deleteSync(recursive: true));

    const args = EditorArgs(projectId: 'p1', category: ToolCategory.edit);

    Future<TestApp> open(WidgetTester tester) async {
      final t = DateTime(2026, 12, 21);
      final app = TestApp(
        fullEngine: false,
        projects: [
          Project(
            id: 'p1',
            sourcePath: _halves(dir, 40, 20),
            stack: EditStack.empty,
            createdAt: t,
            updatedAt: t,
          ),
        ],
      );
      await tester.runAsync(() async {
        await app.pump(
          tester,
          location: Routes.editorWith(project: 'p1', category: ToolCategory.edit),
        );
        await tester.tap(find.text(toolLabel(en, 'edit.crop')));
        for (var i = 0; i < 10; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
          await tester.pump();
        }
      });
      await tester.pump(const Duration(seconds: 1));
      return app;
    }

    testWidgets('엔진 없는 빌드에도 자르기가 보이고, 열면 사진 위에 틀이 뜬다', (tester) async {
      final app = await open(tester);
      final c = app.container.read(editorControllerProvider(args).notifier);
      expect(c.toolsIn(ToolCategory.edit).map((t) => t.id), contains('edit.crop'));
      expect(c.cropping, isTrue);
      expect(find.byType(CropFrame), findsOneWidget);
      for (final v in ['free', 'r1_1', 'r4_5', 'r3_4', 'r9_16', 'r16_9', 'id_photo']) {
        expect(find.text(paramValueLabel(en, v)), findsOneWidget, reason: v);
      }
    });

    testWidgets('비율을 바꾸면 옮겨 둔 틀을 버리고, 처음 값으로를 누르면 자유·전체로', (tester) async {
      final app = await open(tester);
      app.container
          .read(editorControllerProvider(args).notifier)
          .setParam('rect', const CropRect(0, 0, 0.3, 0.3).toJson());
      await tester.tap(find.text(paramValueLabel(en, 'r4_5')));
      await tester.pump();
      var d = app.container.read(editorControllerProvider(args)).draft!;
      expect(d.params['aspect'], 'r4_5');
      expect(d.params['rect'], isNull);
      await tester.tap(find.byKey(const ValueKey('editor.tool.reset')));
      await tester.pump();
      d = app.container.read(editorControllerProvider(args)).draft!;
      expect(d.params['aspect'], 'free');
      expect(d.params['rect'], isNull);
    });

    testWidgets('완료를 누르면 자르기가 확정되고 미리보기가 잘린 그림으로 바뀐다', (tester) async {
      final app = await open(tester);
      final c = app.container.read(editorControllerProvider(args).notifier)
        ..setParam('aspect', 'r1_1');
      await tester.runAsync(() async {
        await tester.tap(find.byKey(const ValueKey('editor.tool.done')));
        for (var i = 0; i < 5; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
          await tester.pump();
        }
      });
      await tester.pump(const Duration(seconds: 1));
      final s = app.container.read(editorControllerProvider(args));
      expect(s.stack.active.single.type, 'edit.crop');
      expect(c.cropping, isFalse);
      expect(find.byType(CropFrame), findsNothing);
      final box = tester.getSize(find.byKey(const ValueKey('editor.live')));
      expect(box.width / box.height, closeTo(1, 0.01));
    });
  });
}
