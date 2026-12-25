import 'dart:math' as math;

import 'package:beautychange/features/camera/face_fx/face_fx_paint.dart';
import 'package:beautychange/features/camera/face_fx/face_fx_recipes.dart';
import 'package:beautychange/features/camera/face_fx/face_model.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 효과 칸 그림: 진짜 얼굴 위에 그 효과를 실제로 그린다 (카메라와 같은 부품·같은 그리기 함수).
///
/// [photo] = 지금 카메라에 비친 나. 얼굴이 없으면 견본 얼굴로 보여 준다.
class FaceFxThumb extends ConsumerWidget {
  const new({required this.effect, this.photo, super.key});

  final FaceEffectDef effect;
  final FacePhoto? photo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = photo ?? ref.watch(faceModelProvider).value;
    if (on == null) return const SizedBox.expand();
    return ClipRect(
      child: CustomPaint(painter: _ThumbPainter(facePartsOf(effect), on), size: Size.infinite),
    );
  }
}

class _ThumbPainter extends CustomPainter {
  new(this.parts, this.on);

  final List<FacePart> parts;
  final FacePhoto on;

  /// 얼굴 세로의 이만큼을 보여 준다. 머리 위 귀·왕관과 볼이 다 들어오면서 얼굴이 가장 크게 보이는 값.
  static const _room = 1.62;

  @override
  void paint(Canvas canvas, Size size) {
    final image = on.image;
    final w = image.width.toDouble();
    final h = image.height.toDouble();
    final xs = [for (final p in on.face.oval) p.dx * w];
    final ys = [for (final p in on.face.oval) p.dy * h];
    if (xs.isEmpty) return;
    final top = ys.reduce(math.min);
    final tall = ys.reduce(math.max) - top;
    // 칸이 보여 줄 그림 조각 (그림 밖으로는 안 나간다).
    final side = math.min(tall * _room, math.min(w, h));
    final cx = (xs.reduce(math.min) + xs.reduce(math.max)) / 2;
    final from = Rect.fromLTWH(
      (cx - side / 2).clamp(0, w - side),
      (top + tall / 2 - tall * 0.13 - side / 2).clamp(0, h - side),
      side,
      side,
    );
    final k = size.longestSide / side;
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..translate(size.width / 2 - from.center.dx * k, size.height / 2 - from.center.dy * k)
      ..drawImageRect(
        image,
        Offset.zero & Size(w, h),
        Offset.zero & Size(w, h) * k,
        Paint()..filterQuality = FilterQuality.medium,
      );
    paintFaceEffect(canvas, Size(w, h) * k, [on.face], parts, t: 0.3);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ThumbPainter old) =>
      !identical(old.on.image, on.image) || !identical(old.parts, parts);
}
