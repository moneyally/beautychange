import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

/// 모서리가 둥근 사진 (꽉 채우고 넘치는 쪽은 가운데 기준으로 잘림).
///
/// 자르지(ClipRRect) 않고 둥근 네모를 사진으로 칠한다: 오너 갤럭시(2026-12-26)에서 홈 카메라 카드만
/// 자르기가 안 먹어 모서리가 각졌고, 둥근 네모로 칠한 회색 칸은 멀쩡했다.
class RoundedImage extends StatelessWidget {
  const new({super.key, required this.image, required this.radius});

  final ui.Image image;
  final double radius;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.infinite, painter: _RoundedImagePainter(image, radius));
}

class _RoundedImagePainter extends CustomPainter {
  const new(this.image, this.radius);

  final ui.Image image;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = math.max(size.width / image.width, size.height / image.height);
    final matrix = Matrix4.identity()
      ..translateByDouble(
        (size.width - image.width * scale) / 2,
        (size.height - image.height * scale) / 2,
        0,
        1,
      )
      ..scaleByDouble(scale, scale, 1, 1);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)),
      Paint()
        ..shader = ui.ImageShader(
          image,
          TileMode.clamp,
          TileMode.clamp,
          matrix.storage,
          filterQuality: FilterQuality.medium,
        ),
    );
  }

  @override
  bool shouldRepaint(_RoundedImagePainter old) => old.image != image || old.radius != radius;
}
