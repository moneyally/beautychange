import 'dart:typed_data';

import 'package:edit_core/edit_core.dart';
import 'package:test/test.dart';

/// 자동 보정 (adjust.auto): 줄인 사진을 보고 adjust.basic 값을 만든다.
void main() {
  /// [w]×[h] 그림. 왼쪽부터 [ramp] 의 밝기 범위로 고르게 칠하고, 색은 [tint] (곱하는 비율)로.
  Uint8List photo(
    int w,
    int h, {
    (int, int) ramp = (20, 235),
    (double, double, double) tint = (1, 1, 1),
    List<(int, int, int)> extra = const [],
  }) {
    final px = Uint8List(w * h * 4);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final v = ramp.$1 + (ramp.$2 - ramp.$1) * x / (w - 1);
        final i = (y * w + x) * 4;
        px[i] = (v * tint.$1).round().clamp(0, 255);
        px[i + 1] = (v * tint.$2).round().clamp(0, 255);
        px[i + 2] = (v * tint.$3).round().clamp(0, 255);
        px[i + 3] = 255;
      }
    }
    for (final (k, (r, g, b)) in extra.indexed) {
      final i = k * 4;
      px[i] = r;
      px[i + 1] = g;
      px[i + 2] = b;
    }
    return px;
  }

  test('밝기가 고르게 퍼진 회색 사진은 거의 건드리지 않는다', () {
    final a = AutoTone.analyze(photo(64, 64), 64, 64)!;
    expect(a['exposure'], 0, reason: '이미 괜찮은 밝기는 안 건드린다');
    expect(a['contrast'], 0);
    expect(a['tint']!.abs(), lessThanOrEqualTo(1));
    expect(a['temperature'], 3, reason: '회색이면 살짝 따뜻하게 치우친 값만');
  });

  test('어두운 사진은 노출을 올리고, 화사하게 밝은 사진은 그대로, 하얗게 날아간 사진만 조금 내린다', () {
    final dark = AutoTone.analyze(photo(64, 64, ramp: (5, 90)), 64, 64)!;
    expect(dark['exposure'], greaterThan(10));
    expect(dark['exposure'], lessThanOrEqualTo(AutoTone.maxExposure));
    final airy = AutoTone.analyze(photo(64, 64, ramp: (150, 240)), 64, 64)!;
    expect(airy['exposure'], 0);
    final blown = AutoTone.analyze(photo(64, 64, ramp: (150, 255)).._clipRight(64, 16), 64, 64)!;
    expect(blown['exposure'], lessThan(0));
    expect(blown['exposure'], greaterThanOrEqualTo(-15));
  });

  test('밝기 범위가 좁은 흐린 사진은 대비를 올린다', () {
    final a = AutoTone.analyze(photo(64, 64, ramp: (90, 150)), 64, 64)!;
    expect(a['contrast'], greaterThan(10));
    expect(a['contrast'], lessThanOrEqualTo(AutoTone.maxContrast));
  });

  test('파랗게 뜬 사진은 따뜻하게, 초록이 뜬 사진은 분홍 쪽으로 되돌린다', () {
    final blue = AutoTone.analyze(photo(64, 64, tint: (0.85, 0.95, 1.1)), 64, 64)!;
    expect(blue['temperature'], greaterThan(6));
    final green = AutoTone.analyze(photo(64, 64, tint: (0.95, 1.1, 0.95)), 64, 64)!;
    expect(green['tint'], greaterThan(4), reason: '색조 + = 초록 빼기');
  });

  test('따뜻한 쪽으로 뜬 사진은 조금만 식힌다 (분위기를 지우지 않게)', () {
    final a = AutoTone.analyze(photo(64, 64, tint: (1.12, 1.0, 0.86)), 64, 64)!;
    expect(a['temperature'], greaterThanOrEqualTo(-AutoTone.maxCool + 3));
    expect(a['temperature'], lessThan(0));
  });

  test('살짝만 어두운 사진은 노출을 건드리지 않는다 (작은 차이는 그냥 둔다)', () {
    final a = AutoTone.analyze(photo(64, 64, ramp: (15, 205)), 64, 64)!;
    expect(a['exposure'], 0);
  });

  test('회색 후보가 아주 조금(5% 미만)뿐이면 그 몇 점으로 색을 정하지 않는다', () {
    const n = 64 * 64;
    final a = AutoTone.analyze(
      photo(
        64,
        64,
        tint: (1.2, 0.6, 0.25),
        extra: [for (var i = 0; i < n * 3 ~/ 100; i++) (120, 125, 150)],
      ),
      64,
      64,
    )!;
    expect(a['temperature'], 0);
    expect(a['tint'], 0);
  });

  test('회색이 거의 없는 사진(노을)은 색을 건드리지 않는다', () {
    final a = AutoTone.analyze(photo(64, 64, tint: (1.2, 0.6, 0.25)), 64, 64)!;
    expect(a['temperature'], 0);
    expect(a['tint'], 0);
  });

  test('하얗게 날아간 곳이 많으면 밝은 곳을 내리고, 까맣게 묻힌 곳이 많으면 어두운 곳을 올린다', () {
    const w = 64;
    final px = photo(w, 64);
    for (var i = 0; i < w * 64; i++) {
      final x = i % w;
      final v = x < 8 ? 0 : (x >= 56 ? 255 : px[i * 4]);
      px[i * 4] = v;
      px[i * 4 + 1] = v;
      px[i * 4 + 2] = v;
    }
    final a = AutoTone.analyze(px, w, 64)!;
    expect(a['highlights'], lessThan(0));
    expect(a['shadows'], greaterThan(0));
  });

  test('얼굴 칸을 주면 얼굴 밝기를 맞춘다', () {
    // 왼쪽 40% 는 조금 어두운 얼굴(110), 나머지는 밝은 배경(150) — 전체로 보면 내리고, 얼굴로 보면 올린다.
    const w = 64;
    final px = Uint8List(w * w * 4);
    for (var i = 0; i < w * w; i++) {
      final v = i % w < 26 ? 110 : 150;
      px.setAll(i * 4, [v, v, v, 255]);
    }
    final whole = AutoTone.analyze(px, w, w)!;
    final face = AutoTone.analyze(px, w, w, focus: (x: 0.05, y: 0.1, w: 0.3, h: 0.6))!;
    expect(whole['exposure'], 0, reason: '밝은 배경이라도 일부러 밝게 찍은 걸 수 있어 어둡게 하지 않는다');
    expect(face['exposure'], greaterThan(15), reason: '얼굴은 조금 어두우니 올린다');
  });

  test('너무 작은 그림은 분석하지 않는다', () {
    expect(AutoTone.analyze(photo(4, 4), 4, 4), isNull);
  });

  test('세기만큼 줄여서 정하는 값만 바꾸고 나머지 기본 조정 값은 그대로 둔다', () {
    final auto = {
      'exposure': 20,
      'contrast': 10,
      'highlights': 0,
      'shadows': 0,
      'temperature': 8,
      'tint': -4,
    };
    final out = AutoTone.apply({'exposure': -30, 'saturation': 12}, auto, 50);
    expect(out['exposure'], 10);
    expect(out['contrast'], 5);
    expect(out['temperature'], 4);
    expect(out['tint'], -2);
    expect(out['saturation'], 12);
  });
}

extension on Uint8List {
  /// 오른쪽 [cols] 열을 하얗게 날린다 ([w] 폭 그림).
  void _clipRight(int w, int cols) {
    final h = length ~/ 4 ~/ w;
    for (var y = 0; y < h; y++) {
      for (var x = w - cols; x < w; x++) {
        setAll((y * w + x) * 4, [255, 255, 255, 255]);
      }
    }
  }
}
