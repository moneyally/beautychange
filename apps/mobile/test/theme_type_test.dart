import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// 글자 토큰 → 테마 (RETOUCH_MAKEUP_PLAN 글꼴 항목): 큰 제목만 자간을 살짝 좁히고 본문은 글꼴 기본 그대로.
void main() {
  for (final b in Brightness.values) {
    test('$b: 큰 제목·제목·소제목은 좁게, 본문·버튼·라벨은 자간 없이', () {
      final t = buildTheme(b).textTheme;
      expect(t.headlineMedium!.letterSpacing, BcType.display.tracking);
      expect(t.titleLarge!.letterSpacing, BcType.title.tracking);
      expect(t.titleMedium!.letterSpacing, BcType.headline.tracking);
      expect(BcType.display.tracking, lessThan(0));
      // 큰 글자일수록 더 좁힌다 (같은 비율이면 작은 제목이 빽빽해 보인다).
      expect(BcType.display.tracking, lessThan(BcType.headline.tracking));
      for (final s in [t.bodyLarge, t.bodyMedium, t.labelLarge, t.labelMedium, t.bodySmall]) {
        expect(s!.letterSpacing, isNull, reason: '본문은 글꼴 기본 자간');
      }
    });
  }
}
