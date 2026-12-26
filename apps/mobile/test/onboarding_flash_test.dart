import 'package:beautychange/core/settings/app_settings.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/test_app.dart';

/// 처음 화면에서 카메라 이름을 누르면 사진이 한 번만 바뀐다 (오너 갤럭시, 2026-12-26: 누를 때마다 두 번 깜빡임).
void main() {
  final photo = find.byKey(const ValueKey('onboarding.photo'));

  /// 지금 맨 위 사진. 필터를 입힌 그림이거나, 원본이면 'raw'.
  Object top(WidgetTester tester) {
    final box = find.descendant(
      of: find.descendant(of: photo, matching: find.byType(AnimatedSwitcher)),
      matching: find.byType(RawImage),
    );
    final last = tester.widgetList<RawImage>(box).last;
    final asset = find.ancestor(of: find.byWidget(last), matching: find.byType(Image));
    return asset.evaluate().isEmpty ? last.image! : 'raw';
  }

  Future<void> bake(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 200 && !done(); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(done(), isTrue, reason: '필터 사진이 안 나옴');
  }

  testWidgets('이름을 빨리 이어 눌러도 원본이 끼어들지 않고, 바뀌는 동안 바탕이 비치지 않는다', (tester) async {
    await TestApp(settings: const AppSettings()).pump(tester);
    await bake(tester, () => top(tester) != 'raw');

    for (final i in [5, 1, 6, 2]) {
      final before = top(tester);
      final seen = <Object>[before];
      final name = find.byKey(ValueKey('onboarding.camera.${builtInCameras[i].id}'));
      await tester.ensureVisible(name);
      await tester.pump();
      await tester.tap(name);
      await bake(tester, () {
        final now = top(tester);
        if (seen.last != now) seen.add(now);
        // 가장 아래 사진은 옅어지지 않는다.
        final fades = tester.widgetList<FadeTransition>(
          find.descendant(of: photo, matching: find.byType(FadeTransition)),
        );
        expect(fades.any((f) => f.opacity.value == 1), isTrue, reason: '바탕이 비침');
        return now != before && fades.length == 1;
      });
      expect(seen, hasLength(2), reason: '${builtInCameras[i].id}: 한 번만 바뀐다');
      expect(seen, isNot(contains('raw')));
    }
  });
}
