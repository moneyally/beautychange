import 'package:edit_core/edit_core.dart';
import 'package:test/test.dart';

void main() {
  group('곡선 값 정규화', () {
    test('숫자만 남기고 0~255 로 자르고 x 순서로, 같은 x 는 뒤 것', () {
      final n = ToneCurve.normalize({
        'rgb': [
          [300, 10],
          [0, -5],
          [128, 140.6],
          [128, 150],
          ['a', 3],
          [64],
        ],
      });
      expect(n, {
        'rgb': [
          [0, 0],
          [128, 150],
          [255, 10],
        ],
      });
    });

    test('곧은 선·점 하나뿐인 채널은 빼고, 다 빠지면 null (해시가 곡선 없는 것과 같게)', () {
      expect(
        ToneCurve.normalize({
          'rgb': [
            [0, 0],
            [255, 255],
          ],
          'r': [
            [10, 20],
          ],
        }),
        isNull,
      );
      expect(ToneCurve.normalize('x'), isNull);
    });

    test('너무 가까운 점은 버리고 점 수는 상한까지', () {
      final pts = [
        for (var x = 0; x <= 255; x += 2) [x, x],
      ];
      final n = ToneCurve.normalize({'g': pts})!['g']!;
      expect(n.length, ToneCurve.maxPoints);
      for (var k = 1; k < n.length; k++) {
        expect(n[k][0] - n[k - 1][0], greaterThanOrEqualTo(ToneCurve.minGap));
      }
    });

    test('도구 값으로 들어가면 같은 정규화를 거친다', () {
      final def = ToolRegistry.builtIn['adjust.curve']!.params.single;
      expect(def.normalize({'rgb': 'x'}), isNull);
      expect(
        def.normalize({
          'b': [
            [0, 20],
            [255, 235],
          ],
        }),
        {
          'b': [
            [0, 20],
            [255, 235],
          ],
        },
      );
    });
  });

  group('곡선 표', () {
    test('점을 정확히 지나고 끝 밖은 끝 점 높이', () {
      final t = ToneCurve.table([
        [16, 0],
        [128, 160],
        [240, 255],
      ]);
      expect(t[16], closeTo(0, 1e-9));
      expect(t[128], closeTo(160 / 255, 1e-9));
      expect(t[240], closeTo(1, 1e-9));
      expect(t[0], 0);
      expect(t[255], 1);
    });

    test('오르기만 하는 점이면 곡선도 넘치지 않고 오르기만 한다 (단조)', () {
      final t = ToneCurve.table([
        [0, 0],
        [60, 200],
        [70, 205],
        [255, 255],
      ]);
      for (var i = 1; i < 256; i++) {
        expect(t[i], greaterThanOrEqualTo(t[i - 1] - 1e-12), reason: '$i');
      }
      expect(t.reduce((a, b) => a > b ? a : b), lessThanOrEqualTo(1));
    });

    test('S 대비 곡선은 어두운 곳을 내리고 밝은 곳을 올린다', () {
      final t = ToneCurve.table([
        [0, 0],
        [64, 48],
        [192, 208],
        [255, 255],
      ]);
      expect(t[64], lessThan(64 / 255));
      expect(t[192], greaterThan(192 / 255));
    });

    test('채널 곡선 뒤에 전체 곡선 (r 만 올리면 g·b 는 전체 곡선만)', () {
      final (r, g, b) = ToneCurve.tables({
        'rgb': [
          [0, 0],
          [255, 200],
        ],
        'r': [
          [0, 50],
          [255, 255],
        ],
      })!;
      expect(
        r[0],
        closeTo(
          ToneCurve.lookup(
            ToneCurve.table([
              [0, 0],
              [255, 200],
            ]),
            50 / 255,
          ),
          1e-9,
        ),
      );
      expect(g[255], closeTo(200 / 255, 1e-9));
      expect(b[0], 0);
      expect(ToneCurve.tables({'r': 'x'}), isNull);
    });

    test('표 읽기는 칸 사이를 곧게 잇는다', () {
      final t = [for (var i = 0; i < 256; i++) i / 255.0];
      expect(ToneCurve.lookup(t, 0.5), closeTo(0.5, 1e-9));
      expect(ToneCurve.lookup(t, 2), 1);
    });
  });

  group('색상별 조정 값', () {
    test('8색 띠만, -100~100 정수, 0 인 띠는 빼고 다 0 이면 null', () {
      expect(
        Hsl8.normalize({
          'red': [10.4, -300, 0],
          'blue': [0, 0, 0],
          'pink': [5, 5, 5],
          'green': [1, 2],
        }),
        {
          'red': [10, -100, 0],
        },
      );
      expect(
        Hsl8.normalize({
          'aqua': [0, 0, 0],
        }),
        isNull,
      );
      final def = ToolRegistry.builtIn['adjust.hsl']!.params.single;
      expect(
        def.normalize({
          'orange': [0, 20, 0],
        }),
        {
          'orange': [0, 20, 0],
        },
      );
    });
  });
}
