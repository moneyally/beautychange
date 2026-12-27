import 'package:beautychange/app/router.dart';
import 'package:beautychange/app/tab_bar.dart';
import 'package:beautychange/features/templates/template_shelf.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/test_app.dart';

/// 떠 있는 탭 알약 (ADR 0074): 내용이 밑으로 지나가도 누르는 것이 알약에 가려지지 않는다.
void main() {
  /// 그 자리를 누르면 정말 그 위젯이 눌리는가 (다른 것이 위에 덮여 있지 않은가).
  bool hittable(WidgetTester tester, Finder f) {
    final target = tester.renderObject(f);
    final hit = tester.hitTestOnBinding(tester.getCenter(f));
    return hit.path.any((e) => e.target == target);
  }

  testWidgets('탭 화면에서 연 고르기 시트는 탭 알약 위에 뜬다 (맨 아래 고르기도 눌린다)', (tester) async {
    final app = TestApp();
    await app.pump(tester, location: Routes.templates);
    final f = builtInFilters[2];
    final use = find.byKey(ValueKey('templates.use.${filterKey(f.id)}'));
    await tester.scrollUntilVisible(use, 200, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(use);
    await tester.pumpAndSettle();
    await tester.tap(use);
    await tester.pumpAndSettle();
    final last = find.byKey(const ValueKey('templates.how._FilterUse.photo'));
    expect(last, findsOneWidget);
    expect(hittable(tester, last), isTrue, reason: '시트가 탭 알약 밑에 깔리면 셔터가 눌린다');
  });

  testWidgets('탭 화면 목록은 맨 끝까지 내리면 마지막 칸이 탭 알약 위로 올라온다', (tester) async {
    final app = TestApp();
    await app.pump(tester, location: Routes.templates);
    final scroll = find.byType(Scrollable).first;
    await tester.fling(scroll, const Offset(0, -20000), 8000);
    await tester.pumpAndSettle();
    final cards = find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          '${(w.key! as ValueKey<String>).value}'.startsWith('templates.card.'),
    );
    final bottom = cards
        .evaluate()
        .map((e) => tester.getRect(find.byWidget(e.widget)).bottom)
        .reduce((a, b) => a > b ? a : b);
    final bar = tester.getRect(find.byType(BcTabBar));
    // 알약은 탭 줄 안쪽 아래에 떠 있다. 마지막 칸 아래끝이 탭 줄 위쪽 흐림 띠보다 위면 다 보인다.
    expect(bottom, lessThanOrEqualTo(bar.bottom - bar.height * 0.5));
  });
}
