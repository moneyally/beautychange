import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/l10n/ai_labels.g.dart';
import 'package:beautychange/features/ai/ai_options.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_ai_api.dart';
import 'support/test_app.dart';

final AiTemplateDef _t = builtInAiTemplates.firstWhere((t) => t.id == 'id_photo_studio');
AiOptionDef _option(String id) => _t.options.firstWhere((o) => o.id == id);

void main() {
  final ko = lookupAppLocalizations(const Locale('ko'));

  test('단추가 있는 템플릿은 글 칸도 있고, 처음엔 묶음마다 첫 번째가 적혀 있다', () {
    for (final t in builtInAiTemplates.where((t) => t.options.isNotEmpty)) {
      expect(t.customPrompt, isTrue, reason: t.id);
    }
    expect(AiOptionText.initial(ko, _t.options), '네이비 정장, 흰색 배경, 단정히 정돈한 머리, 옅은 미소');
  });

  test('어떤 조합을 골라도 글자 수 안이고, 말끼리 서로 품지 않는다 (엉뚱한 단추가 켜지지 않게)', () {
    for (final l in [ko, en]) {
      for (final t in builtInAiTemplates) {
        final all = [
          for (final o in t.options)
            for (final c in o.choices) aiOptionLabel(l, c),
        ];
        for (final a in all) {
          expect(all.where((b) => b.contains(a)), [a], reason: a);
        }
        final longest = [
          for (final o in t.options)
            o.choices
                .map((c) => aiOptionLabel(l, c))
                .reduce((a, b) => a.length >= b.length ? a : b),
        ].join(', ');
        // 직접 적을 자리도 남긴다.
        expect(longest.length, lessThan(aiPromptMaxChars - 20), reason: t.id);
      }
    }
  });

  test('고른 말은 제자리에서 바뀌고, 사람이 적은 말은 그대로 남는다', () {
    const mine = '안경은 벗기고, 네이비 정장, 흰색 배경, 앞머리는 옆으로';
    final next = AiOptionText.choose(ko, _option('outfit'), 'aiOptOutfitShirt', mine);
    expect(next, '안경은 벗기고, 흰 셔츠, 흰색 배경, 앞머리는 옆으로');
    expect(AiOptionText.picked(ko, _option('hair'), mine), isNull, reason: '지운 묶음은 아무것도 안 켜진다');
    expect(
      AiOptionText.choose(ko, _option('hair'), 'aiOptHairTied', '$mine,  '),
      '$mine, 뒤로 묶은 머리',
    );
    expect(AiOptionText.choose(ko, _option('hair'), 'aiOptHairTied', ' '), '뒤로 묶은 머리');
  });

  test('글자 수를 넘기면 못 고른다 (말이 잘려 나가지 않게)', () {
    final full = '가' * (aiPromptMaxChars - 3);
    expect(AiOptionText.choose(ko, _option('hair'), 'aiOptHairTied', full), isNull);
  });

  testWidgets('화면: 단추와 글 칸이 서로 따라간다', (tester) async {
    final app = TestApp(aiApi: FakeAiApi());
    await app.pump(tester, location: Routes.aiTemplateWith(_t.id));
    bool on(String c) => tester.widget<ChoiceChip>(find.byKey(ValueKey('ai.option.$c'))).selected;
    final field = find.byKey(const ValueKey('ai.prompt'));
    String text() => tester.widget<TextField>(field).controller!.text;
    expect(find.byType(TextField), findsOneWidget);
    expect((on('aiOptOutfitNavy'), on('aiOptOutfitBlack')), (true, false));
    await tester.tap(find.byKey(const ValueKey('ai.option.aiOptOutfitBlack')));
    await tester.pumpAndSettle();
    expect(text(), startsWith('black suit, white background'));
    expect((on('aiOptOutfitNavy'), on('aiOptOutfitBlack')), (false, true));
    await tester.enterText(field, 'no glasses, white shirt');
    await tester.pumpAndSettle();
    expect((on('aiOptOutfitShirt'), on('aiOptOutfitBlack')), (true, false));
    // 다 지워도 다시 채워 넣지 않는다.
    await tester.enterText(field, '');
    await tester.pumpAndSettle();
    expect(text(), isEmpty);
  });

  testWidgets('단추가 없는 템플릿은 빈 글 칸 그대로', (tester) async {
    final app = TestApp(aiApi: FakeAiApi());
    await app.pump(tester, location: Routes.aiTemplateWith('studio_profile'));
    final field = find.byKey(const ValueKey('ai.prompt'));
    await tester.scrollUntilVisible(field, 200, scrollable: find.byType(Scrollable).first);
    expect(find.byType(ChoiceChip), findsNothing);
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);
    expect(find.text(en.aiPromptLabel), findsOneWidget);
  });
}
