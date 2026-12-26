import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui';

import 'package:beautychange/features/camera/fx/fx_values.dart';
import 'package:beautychange/features/camera/fx/recipes.g.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/painting.dart' show HSLColor;

/// 조각에서 바꿀 수 있는 것.
enum MixTune { color, lens, amount, size }

/// 앱에 든 효과를 자리별 조각으로 나누고, 고른 조각을 다시 값 묶음 하나로 합친다 (ADR 0066).
///
/// 조각 목록을 따로 적지 않는다: 효과의 재료를 보고 스스로 나눈다 → 효과를 하나 더하면 조각도 저절로 는다.
abstract final class FxMix {
  static final _split = <String, Map<MixSlot, List<Json>>>{};

  /// [effectId] 의 재료를 자리별로.
  static Map<MixSlot, List<Json>> piecesOf(String effectId) => _split[effectId] ??= () {
    final out = <MixSlot, List<Json>>{};
    final json = faceEffectRecipes[effectId];
    if (json == null) return out;
    for (final l in listOf((jsonDecode(json) as Json)['layers'])) {
      final slot = switch (l.keys.first) {
        'glasses' => MixSlot.glasses,
        'gems' => MixSlot.gems,
        'tint' => MixSlot.blush,
        'art' => MixSlot.charm,
        // 귀·날개 모양 안에 뿌린 반짝이는 그 귀의 결이다.
        'scatter' when (l['scatter']! as Json).containsKey('path') => MixSlot.charm,
        'scatter' when (l['scatter']! as Json)['air'] == true => MixSlot.falling,
        'scatter' => MixSlot.glitter,
        _ => null,
      };
      if (slot != null) (out[slot] ??= []).add(l);
    }
    return out;
  }();

  /// 이 자리에 놓을 수 있는 조각들 (그 조각을 가진 효과 id). 같은 조각은 한 번만.
  static List<FaceEffectDef> choices(MixSlot slot) => _choices[slot] ??= () {
    final seen = <String>{};
    return [
      for (final e in builtInFaceEffects)
        if (piecesOf(e.id) case final p when p[slot] != null && _leads(slot, p))
          if (seen.add(_look(slot, p[slot]!))) e,
    ];
  }();
  static final _choices = <MixSlot, List<FaceEffectDef>>{};

  /// 혼자 골라도 티가 나는 조각인가. 귀·보석에 곁들인 몇 알짜리 반짝이나 깨알만 한 보석은 고르나 마나다.
  static bool _leads(MixSlot slot, Map<MixSlot, List<Json>> p) => switch (slot) {
    MixSlot.glitter =>
      p[MixSlot.charm] == null &&
          p[MixSlot.falling] == null &&
          p[slot]!.fold<double>(0, (n, l) => n + numOf((l['scatter']! as Json)['per'], 0)) >= 500,
    MixSlot.gems => p[slot]!.any(
      (l) => numsOf((l['gems']! as Json)['size'], const [0]).reduce(math.max) > 0.055,
    ),
    _ => true,
  };

  /// 이 자리에 어울리는 색만. 살 위의 검은 반짝이는 얼룩처럼, 회색 볼터치는 멍처럼 보인다.
  static List<String> colorsFor(MixSlot slot) => [
    for (final c in effectColors)
      if (HSLColor.fromColor(colorOf(c)) case final h
          when switch (slot) {
            MixSlot.glasses || MixSlot.gems => true,
            MixSlot.blush => h.saturation > 0.3 && h.lightness > 0.3 && h.lightness < 0.85,
            _ => h.lightness > 0.3,
          })
        c,
  ];

  /// 같은 조각인지 보는 열쇠. 볼터치는 색을 바꿀 수 있으니 자리만 본다.
  static String _look(MixSlot slot, List<Json> layers) => slot == MixSlot.blush
      ? numOf((layers.first['tint']! as Json)['y'], 0).toStringAsFixed(1)
      : jsonEncode(layers);

  /// 이 조각에서 바꿀 수 있는 것 (바꿔도 티가 안 나는 막대는 보이지 않는다).
  static Set<MixTune> tunesOf(MixSlot slot, String from) {
    final layers = piecesOf(from)[slot];
    if (layers == null) return const {};
    switch (slot) {
      case MixSlot.glasses:
        return {
          MixTune.color,
          MixTune.lens,
          // 눈썹 모양 테는 모양이 정해져 있다.
          if ((layers.first['glasses']! as Json)['kind'] != 'browline') MixTune.size,
        };
      case MixSlot.gems || MixSlot.charm:
        return const {MixTune.color, MixTune.size};
      case MixSlot.blush || MixSlot.glitter || MixSlot.falling:
        return const {MixTune.color, MixTune.amount, MixTune.size};
    }
  }

  /// 주사위: 두세 자리를 아무 조각으로. 색은 한두 가지로만 맞춘다 — 자리마다 제멋대로면 어수선하다.
  static EffectMix surprise(
    math.Random r, {
    required List<MixSlot> slots,
    required bool pro,
    EffectMix not = const EffectMix({}),
  }) {
    for (var tries = 0; ; tries++) {
      final shade = effectColors[r.nextInt(effectColors.length)];
      var mix = const EffectMix({});
      for (final s in ([...slots]..shuffle(r)).take(2 + r.nextInt(2))) {
        final list = [
          for (final e in choices(s))
            if (pro || e.tier == ToolTier.free) e,
        ];
        if (list.isEmpty) continue;
        // 짙은 빨강 반짝이가 온 얼굴에 뜨면 발진처럼 보인다 (직접 고르는 건 자유).
        final calm = s != MixSlot.glitter || HSLColor.fromColor(colorOf(shade)).lightness > 0.62;
        final fit = calm && colorsFor(s).contains(shade) && r.nextInt(3) > 0;
        mix = mix.put(s, MixPiece(list[r.nextInt(list.length)].id, color: fit ? shade : null));
      }
      if (tries > 20 || (!mix.isEmpty && mix != not)) return mix;
    }
  }

  /// [e] 를 이어 만들기 시작할 조각들로 (섞은 효과면 그 조각 그대로).
  static EffectMix of(FaceEffectDef? e) =>
      e?.mix ??
      EffectMix({
        if (e != null)
          for (final s in MixSlot.values)
            if (piecesOf(e.id)[s] != null) s: MixPiece(e.id),
      });

  /// 고른 조각 → 값 묶음. 피부·눈은 조각을 가져온 효과 중 가장 센 것, 짙은 안경이면 눈은 안 건드린다.
  static Json recipe(EffectMix mix) {
    var smooth = 0;
    var texture = 0;
    var eyes = 0;
    for (final p in mix.pieces.values) {
      if (faceEffectRecipes[p.from] case final json?) {
        final j = jsonDecode(json) as Json;
        if (j['skin'] case {'smooth': final int s, 'texture': final int t} when s > smooth) {
          smooth = s;
          texture = t;
        }
        final v = numOf(j['eyes'], 0).round();
        if (v > eyes) eyes = v;
      }
    }
    final dark = switch (mix.pieces[MixSlot.glasses]) {
      final g? => numOf((jsonDecode(faceEffectRecipes[g.from] ?? '{}') as Json)['eyes'], 0) == 0,
      null => false,
    };
    return {
      if (smooth > 0) 'skin': {'smooth': smooth, 'texture': texture},
      if (eyes > 0 && !dark) 'eyes': eyes,
      'layers': [
        for (final s in MixSlot.values)
          if (mix.pieces[s] case final p?)
            for (final l in piecesOf(p.from)[s] ?? const <Json>[])
              {
                l.keys.first: _spread(
                  _tuned(l.keys.first, l.values.first! as Json, p),
                  piecesOf(p.from)[s]!,
                  p.size,
                ),
              },
      ],
    };
  }

  /// 좌우 한 쌍(귀)은 커진 만큼 벌린다 — 안 그러면 이마 가운데서 겹친다.
  static Json _spread(Json j, List<Json> all, int size) {
    final x = numOf(j['x'], 0);
    if (size == 50 || x == 0 || j['on'] == 'skin') return j;
    final pair =
        j['mirror'] == true ||
        all.any((l) => l['art'] is Json && numOf((l['art']! as Json)['x'], 0) == -x);
    return pair ? {...j, 'x': x * (1 + (_by(size, 0.6, 1.6) - 1) * 0.6)} : j;
  }

  static double _by(int v, double least, double most) =>
      v < 50 ? least + (1 - least) * v / 50 : 1 + (most - 1) * (v - 50) / 50;

  static Json _tuned(String kind, Json j, MixPiece p) {
    if (p.asMade) return j;
    final to = p.color == null ? null : colorOf(p.color);
    final size = _by(p.size, 0.6, 1.6);
    return {
      ...j,
      ...switch (kind) {
        'scatter' => {
          if (to != null) 'cols': _shades(to, sheer: !j.containsKey('path')),
          // 알갱이 자리를 다시 뿌리지 않고 그리는 수만 바꾼다 → 막대를 끌어도 안 버벅인다.
          'dose': _by(p.amount, 0.12, 2),
          if (j.containsKey('path'))
            'scale': numOf(j['scale'], 1) * size
          else
            'size': _times(j['size'], size),
        },
        'gems' => {
          if (to != null) 'cols': [_hex(Color.lerp(to, _white, 0.25)!)],
          'size': _times(j['size'], size),
        },
        'tint' => {
          if (to != null) 'col': _hex(to),
          'alpha': (numOf(j['alpha'], 0.4) * _by(p.amount, 0.3, 1.9)).clamp(0.0, 0.95),
          'size': _times(j['size'], _by(p.size, 0.7, 1.4)),
        },
        'art' => {
          if (to != null)
            for (final k in const ['fill', 'stroke'])
              if (j[k] != null) k: _dye(j[k], to),
          'size': _times(j['size'] ?? 1, size),
        },
        'glasses' => _glasses(j, p, to),
        _ => const <String, Object?>{},
      },
    };
  }

  static Json _glasses(Json j, MixPiece p, Color? to) {
    final kind = j['kind'];
    final size = _by(p.size, 0.86, 1.18);
    final lens = p.lens == null ? null : colorOf(p.lens);
    return {
      if (to != null) ...{
        if (kind == 'acetate' || kind == 'browline') 'body': _hex(to) else 'metal': _hex(to),
        if (j['rimless'] == true) 'edge': _hex(to),
        if (kind == 'acetate') 'tort': null,
      },
      if (kind != 'browline') ...{
        'w': numOf(j['w'], 0.9) * size,
        'h': numOf(j['h'], 0.84) * size,
        // 커진 만큼 두 알을 벌려야 코 위에서 안 겹친다.
        'gap': numOf(j['gap'], 1.27) + numOf(j['w'], 0.9) * (size - 1) * 0.5,
      },
      if (lens != null) ...{
        'tint': _hex(Color.lerp(lens, _black, 0.12)!),
        'tint2': _hex(Color.lerp(lens, _white, 0.42)!),
        'tintA': numOf(j['tintA'], 0.1).clamp(0.62, 0.95),
      },
    };
  }

  static const _white = Color(0xFFFFFFFF);
  static const _black = Color(0xFF000000);

  static Object _times(Object? v, double k) => switch (v) {
    final num n => n * k,
    final List<Object?> l => [for (final n in l) numOf(n, 0) * k],
    _ => k,
  };

  static String _hex(Color c) =>
      '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

  /// 반짝이 한 줌: 고른 색, 그보다 밝은 색, 흰 빛 몇 알.
  static List<String> _shades(Color c, {required bool sheer}) => [
    _hex(c),
    _hex(Color.lerp(c, _white, 0.45)!),
    if (sheer) 'FFFFFF' else _hex(Color.lerp(c, _white, 0.2)!),
  ];

  /// 그림의 밝고 어두운 결은 남기고 색만 [to] 로. 흰 반사는 희게 둔다.
  static Object? _dye(Object? v, Color to) => switch (v) {
    final String s => () {
      final old = colorOf(s);
      final a = HSLColor.fromColor(old);
      if (a.lightness > 0.93) return s;
      final b = HSLColor.fromColor(to);
      final c = HSLColor.fromAHSL(
        1,
        b.hue,
        b.saturation,
        (a.lightness * 0.45 + b.lightness * 0.55).clamp(0.0, 1.0),
      ).toColor();
      final alpha = (old.a * 255).round().toRadixString(16).padLeft(2, '0');
      return '#$alpha${_hex(c).substring(1)}'.toUpperCase();
    }(),
    final List<Object?> l => [for (final x in l) _dye(x, to)],
    final Json m => {for (final MapEntry(:key, :value) in m.entries) key: _dye(value, to)},
    _ => v,
  };
}
