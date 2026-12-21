import 'package:edit_core/edit_core.dart';
import 'package:test/test.dart';

/// 픽셀 기준 가로/세로.
double _pixelRatio(CropRect r, double w, double h) => r.w * w / (r.h * h);

void main() {
  group('자르기 비율', () {
    test('rW_H 이름은 가로/세로 비율이고 자유는 비율이 없다', () {
      expect(cropAspectRatio('free'), isNull);
      expect(cropAspectRatio(null), isNull);
      expect(cropAspectRatio('r1_1'), 1);
      expect(cropAspectRatio('r4_5'), closeTo(0.8, 1e-9));
      expect(cropAspectRatio('r9_16'), closeTo(9 / 16, 1e-9));
      expect(cropAspectRatio('r16_9'), closeTo(16 / 9, 1e-9));
    });

    test('증명사진은 여권·주민등록증 규격 3.5×4.5cm 와 같은 7:9 다', () {
      expect(cropAspectRatio('id_photo'), closeTo(3.5 / 4.5, 1e-9));
    });

    test('도구 정의의 모든 비율 선택지가 계산된다', () {
      final aspect = ToolRegistry.builtIn['edit.crop']!.params.firstWhere(
        (p) => p.name == 'aspect',
      );
      for (final v in aspect.values) {
        if (v == 'free') continue;
        expect(cropAspectRatio(v), isNotNull, reason: v);
      }
    });
  });

  group('자를 영역 값 정리', () {
    final rect = ToolRegistry.builtIn['edit.crop']!.params.firstWhere((p) => p.name == 'rect');

    test('범위를 벗어난 영역은 그림 안으로 들어온다', () {
      final v = rect.normalize({'x': -0.2, 'y': 0.9, 'w': 0.5, 'h': 0.5})! as Map;
      expect(v['x'], 0);
      expect(v['y'], 0.5);
      expect(v['w'], 0.5);
      expect(v['h'], 0.5);
    });

    test('너무 작은 영역은 최소 크기로 키운다', () {
      final v = rect.normalize({'x': 0.5, 'y': 0.5, 'w': 0.001, 'h': 0})! as Map;
      expect(v['w'], minCropSide);
      expect(v['h'], minCropSide);
    });

    test('소수 넷째 자리로 맞춰 같은 영역은 같은 해시가 된다', () {
      final v = rect.normalize({'x': 0.123456, 'y': 0, 'w': 0.5, 'h': 1})! as Map;
      expect(v['x'], 0.1235);
    });

    test('영역 모양이 아니면 값을 버린다', () {
      expect(rect.normalize('x'), isNull);
      expect(rect.normalize({'x': 0}), isNull);
    });
  });

  group('잘 칸 정하기', () {
    test('영역도 비율도 없으면 그림 전체', () {
      expect(resolveCrop(width: 400, height: 300), CropRect.full);
    });

    test('비율만 있으면 가운데에서 가장 크게', () {
      final r = resolveCrop(aspect: 'r1_1', width: 400, height: 300);
      expect(_pixelRatio(r, 400, 300), closeTo(1, 1e-9));
      expect(r.h, 1);
      expect(r.x, closeTo(0.125, 1e-9));
    });

    test('세로 비율은 가로 그림에서 높이를 꽉 채운다', () {
      final r = resolveCrop(aspect: 'r9_16', width: 1600, height: 900);
      expect(_pixelRatio(r, 1600, 900), closeTo(9 / 16, 1e-9));
      expect(r.h, 1);
      expect(r.x + r.w / 2, closeTo(0.5, 1e-9));
    });

    test('비율이 정해진 영역은 그 비율에 맞게 가운데를 지키며 줄인다', () {
      // 돌려서 가로세로가 바뀐 뒤에도 4:5 가 4:5 로 남는다.
      final r = resolveCrop(
        rect: {'x': 0.1, 'y': 0.1, 'w': 0.8, 'h': 0.8},
        aspect: 'r4_5',
        width: 300,
        height: 400,
      );
      expect(_pixelRatio(r, 300, 400), closeTo(0.8, 1e-9));
      expect(r.x + r.w / 2, closeTo(0.5, 1e-9));
      expect(r.y + r.h / 2, closeTo(0.5, 1e-9));
      expect(r.w <= 0.8 + 1e-9 && r.h <= 0.8 + 1e-9, isTrue);
    });

    test('자유 비율이면 영역을 그대로 쓴다', () {
      final r = resolveCrop(
        rect: {'x': 0.2, 'y': 0.1, 'w': 0.3, 'h': 0.6},
        width: 100,
        height: 100,
      );
      expect(r, const CropRect(0.2, 0.1, 0.3, 0.6));
    });

    test('잘린 결과 크기는 픽셀로 반올림하고 1 보다 작아지지 않는다', () {
      const r = CropRect(0, 0, 0.5, 0.25);
      expect(r.pixelSize(401, 300), (w: 201, h: 75));
      expect(const CropRect(0, 0, 0.05, 0.05).pixelSize(4, 4), (w: 1, h: 1));
    });
  });

  test('자르기 단계는 돌리기 다음이다 (영역은 돌린 그림 기준)', () {
    final reg = ToolRegistry.builtIn;
    expect(reg['edit.crop']!.stage.index, greaterThan(reg['edit.rotate']!.stage.index));
  });
}
