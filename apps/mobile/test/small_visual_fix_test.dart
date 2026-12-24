import 'dart:math';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/l10n/ai_labels.g.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/features/templates/templates_page.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_ai_api.dart';
import 'support/test_app.dart';

double _contrast(Color a, Color b) {
  final (x, y) = (a.computeLuminance(), b.computeLuminance());
  return (max(x, y) + 0.05) / (min(x, y) + 0.05);
}

void main() {
  testWidgets('처음 화면의 시작 버튼은 화면 끝에 붙지 않는다', (tester) async {
    await TestApp(settings: const AppSettings()).pump(tester, location: Routes.onboarding);
    await tester.pumpAndSettle();
    final l = AppLocalizations.of(tester.element(find.byType(Scaffold).first));
    final button = find.widgetWithText(FilledButton, l.onboardingStartButton);
    final screen = tester.getRect(find.byType(Scaffold).first);
    expect(screen.bottom - tester.getRect(button).bottom, greaterThanOrEqualTo(BcSpace.lg));
  });

  testWidgets('표지 사진이 없는 AI 템플릿 칸도 이름·크레딧이 읽힌다 (대비 4.5 이상)', (tester) async {
    final t = builtInAiTemplates.firstWhere((t) => t.cover == null);
    await TestApp(aiApi: FakeAiApi()).pump(tester, location: Routes.home);
    await tester.pumpAndSettle();
    for (final mode in Brightness.values) {
      final data = buildTheme(mode);
      await tester.pumpWidget(
        MaterialApp(
          theme: data,
          locale: const Locale('ko'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Center(
            child: SizedBox(width: 160, height: 220, child: AiCoverCard(template: t)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final context = tester.element(find.byType(AiCoverCard));
      final p = BcTheme.of(context);
      final l = AppLocalizations.of(context);
      for (final text in [aiTemplateLabel(l, t.id), l.aiCreditBadge(t.credits)]) {
        final color = tester.widget<Text>(find.textContaining(text)).style!.color!;
        for (final bg in [p.accentSoft, p.surfaceRaised]) {
          expect(
            _contrast(color, Color.alphaBlend(bg, p.canvas)),
            greaterThanOrEqualTo(4.5),
            reason: '$mode $text',
          );
        }
      }
    }
  });
}
