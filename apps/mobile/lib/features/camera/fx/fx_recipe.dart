import 'dart:math' as math;
import 'dart:ui';

import 'package:beautychange/features/camera/fx/fx_art.dart';
import 'package:beautychange/features/camera/fx/fx_atlas.dart';
import 'package:beautychange/features/camera/fx/fx_gems.dart';
import 'package:beautychange/features/camera/fx/fx_glasses.dart';
import 'package:beautychange/features/camera/fx/fx_sprinkle.dart';
import 'package:beautychange/features/camera/fx/fx_values.dart';
import 'package:beautychange/features/camera/fx/mesh_face.dart';

/// 효과 하나 = 값 묶음 (ADR 0062). 코드는 재료(뿌리기·보석·볼터치·그림·안경)만 알고 효과 이름은 모른다 —
/// 앱에 든 효과도, 나중에 사람들이 만든 효과도 같은 길로 읽는다. 모르는 재료는 건너뛴다.
class FxRecipe {
  new(Json json)
    : onlyGrains = listOf(json['layers']).every((l) => l.keys.every((k) => k == 'scatter')),
      reach = listOf(json['layers']).fold(0, (top, l) {
        final a = l['art'];
        if (a is! Json || a['on'] == 'skin') return top;
        final high = pathOf(a['path'] as String? ?? '').getBounds().top;
        return math.max(top, -high * numOf(a['size'], 1).abs() - numOf(a['y'], 0));
      }),
      skin = switch (json['skin']) {
        {'smooth': final num s} && final Json j when s > 0 => (
          s.round().clamp(0, 100),
          numOf(j['texture'], 40).round().clamp(0, 100),
        ),
        _ => null,
      },
      eyes = numOf(json['eyes'], 0).round().clamp(0, 40),
      _layers = [
        for (final l in listOf(json['layers']))
          for (final MapEntry(:key, :value) in l.entries)
            if (value is Json) ?_make(key, value),
      ];

  final List<_Layer> _layers;

  /// 이 효과가 같이 켜는 피부 매끈 (매끈 0~100, 결 0~100). 없으면 null.
  final (int, int)? skin;

  /// 이 효과가 같이 켜는 눈 크기 0~40 (편집기 '눈 크기' 막대와 같은 눈금). 0 = 안 건드린다.
  final int eyes;

  /// 뿌리기로만 된 효과인가.
  final bool onlyGrains;

  /// 머리에 붙는 그림(귀·링)이 눈높이에서 위로 가장 멀리 간 만큼 (머리 단위). 고르는 칸이 이만큼은 보이게 물러난다.
  final double reach;

  bool get isEmpty => _layers.isEmpty;

  /// [amount] 0~1 = 반짝이 양 (보석·귀·안경은 그대로), [most] = 뿌리기 한 겹에 그릴 가장 많은 수.
  void paint(Canvas canvas, MeshFace face, double t, {double amount = 1, int most = 9000}) {
    for (final l in _layers) {
      l(canvas, face, t, amount, most);
    }
  }

  static _Layer? _make(String kind, Json j) {
    switch (kind) {
      case 'scatter':
        final s = Sprinkle(j);
        final dose = numOf(j['dose'], 1).clamp(0, 2).toDouble();
        return (c, f, t, amount, most) =>
            s.paint(c, f, GrainAtlas.instance, t, amount: amount * dose, most: most);
      case 'gems':
        final g = Gems(j);
        return (c, f, t, _, _) => g.paint(c, f, t);
      case 'tint':
        final s = SkinTint(j);
        return (c, f, _, _, _) => s.paint(c, f);
      case 'art':
        final a = FaceArt(j);
        return (c, f, t, _, _) => a.paint(c, f, t);
      case 'glasses':
        final e = Eyewear(j);
        return (c, f, _, _, _) => e.paint(c, f);
    }
    return null;
  }
}

typedef _Layer = void Function(Canvas canvas, MeshFace face, double t, double amount, int most);
