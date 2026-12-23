import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/l10n/labels.g.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/test_app.dart';

/// 필름 효과 (effect.film): 빛 번짐·빛 샘·먼지 조절판.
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

  test('필름 효과가 편집기 도구 목록에 들어간다', () {
    final film = ToolRegistry.builtIn['effect.film']!;
    expect(editorSupports(film), isTrue);
    expect(liveSupportsTool(film), isTrue, reason: '네이티브 엔진 없는 빌드에서도 그린다');
    for (final id in ['effect.bloom', 'effect.flash']) {
      final t = ToolRegistry.builtIn[id]!;
      expect(editorSupports(t) && liveSupportsTool(t), isTrue, reason: id);
    }
  });

  testWidgets('필름 효과 판에서 빛 샘 모양을 고르고 먼지 막대를 움직인다', (tester) async {
    final app = TestApp(projects: [project]);
    await app.pump(tester, location: Routes.editorWith(project: 'p1'));
    final c = app.container.read(editorControllerProvider(args).notifier);
    expect(c.toolsIn(ToolCategory.filter).map((x) => x.id), contains('effect.film'));
    c.openTool(ToolRegistry.builtIn['effect.film']!);
    await tester.pumpAndSettle();

    for (final v in ['none', 'warm', 'rose', 'gold', 'dawn']) {
      expect(find.text(paramValueLabel(en, v)), findsOneWidget, reason: v);
    }
    await tester.tap(find.widgetWithText(ChoiceChip, paramValueLabel(en, 'rose')));
    await tester.pumpAndSettle();
    Map<String, Object?> params() =>
        app.container.read(editorControllerProvider(args)).draft!.params;
    expect(params()['leak'], 'rose');

    // 막대 값 둘(빛 번짐·먼지)은 아이콘 줄 + 막대 하나.
    expect(find.byKey(const ValueKey('deck.item.halation')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('deck.item.dust')));
    await tester.pumpAndSettle();
    await tester.drag(find.byKey(const ValueKey('deck.slider')), const Offset(120, 0));
    await tester.pumpAndSettle();
    expect(params()['halation'], anyOf(isNull, 0));
    expect(params()['dust']! as int, greaterThan(0));
  });
}
