import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/design/wordmark_shapes.dart';
import 'package:beautychange/core/widgets/bc_glass.dart';
import 'package:beautychange/core/widgets/bc_wordmark.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// 리디자인 공통 부품 (ADR 0074): 로고 글자·유리·먹색 고르기.
void main() {
  Widget app(
    Widget child, {
    Locale locale = const Locale('ko'),
    bool highContrast = false,
    double scale = 1,
  }) => MaterialApp(
    theme: buildTheme(Brightness.light),
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: MediaQuery(
      data: MediaQueryData(highContrast: highContrast, textScaler: TextScaler.linear(scale)),
      child: Scaffold(body: Center(child: child)),
    ),
  );

  test('로고 글자 모양은 한국어·영어 둘 다 비어 있지 않고, 글자 수만큼 옆으로 길다', () {
    final ko = wordmarkPath(wordmarkKo).getBounds();
    final en = wordmarkPath(wordmarkEn).getBounds();
    expect(ko.height, greaterThan(0));
    // 다섯 글자 · 열두 글자: 너비가 높이보다 훨씬 길다 (모양을 잘못 읽으면 한 글자 크기로 뭉친다).
    expect(ko.width / ko.height, greaterThan(3));
    expect(en.width / en.height, greaterThan(4));
  });

  for (final (locale, name) in [
    (const Locale('ko'), '뷰티체인지'),
    (const Locale('en'), 'Beautychange'),
  ]) {
    testWidgets('로고는 $locale 에서 앱 이름으로 읽히고 정한 높이로 그려진다', (tester) async {
      await tester.pumpWidget(app(const BcWordmark(height: 30), locale: locale));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel(name), findsOneWidget);
      final paint = tester.getSize(
        find.descendant(of: find.byType(BcWordmark), matching: find.byType(CustomPaint)).last,
      );
      expect(paint.height, closeTo(30, 0.5));
    });
  }

  testWidgets('글씨를 아주 크게 해도 로고는 1.3배까지만 커진다', (tester) async {
    await tester.pumpWidget(app(const BcWordmark(height: 20), scale: 2));
    await tester.pumpAndSettle();
    final h = tester
        .getSize(
          find.descendant(of: find.byType(BcWordmark), matching: find.byType(CustomPaint)).last,
        )
        .height;
    expect(h, lessThanOrEqualTo(26.01));
  });

  testWidgets('유리는 뒤를 흐리고, 고대비면 흐림 없이 불투명하게', (tester) async {
    await tester.pumpWidget(app(const BcGlass(child: SizedBox(width: 100, height: 40))));
    expect(find.byType(BackdropFilter), findsOneWidget);
    await tester.pumpWidget(
      app(const BcGlass(child: SizedBox(width: 100, height: 40)), highContrast: true),
    );
    expect(find.byType(BackdropFilter), findsNothing);
  });

  test('고른 칩·켜진 스위치·막대는 로즈가 아니라 먹색', () {
    for (final b in Brightness.values) {
      final t = buildTheme(b);
      final p = b == Brightness.dark ? BcColors.dark : BcColors.light;
      expect(t.chipTheme.selectedColor, p.textPrimary);
      expect(t.sliderTheme.activeTrackColor, p.textPrimary);
      expect(t.switchTheme.trackColor!.resolve({WidgetState.selected}), p.textPrimary);
      expect(t.snackBarTheme.backgroundColor, p.textPrimary);
      expect(p.accent, isNot(p.textPrimary));
    }
  });
}
