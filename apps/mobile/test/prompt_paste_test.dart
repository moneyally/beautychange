import 'package:beautychange/app/router.dart';
import 'package:beautychange/l10n/gen/app_localizations_en.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_ai_api.dart';
import 'support/test_app.dart';

/// 복사해 온 문장 붙여넣기 (AI 탭·말로 고치기).
void main() {
  final en = AppLocalizationsEn();
  var reads = 0;

  void clipboard(WidgetTester tester, String? text) {
    reads = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (
      call,
    ) async {
      if (call.method != 'Clipboard.getData') return null;
      reads++;
      return text == null ? null : {'text': text};
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
  }

  final paste = find.byKey(const ValueKey('ai.paste'));
  String typed(WidgetTester tester, String key) =>
      tester.widget<TextField>(find.byKey(ValueKey(key))).controller!.text;

  testWidgets('누르기 전엔 클립보드를 안 읽고, 누르면 들어가고 단추가 사라진다', (tester) async {
    clipboard(tester, '  벚꽃길에서 웃는 사진으로 바꿔 줘\n필름 느낌으로 ');
    await TestApp(aiApi: FakeAiApi()).pump(tester, location: Routes.ai);
    expect(reads, 0);
    await tester.tap(paste);
    await tester.pumpAndSettle();
    expect(reads, 1);
    expect(typed(tester, 'ai.tab.input'), '벚꽃길에서 웃는 사진으로 바꿔 줘\n필름 느낌으로');
    expect(paste, findsNothing);
    final send = tester.widget<IconButton>(find.byKey(const ValueKey('ai.tab.send')));
    expect(send.onPressed, isNotNull, reason: '붙여넣자마자 보낼 수 있다');
    await tester.enterText(find.byKey(const ValueKey('ai.tab.input')), '');
    await tester.pump();
    expect(paste, findsOneWidget);
  });

  testWidgets('복사한 글이 없으면 알리고, 너무 길면 이모지를 쪼개지 않고 자른다', (tester) async {
    clipboard(tester, null);
    await TestApp(aiApi: FakeAiApi()).pump(tester, location: Routes.ai);
    await tester.tap(paste);
    await tester.pumpAndSettle();
    expect(find.text(en.aiPasteNothingToast), findsOneWidget, reason: 'AI 탭은 사진도 붙는 칸');
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    clipboard(tester, '👩‍👩‍👧' * (aiPromptMaxChars + 5));
    await tester.tap(paste);
    await tester.pumpAndSettle();
    expect(typed(tester, 'ai.tab.input'), '👩‍👩‍👧' * aiPromptMaxChars);
    expect(find.text(en.aiPasteCutToast(aiPromptMaxChars)), findsOneWidget);
  });

  testWidgets('템플릿 화면의 말 칸에서도 되고, 말이 꼭 필요한 템플릿은 붙여넣으면 만들기를 다시 판단한다', (tester) async {
    clipboard(tester, '머리를 단발로');
    await TestApp(aiApi: FakeAiApi()).pump(tester, location: Routes.aiTemplateWith('free_edit'));
    await tester.ensureVisible(paste);
    await tester.tap(paste);
    await tester.pumpAndSettle();
    expect(typed(tester, 'ai.prompt'), '머리를 단발로');
    expect(paste, findsNothing);
  });
}
