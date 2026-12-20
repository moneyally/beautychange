import 'package:beautychange/core/widgets/bc_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('본문이 긴 시트도 작은 화면에서 넘치지 않고 버튼이 바로 보인다', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => showBcSheet(
                  context,
                  title: 'T',
                  body: List.filled(14, 'line').join('\n'),
                  primary: 'OK',
                  secondary: 'NO',
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('OK').hitTestable(), findsOneWidget);
    expect(find.text('NO').hitTestable(), findsOneWidget);
  });

  testWidgets('본문이 화면보다 길면 넘치지 않고 스크롤로 버튼까지 간다', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => showBcSheet(
                  context,
                  body: List.filled(60, 'line').join('\n'),
                  primary: 'OK',
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(find.text('OK'), 200);
    expect(find.text('OK').hitTestable(), findsOneWidget);
  });
}
