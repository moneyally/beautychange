import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/design/page_width.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/features/editor/editor_page.dart';
import 'package:beautychange/features/home/home_banner.dart';
import 'package:beautychange/features/home/home_page.dart';
import 'package:beautychange/features/paywall/paywall_page.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:beautychange/features/projects/projects_page.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/test_app.dart';

/// 넓은 화면 배치 (ADR 0017): 폰은 그대로, 넓으면 가운데 720 폭 + 칸 수만 늘린다.
void main() {
  const phone = Size(390, 844);
  const tablet = Size(1032, 1376);

  List<Project> projects(int n) {
    final t = DateTime(2026, 12, 21);
    return [
      for (var i = 0; i < n; i++)
        Project(
          id: 'p$i',
          sourcePath: '/fake/p$i.jpg',
          stack: EditStack.empty,
          createdAt: t,
          updatedAt: t.subtract(Duration(days: i)),
        ),
    ];
  }

  Future<TestApp> open(WidgetTester tester, Size size, String location, {int count = 0}) async {
    final app = TestApp(projects: projects(count));
    await app.pump(tester);
    await tester.binding.setSurfaceSize(size);
    app.router.go(location);
    await tester.pumpAndSettle();
    return app;
  }

  /// 같은 줄(위 좌표가 같은)에 놓인 칸 수.
  int perRow(WidgetTester tester, Finder cells) {
    final tops = [for (final e in cells.evaluate()) tester.getTopLeft(find.byWidget(e.widget)).dy];
    return tops.where((y) => (y - tops.first).abs() < 1).length;
  }

  test('칸 수: 폰에서는 최소 칸, 넓으면 칸 하나가 최대 크기를 넘지 않게', () {
    expect(gridColumns(358, maxCell: BcSize.gridThumbMax, min: 3, gap: 8), 3);
    expect(gridColumns(408, maxCell: BcSize.gridThumbMax, min: 3, gap: 8), 3);
    final wide = gridColumns(688, maxCell: BcSize.gridThumbMax, min: 3, gap: 8);
    expect((688 - 8 * (wide - 1)) / wide, lessThanOrEqualTo(BcSize.gridThumbMax));
    expect(isWideWidth(599), isFalse);
    expect(isWideWidth(600), isTrue);
  });

  testWidgets('폰에서는 화면을 꽉 채우고, 넓은 화면에서는 가운데 720 폭에 모은다', (tester) async {
    await open(tester, phone, Routes.home);
    expect(tester.getSize(find.byType(HomePage)).width, phone.width);

    await tester.binding.setSurfaceSize(tablet);
    await tester.pumpAndSettle();
    final box = tester.getRect(find.byType(HomePage));
    expect(box.width, BcSize.contentMax);
    expect(box.center.dx, closeTo(tablet.width / 2, 0.5));
  });

  testWidgets('홈의 큰 여섯은 폰이든 넓은 화면이든 한 줄이고, 넓은 화면이라고 칸이 커지지 않는다', (tester) async {
    await open(tester, phone, Routes.home);
    final tools = find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          RegExp(r'^home\.go\.(?!projects)').hasMatch((w.key! as ValueKey<String>).value),
    );
    expect(tools, findsWidgets);
    expect(perRow(tester, tools), 6);
    final phoneH = tester.getSize(tools.first).height;

    await tester.binding.setSurfaceSize(tablet);
    await tester.pumpAndSettle();
    expect(perRow(tester, tools), 6);
    expect(tester.getSize(tools.first).height, lessThanOrEqualTo(phoneH));
  });

  testWidgets('프로젝트 격자는 폰 3칸, 넓으면 칸 수가 늘고 칸은 커지지 않는다', (tester) async {
    await open(tester, phone, Routes.projects, count: 9);
    final tiles = find.byWidgetPredicate((w) => w.runtimeType.toString() == '_ProjectTile');
    expect(find.byType(ProjectsView), findsOneWidget);
    expect(perRow(tester, tiles), 3);

    await tester.binding.setSurfaceSize(tablet);
    await tester.pumpAndSettle();
    expect(perRow(tester, tiles), greaterThan(3));
    expect(tester.getSize(tiles.first).width, lessThanOrEqualTo(BcSize.gridThumbMax + 0.5));
  });

  testWidgets('편집기는 사진 칸은 꽉 채우고, 도구 줄은 넓어도 폰 폭으로 가운데', (tester) async {
    await open(tester, tablet, Routes.editorWith(project: 'p0'), count: 1);
    expect(tester.getSize(find.byType(EditorPage)).width, tablet.width);
    final picker = find.byKey(const ValueKey('picker'));
    expect(tester.getSize(picker).width, lessThanOrEqualTo(BcSize.contentMax));
    expect(tester.getRect(picker).center.dx, closeTo(tablet.width / 2, 0.5));
  });

  testWidgets('어두운 화면(결제)은 넓은 화면에서 양옆도 어두운 바탕이다', (tester) async {
    await open(tester, tablet, Routes.paywall);
    final sides = tester.widgetList<ColoredBox>(
      find.ancestor(of: find.byType(PaywallPage), matching: find.byType(ColoredBox)),
    );
    expect(sides.map((b) => b.color), contains(BcColors.dark.canvas));
  });

  testWidgets('홈 배너는 넓은 화면에서 더 납작하다', (tester) async {
    expect(HomeBannerRatio.wide, greaterThan(HomeBannerRatio.phone));
    expect(HomeBannerRatio.of(390), HomeBannerRatio.phone);
    expect(HomeBannerRatio.of(720), HomeBannerRatio.wide);
  });
}
