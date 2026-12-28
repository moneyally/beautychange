import 'dart:typed_data';

import 'package:edit_core/edit_core.dart';
import 'package:test/test.dart';

/// 사진 보고 제안 (EDIT_PLUS_PLAN.md 3장): 밝기 숫자와 칩 고르기.
void main() {
  /// [w]×[h] 그림: 왼쪽부터 [ramp] 밝기, [face] 칸(0~1)은 [faceGray] 로.
  Uint8List photo({
    int w = 40,
    int h = 40,
    (int, int) ramp = (20, 235),
    ({double x, double y, double w, double h})? face,
    int faceGray = 128,
  }) {
    final px = Uint8List(w * h * 4);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final inFace =
            face != null &&
            x >= face.x * w &&
            x < (face.x + face.w) * w &&
            y >= face.y * h &&
            y < (face.y + face.h) * h;
        final v = inFace ? faceGray : (ramp.$1 + (ramp.$2 - ramp.$1) * x / (w - 1)).round();
        final i = (y * w + x) * 4;
        px[i] = v;
        px[i + 1] = v;
        px[i + 2] = v;
        px[i + 3] = 255;
      }
    }
    return px;
  }

  const box = (x: 0.25, y: 0.25, w: 0.5, h: 0.5);
  const limits = (tiltDeg: 1.0, backlightGap: 0.3, darkExposure: 12, hazeMid: 0.3, hazeSpread: 0.6);

  group('밝기 숫자', () {
    test('얼굴 칸과 그 밖의 밝은 쪽(바탕)을 따로 잰다', () {
      final look = PhotoLook.of(photo(face: box, faceGray: 40), 40, 40, focus: box)!;
      expect(look.face, closeTo(40 / 255, 0.01));
      expect(look.backdrop, greaterThan(0.6), reason: '얼굴 밖 밝은 쪽 75%');
    });

    test('얼굴이 없으면 사진 전체가 바탕이고 얼굴 값은 없다', () {
      final look = PhotoLook.of(photo(), 40, 40)!;
      expect(look.face, isNull);
      expect(look.backdrop, isNull);
      expect(look.scene, closeTo(128 / 255, 0.03));
    });

    test('검정이 뜬 사진은 어두운 끝이 크고 차이가 작다', () {
      final flat = PhotoLook.of(photo(ramp: (70, 180)), 40, 40)!;
      final full = PhotoLook.of(photo(), 40, 40)!;
      expect(flat.black, greaterThan(full.black + 0.15));
      expect(flat.spread, lessThan(full.spread - 0.3));
    });

    test('너무 작은 그림은 안 잰다', () {
      expect(PhotoLook.of(Uint8List(4 * 4 * 4), 4, 4), isNull);
    });
  });

  group('칩 고르기', () {
    final plain = PhotoLook.of(photo(), 40, 40)!;

    test('기울면 수평 맞추기, 조금 기운 건 안 띄운다', () {
      expect(pickSuggestions(limits: limits, tilt: 2.5, look: plain), [Suggestion.level]);
      expect(pickSuggestions(limits: limits, tilt: -1.2, look: plain), [Suggestion.level]);
      expect(pickSuggestions(limits: limits, tilt: 0.6, look: plain), isEmpty);
    });

    test('얼굴이 바탕보다 많이 어두우면 얼굴 밝게만 — 전체 밝게는 안 띄운다', () {
      final backlit = PhotoLook.of(photo(face: box, faceGray: 50), 40, 40, focus: box)!;
      expect(pickSuggestions(limits: limits, look: backlit, exposure: 25, hasFace: true), [
        Suggestion.faceLight,
        Suggestion.beautyAuto,
      ]);
      // 얼굴 값이 있어도 얼굴 칩은 얼굴을 찾은 사진에서만.
      expect(pickSuggestions(limits: limits, look: backlit), isEmpty);
    });

    test('어두운 사진은 밝게, 괜찮은 사진은 안 띄운다', () {
      expect(pickSuggestions(limits: limits, look: plain, exposure: 18), [Suggestion.brighten]);
      expect(pickSuggestions(limits: limits, look: plain, exposure: 8), isEmpty);
    });

    test('대비가 낮고 어둡지 않으면 안개 걷기 (앞이 까만 먼 안개도), 어두운 사진은 아니다', () {
      final flat = PhotoLook.of(photo(ramp: (70, 180)), 40, 40)!;
      expect(pickSuggestions(limits: limits, look: flat), [Suggestion.dehaze]);
      // 먼 산 안개(앞 나무가 까맣다, 실제 사진 숫자): 검정 끝은 낮아도 대비가 낮다.
      const mist = PhotoLook(scene: 0.41, black: 0.04, white: 0.62);
      expect(pickSuggestions(limits: limits, look: mist), [Suggestion.dehaze]);
      final dark = PhotoLook.of(photo(ramp: (10, 120)), 40, 40)!;
      expect(
        pickSuggestions(limits: limits, look: dark),
        isEmpty,
        reason: '어두운 사진은 안개가 아니다',
      );
    });

    test('위에서부터 셋까지, 얼굴이 있으면 남는 자리에 원탭 보정', () {
      final flat = PhotoLook.of(photo(ramp: (70, 180)), 40, 40)!;
      expect(pickSuggestions(limits: limits, tilt: 3, look: flat, exposure: 20, hasFace: true), [
        Suggestion.level,
        Suggestion.brighten,
        Suggestion.dehaze,
      ]);
      expect(pickSuggestions(limits: limits, look: plain, hasFace: true), [Suggestion.beautyAuto]);
    });
  });
}
