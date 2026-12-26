// 옆으로 미는 줄의 끝: 더 있는 쪽만 흐려진다 (오너 갤럭시, 2026-12-26 — 칸이 칼로 자른 듯 잘려 보였다).
import 'package:beautychange/core/widgets/side_fade.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const key = ValueKey('shot');

  /// 왼쪽 끝·가운데·오른쪽 끝의 진하기 0~255.
  Future<List<int>> ends(WidgetTester tester) async {
    final box = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
    final data = (await tester.runAsync(() async {
      final image = await box.toImage();
      return await image.toByteData();
    }))!;
    final w = box.size.width.round();
    return [
      for (final x in [1, w ~/ 2, w - 2]) data.getUint8((20 * w + x) * 4 + 3),
    ];
  }

  Future<void> show(WidgetTester tester, double inside) => tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: RepaintBoundary(
          key: key,
          child: SizedBox(
            width: 300,
            height: 40,
            child: SideFade(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: ColoredBox(
                  color: const Color(0xFFFF0000),
                  child: SizedBox(width: inside, height: 40),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  testWidgets('다 보이면 그대로, 더 있으면 그쪽 끝만 흐려진다', (tester) async {
    await show(tester, 300);
    await tester.pump();
    expect(await ends(tester), [255, 255, 255]);

    await show(tester, 900);
    await tester.pump();
    var [left, middle, right] = await ends(tester);
    expect((left, middle), (255, 255));
    expect(right, lessThan(40), reason: '오른쪽에 더 있다');

    await tester.drag(find.byType(SingleChildScrollView), const Offset(-200, 0));
    await tester.pump();
    [left, middle, right] = await ends(tester);
    expect(left, lessThan(40), reason: '왼쪽에도 지나온 것이 있다');
    expect(middle, 255);
    expect(right, lessThan(40));

    await tester.drag(find.byType(SingleChildScrollView), const Offset(-900, 0));
    await tester.pumpAndSettle();
    [left, middle, right] = await ends(tester);
    expect(left, lessThan(40));
    expect(right, 255, reason: '끝까지 갔다');
  });
}
