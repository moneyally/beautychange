// 미리보기를 누른 곳 → 초점 자리 (카메라 화면, previewFocusPoint).
import 'dart:ui';

import 'package:beautychange/features/camera/focus_point.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // 400×800 칸에 3:4 미리보기 = 400×533, 위아래 133 씩 띠.
  const box = Size(400, 800);
  const aspect = 3 / 4;
  const top = (800 - 400 / aspect) / 2;

  Offset? at(double x, double y, [int turns = 0]) =>
      previewFocusPoint(Offset(x, y), box, aspect, turns);

  void near(Offset? p, double x, double y) {
    expect(p, isNotNull);
    expect(p!.dx, closeTo(x, 1e-6));
    expect(p.dy, closeTo(y, 1e-6));
  }

  test('가운데는 가운데, 그림 모서리는 0·1', () {
    near(at(200, 400), 0.5, 0.5);
    near(at(0, top), 0, 0);
    near(at(400, 800 - top), 1, 1);
  });

  test('위아래 까만 띠는 초점 자리가 아니다', () {
    expect(at(200, top - 5), isNull);
    expect(at(200, 800 - top + 5), isNull);
  });

  test('한 번 돌린 미리보기: 화면 오른쪽 위 = 그림 왼쪽 위', () {
    // 3:4 그림(400×533)을 시계 방향 90° 돌리면 화면엔 533×400 으로 놓인다.
    const w = 400.0;
    const h = 400 / aspect;
    near(at(200 + h / 2, 400 - w / 2, 1), 0, 0);
    near(at(200 - h / 2, 400 + w / 2, 1), 1, 1);
    near(at(200, 400, 1), 0.5, 0.5);
  });

  test('두 번 돌리면 위아래·좌우가 바뀌고 네 번이면 그대로', () {
    near(at(100, top + 10, 2), 0.75, 1 - 10 / (400 / aspect));
    near(at(100, top + 10, 4), 0.25, 10 / (400 / aspect));
  });
}
