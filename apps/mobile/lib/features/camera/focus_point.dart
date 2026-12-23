import 'dart:math' as math;
import 'dart:ui';

/// 미리보기를 누른 곳 → 카메라 초점 자리 (0~1, 미리보기 그림 기준). 미리보기 밖(위아래 까만 띠)이면 null.
///
/// 미리보기는 [box] 가운데에 [aspect](가로/세로) 비율로 들어가고(AspectRatio), 돌리기를 누른 만큼
/// [turns]×90° 시계 방향으로 돌아 있다 → 누른 자리를 그 반대로 되돌려 그림 안 자리로 바꾼다.
/// (예전엔 바깥 칸 전체로 나눠 위아래 띠만큼 초점이 어긋났다.)
Offset? previewFocusPoint(Offset local, Size box, double aspect, int turns) {
  if (box.isEmpty || aspect <= 0) return null;
  final w = math.min(box.width, box.height * aspect);
  final h = w / aspect;
  var d = local - box.center(Offset.zero);
  // 시계 방향 90° 는 (x, y) → (−y, x). 되돌리기는 (x, y) → (y, −x).
  for (var i = 0; i < turns % 4; i++) {
    d = Offset(d.dy, -d.dx);
  }
  final x = d.dx / w + 0.5;
  final y = d.dy / h + 0.5;
  if (x < 0 || x > 1 || y < 0 || y > 1) return null;
  return Offset(x, y);
}
