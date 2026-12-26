import 'dart:math' as math;

import 'package:beautychange/features/camera/fx/face_fx.dart';
import 'package:beautychange/features/camera/fx/face_model.dart';
import 'package:beautychange/features/camera/fx/fx_glasses.dart';
import 'package:beautychange/features/camera/fx/mesh_face.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 안경에 비칠 빛 그림을 다 읽었나 (읽히면 안경 칸을 다시 그린다).
final _litProvider = FutureProvider<bool>((ref) async {
  await FxLight.load();
  return FxLight.image != null;
});

/// 효과 칸 그림: 진짜 얼굴 위에 그 효과를 실제로 그린다 (카메라와 같은 부품·같은 그리기 함수).
///
/// [photo] = 지금 카메라에 비친 나. 얼굴이 없으면 견본 얼굴로 보여 준다.
class FaceFxThumb extends ConsumerWidget {
  const new({required this.effect, this.photo, this.room = 1.32, super.key});

  /// 얼굴 세로의 이만큼을 보여 준다. 눈 밑 진주 같은 작은 것도 보이게 얼굴을 크게, 이마와 턱은 다 들어오게.
  final double room;

  final FaceEffectDef effect;
  final FacePhoto? photo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fx = faceFxOf(effect);
    final mine = photo;
    // 셀카를 바짝 찍고 있으면 머리 위가 그림 밖이다 → 귀·링이 잘려 안 보이니 견본 얼굴로.
    final on = mine != null && _fits(fx, mine) ? mine : ref.watch(faceModelProvider).value;
    final lit = !effect.isGlasses || (ref.watch(_litProvider).value ?? false);
    if (on == null) return const SizedBox.expand();
    return ClipRect(
      child: CustomPaint(
        painter: _ThumbPainter(fx, on, lit: lit, room: room),
        size: Size.infinite,
      ),
    );
  }
}

/// 머리 위로 나가는 효과(귀·링)가 [on] 그림 안에 다 들어오나.
bool _fits(FaceFx? fx, FacePhoto on) {
  final reach = fx?.recipe.reach ?? 0;
  if (reach <= 0) return true;
  final h = on.image.height.toDouble();
  final head = MeshFace.of(on.face, Size(on.image.width.toDouble(), h))?.head;
  if (head == null) return true;
  return math.min(head.project(-1, -reach, 0).dy, head.project(1, -reach, 0).dy) > -h * 0.02;
}

class _ThumbPainter extends CustomPainter {
  new(this.fx, this.on, {required this.lit, required this.room});

  final FaceFx? fx;
  final FacePhoto on;
  final bool lit;
  final double room;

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
    // 칸이 보여 줄 그림 조각 (그림 밖으로는 안 나간다). 귀·링처럼 머리 위로 나가는 효과는 그 끝까지 물러나서.
    var from = top + tall * (0.5 - 0.06 - room / 2);
    var side = tall * room;
    final reach = fx?.recipe.reach ?? 0;
    if (reach > 0) {
      final head = MeshFace.of(on.face, Size(w, h))?.head;
      final high = head == null
          ? from
          : math.min(head.project(-1, -reach, 0).dy, head.project(1, -reach, 0).dy) - tall * 0.05;
      if (high < from) {
        side = math.max(side, top + tall * 1.12 - high);
        from = high;
      }
    }
    side = math.min(side, math.min(w, h));
    final cx = (xs.reduce(math.min) + xs.reduce(math.max)) / 2;
    final at = Offset(
      (cx - side / 2).clamp(0, w - side) + side / 2,
      from.clamp(0, h - side) + side / 2,
    );
    final k = size.longestSide / side;
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..translate(size.width / 2 - at.dx * k, size.height / 2 - at.dy * k)
      ..drawImageRect(
        image,
        Offset.zero & Size(w, h),
        Offset.zero & Size(w, h) * k,
        Paint()..filterQuality = FilterQuality.medium,
      );
    paintFaceFx(canvas, Size(w, h) * k, [on.face], fx, t: 0.3, most: 4000);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ThumbPainter old) =>
      !identical(old.on.image, on.image) || old.fx != fx || old.lit != lit || old.room != room;
}
