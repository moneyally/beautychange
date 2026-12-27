import 'dart:io';

import 'package:beautychange/core/widgets/bc_app_mark.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// 앱 안 아이콘 모양은 앱 아이콘을 만드는 design/brand/make_icons.py 와 같은 값이어야 한다.
void main() {
  test('손거울 모양 값이 앱 아이콘 만드는 파일과 같다', () {
    final src = File('../../design/brand/make_icons.py').readAsStringSync();
    List<double> nums(String name) {
      final line = RegExp('^$name\\s*=\\s*(.+)\$', multiLine: true).firstMatch(src)!.group(1)!;
      return [
        for (final m in RegExp(r'\d+').allMatches(line.split('#').first)) double.parse(m[0]!),
      ];
    }

    expect(nums('RING_C'), [AppMarkShape.ringC.dx, AppMarkShape.ringC.dy]);
    expect(nums('RING_OUT'), [AppMarkShape.ringOut]);
    expect(nums('RING_IN'), [AppMarkShape.ringIn]);
    expect(nums('SHINE_C, SHINE_R'), [
      AppMarkShape.shineC.dx,
      AppMarkShape.shineC.dy,
      AppMarkShape.shineR,
    ]);
    expect(nums('DOT_C, DOT_R'), [AppMarkShape.dotC.dx, AppMarkShape.dotC.dy, AppMarkShape.dotR]);
    const n = AppMarkShape.neck;
    expect(nums('NECK'), [n.left, n.top, n.right, n.bottom]);
    const b = AppMarkShape.base;
    expect(nums('BASE'), [b.left, b.top, b.right, b.bottom]);
  });

  testWidgets('고리 안은 비고 고리·빛 반사는 칠해진다', (tester) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: RepaintBoundary(
            key: ValueKey('m'),
            child: ColoredBox(
              color: Color(0xFFFFFFFF),
              child: BcAppMark(size: 128, color: Color(0xFFD63A62)),
            ),
          ),
        ),
      ),
    );
    final image = await tester.runAsync(() async {
      final ro = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('m')));
      final img = await ro.toImage();
      return await img.toByteData();
    });
    int red(Offset at1024) {
      final x = (at1024.dx / 1024 * 128).round();
      final y = (at1024.dy / 1024 * 128).round();
      return image!.getUint8((y * 128 + x) * 4 + 1); // 초록 값: 로즈면 작고 흰색이면 255
    }

    expect(red(const Offset(512, 462 - 206)), lessThan(120), reason: '고리');
    expect(red(const Offset(600, 540)), greaterThan(230), reason: '고리 안은 빈다');
    expect(red(AppMarkShape.shineC), lessThan(120), reason: '큰 빛 반사');
    expect(red(const Offset(512, 757)), lessThan(120), reason: '받침');
  });
}
