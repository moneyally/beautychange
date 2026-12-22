import 'package:beautychange/app/router.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/test_app.dart';

/// 작업 카드의 … 버튼: 길게 누르기를 몰라도 복제·이름·삭제 메뉴를 연다.
void main() {
  final t = DateTime(2026, 12, 21);
  final project = Project(
    id: 'p1',
    sourcePath: '/fake/p1.jpg',
    stack: EditStack.empty,
    createdAt: t,
    updatedAt: t,
  );

  testWidgets('… 버튼을 누르면 메뉴가 뜨고, 복제하면 작업이 하나 늘어난다', (tester) async {
    final app = TestApp(projects: [project]);
    await app.pump(tester, location: Routes.projects);
    final l = AppLocalizations.of(tester.element(find.byType(Scaffold).first));
    final more = find.byKey(const ValueKey('projects.more.p1'));
    expect(more, findsOneWidget);
    expect(tester.getSize(more).shortestSide, greaterThanOrEqualTo(48));
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(find.text(l.projectsDuplicate), findsOneWidget);
    expect(find.text(l.projectsDelete), findsOneWidget);
    await tester.tap(find.text(l.projectsDuplicate));
    await tester.pumpAndSettle();
    expect((await app.repo.list()).length, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('글자를 아주 크게 해도 … 버튼과 이름 줄이 넘치지 않는다', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final app = TestApp(projects: [project.copyWith(name: '아주 긴 이름을 붙인 작업 하나 둘 셋 넷 다섯')]);
    await app.pump(tester, location: Routes.projects);
    expect(find.byKey(const ValueKey('projects.more.p1')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('지우면 휴지통 아이콘이 생기고, 휴지통에서 되살리면 목록으로 돌아온다', (tester) async {
    final app = TestApp(projects: [project]);
    await app.pump(tester, location: Routes.projects);
    final l = AppLocalizations.of(tester.element(find.byType(Scaffold).first));
    expect(find.byKey(const ValueKey('works.trash')), findsNothing, reason: '빈 휴지통으로 가는 버튼 금지');

    await tester.tap(find.byKey(const ValueKey('projects.more.p1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.projectsDelete));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, l.projectsDelete));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('projects.more.p1')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('works.trash')));
    await tester.pumpAndSettle();
    expect(find.text(l.projectsTrashPurgeIn(30)), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('trash.restore.p1')));
    await tester.pumpAndSettle();
    expect(find.text(l.projectsRestoredToast), findsOneWidget);
    expect(find.text(l.projectsTrashEmpty), findsOneWidget);
    expect((await app.repo.list()).map((p) => p.id), ['p1']);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('projects.more.p1')), findsOneWidget);
    expect(find.byKey(const ValueKey('works.trash')), findsNothing);
  });
}
