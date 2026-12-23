import 'package:beautychange/app/router.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/test_app.dart';

/// 곡선 판·색상별 조정판 (adjust.curve · adjust.hsl).
void main() {
  final t = DateTime(2026, 12, 23);
  final project = Project(
    id: 'p1',
    sourcePath: '/fake/p1.jpg',
    stack: EditStack.empty,
    createdAt: t,
    updatedAt: t,
  );
  const args = EditorArgs(projectId: 'p1');

  Future<(TestApp, EditorController)> open(WidgetTester tester, String tool) async {
    final app = TestApp(projects: [project]);
    await app.pump(tester, location: Routes.editorWith(project: 'p1'));
    final c = app.container.read(editorControllerProvider(args).notifier)
      ..openTool(ToolRegistry.builtIn[tool]!);
    await tester.pumpAndSettle();
    return (app, c);
  }

  Object? param(TestApp app, String name) =>
      app.container.read(editorControllerProvider(args)).draft!.params[name];

  test('곡선·색상별 조정이 편집기 도구 목록에 들어간다', () {
    expect(editorSupports(ToolRegistry.builtIn['adjust.curve']!), isTrue);
    expect(editorSupports(ToolRegistry.builtIn['adjust.hsl']!), isTrue);
  });

  group('곡선 판', () {
    testWidgets('빈 곳을 누르면 점이 생기고, 끌면 움직이고, 위로 멀리 끌면 지워진다', (tester) async {
      final (app, _) = await open(tester, 'adjust.curve');
      final box = find.byKey(const ValueKey('curve.box'));
      final rect = tester.getRect(box);
      await tester.tapAt(rect.topLeft + Offset(rect.width / 2, rect.height * 0.25));
      await tester.pumpAndSettle();
      var curve = ToneCurve.normalize(param(app, 'curve'))!['rgb']!;
      expect(curve.length, 3);
      expect(curve[1][1], greaterThan(170), reason: '판 위쪽을 눌렀으니 밝게');

      final point = rect.topLeft + Offset(rect.width / 2, rect.height * 0.25);
      await tester.dragFrom(point, Offset(0, rect.height * 0.4));
      await tester.pumpAndSettle();
      curve = ToneCurve.normalize(param(app, 'curve'))!['rgb']!;
      expect(curve.length, 3);
      expect(curve[1][1], lessThan(140), reason: '아래로 끌었으니 어둡게');

      final now = rect.topLeft + Offset(rect.width / 2, rect.height * (1 - curve[1][1] / 255));
      await tester.dragFrom(now, Offset(0, -rect.height * 1.5));
      await tester.pumpAndSettle();
      expect(param(app, 'curve'), isNull, reason: '가운데 점을 지우면 곧은 선 = 곡선 없음');
      expect(tester.takeException(), isNull);
    });

    testWidgets('채널을 바꿔 그린 곡선은 그 채널에만, 두 번 누르면 그 채널만 처음으로', (tester) async {
      final (app, _) = await open(tester, 'adjust.curve');
      final rect = tester.getRect(find.byKey(const ValueKey('curve.box')));
      final spot = rect.topLeft + Offset(rect.width * 0.4, rect.height * 0.3);
      await tester.tapAt(spot);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('curve.channel.r')));
      await tester.pumpAndSettle();
      await tester.tapAt(rect.topLeft + Offset(rect.width * 0.6, rect.height * 0.6));
      await tester.pumpAndSettle();
      var curve = ToneCurve.normalize(param(app, 'curve'))!;
      expect(curve.keys, containsAll(['rgb', 'r']));

      await tester.tapAt(rect.center);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(rect.center);
      await tester.pumpAndSettle();
      curve = ToneCurve.normalize(param(app, 'curve'))!;
      expect(curve.keys, ['rgb'], reason: '빨강만 처음으로, 전체 곡선은 그대로');
    });

    testWidgets('조절판이 스크롤되는 큰 글씨에서도 판 위 위아래 끌기는 점을 움직인다 (스크롤이 가져가지 않음)', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final (app, _) = await open(tester, 'adjust.curve');
      final box = find.byKey(const ValueKey('curve.box'));
      final scroll = find
          .ancestor(of: box, matching: find.byType(Scrollable))
          .evaluate()
          .map((e) => (e as StatefulElement).state as ScrollableState)
          .where((s) => s.position.maxScrollExtent > 0);
      expect(scroll, isNotEmpty, reason: '이 시험은 감싼 스크롤이 실제로 스크롤될 때 뜻이 있다');
      final before = scroll.first.position.pixels;
      final rect = tester.getRect(box);
      // 판 윗부분(조절판 안에 보이는 곳)에서 위로 — 스크롤이 처음 자리라 위로 끌면 스크롤이 내려갈 수 있다.
      // 판이 손가락을 잡으면 스크롤은 그대로, 새 점이 밝은 쪽으로 간다.
      final start = rect.topLeft + Offset(rect.width / 2, rect.height * 0.3);
      await tester.dragFrom(start, Offset(0, -rect.height * 0.2));
      await tester.pumpAndSettle();
      final curve = ToneCurve.normalize(param(app, 'curve'))!['rgb']!;
      expect(curve.length, 3);
      expect(curve[1][1], greaterThan(200), reason: '위로 끌었으니 더 밝게');
      expect(scroll.first.position.pixels, before, reason: '판을 끄는 동안 조절판이 같이 스크롤되면 안 된다');
    });

    testWidgets('양 끝 점은 옆으로 안 움직이고 위아래로만', (tester) async {
      final (app, _) = await open(tester, 'adjust.curve');
      final rect = tester.getRect(find.byKey(const ValueKey('curve.box')));
      await tester.dragFrom(
        rect.bottomLeft + const Offset(2, -2),
        Offset(rect.width / 3, -rect.height / 4),
      );
      await tester.pumpAndSettle();
      final curve = ToneCurve.normalize(param(app, 'curve'))!['rgb']!;
      expect(curve.first[0], 0);
      expect(curve.first[1], greaterThan(40));
    });
  });

  group('색상별 조정판', () {
    testWidgets('색을 고르고 막대를 옮기면 그 띠 값만 바뀐다, 손댄 띠엔 점', (tester) async {
      final (app, _) = await open(tester, 'adjust.hsl');
      final blue = find.byKey(const ValueKey('hsl.band.blue'));
      await tester.scrollUntilVisible(
        blue,
        80,
        scrollable: find.descendant(
          of: find.byKey(const ValueKey('hsl.bands')),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(blue);
      await tester.pumpAndSettle();
      tester.widget<Slider>(find.byType(Slider).first).onChanged!(30);
      await tester.pumpAndSettle();
      expect(Hsl8.normalize(param(app, 'hsl')), {
        'blue': [30, 0, 0],
      });
      expect(find.textContaining('${en.hslBandBlue} ·'), findsOneWidget);
      expect(find.textContaining('${en.hslBandRed} ·'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('글자를 크게 하고 좁은 화면이어도 넘치지 않는다', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await open(tester, 'adjust.hsl');
      expect(tester.takeException(), isNull);
      final app2 = await open(tester, 'adjust.curve');
      expect(app2, isNotNull);
      expect(tester.takeException(), isNull);
    });
  });
}
