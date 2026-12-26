import 'dart:ui' as ui;

import 'package:beautychange/core/widgets/rounded_image.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// 자르기 없이도 모서리가 비고, 사진은 찌그러지지 않고 가운데가 남는다.
void main() {
  testWidgets('둥근 사진: 네 모서리는 비고 가운데 기준으로 꽉 찬다', (tester) async {
    // 200×100: 왼쪽 1/4 빨강, 가운데 초록, 오른쪽 1/4 파랑.
    final rec = ui.PictureRecorder();
    final c = Canvas(rec)
      ..drawRect(const Rect.fromLTWH(0, 0, 50, 100), Paint()..color = const Color(0xFFFF0000))
      ..drawRect(const Rect.fromLTWH(50, 0, 100, 100), Paint()..color = const Color(0xFF00FF00))
      ..drawRect(const Rect.fromLTWH(150, 0, 50, 100), Paint()..color = const Color(0xFF0000FF));
    expect(c, isNotNull);
    final src = await tester.runAsync(() => rec.endRecording().toImage(200, 100));
    final key = GlobalKey();
    await tester.pumpWidget(
      Center(
        child: RepaintBoundary(
          key: key,
          child: SizedBox.square(dimension: 100, child: RoundedImage(image: src!, radius: 24)),
        ),
      ),
    );
    expect(find.byType(ClipRRect), findsNothing);
    final box = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final data = await tester.runAsync(() async {
      final shot = await box.toImage();
      return await shot.toByteData();
    });
    int at(int x, int y) => data!.getUint32((y * 100 + x) * 4);
    for (final (x, y) in [(1, 1), (98, 1), (1, 98), (98, 98)]) {
      expect(at(x, y) & 0xFF, 0, reason: '모서리 $x,$y');
    }
    // 네모 칸에 넓은 사진 → 양옆이 잘려 초록만 남는다.
    for (final (x, y) in [(50, 50), (2, 50), (97, 50)]) {
      expect(at(x, y), 0x00FF00FF, reason: '$x,$y');
    }
  });
}
