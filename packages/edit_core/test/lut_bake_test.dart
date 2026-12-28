import 'package:crypto/crypto.dart';
import 'package:edit_core/edit_core.dart';
import 'package:edit_core/lut.dart';
import 'package:test/test.dart';

void main() {
  group('폰에서 굽는 색표 (ADR 0078)', () {
    test('앱 안 필터마다 색표 굽는 법이 있다 (전면 전용 포함)', () {
      for (final f in builtInFilters) {
        for (final lens in CameraLens.values) {
          final lut = builtInLutName(f.lutAsset(lens));
          expect(lut, isNotNull, reason: f.id);
          expect(builtInLutRecipes[lut], isNotNull, reason: '${f.id} $lens → $lut');
        }
      }
    });

    test('구운 색표가 bc_tool 이 구워 검사한 PNG 와 바이트까지 같다', () {
      for (final MapEntry(key: lut, value: r) in builtInLutRecipes.entries) {
        expect(r.sha256, isNotNull, reason: lut);
        final png = bakeBuiltInLut(lut)!;
        expect(sha256.convert(png).toString(), r.sha256, reason: lut);
      }
    });

    test('모르는 이름은 null', () {
      expect(bakeBuiltInLut('없는_필터'), isNull);
    });

    test('앱 안 필터 자리는 lut:, 받은 필터 자리는 dl:', () {
      final f = builtInFilters.first;
      expect(f.lutAsset(CameraLens.rear), 'lut:${f.id}');
      expect(builtInLutName('dl:abc'), isNull);
      expect(downloadedLutSha('lut:abc'), isNull);
    });
  });
}
