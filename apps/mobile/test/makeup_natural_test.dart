import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beautychange/features/editor/live/live_makeup.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/face_fixture.dart';

/// 화장이 사진에 얹은 스티커처럼 뜨지 않게 지키는 것 (오너 2026-12-25 '보정이 부자연스럽다').
const _n = 2000;
const _skin = Color(0xFFCDAA96);

class _Shot {
  new(this.px);

  final Uint8List px;

  int red(int x, int y) => px[(y * _n + x) * 4];
  int green(int x, int y) => px[(y * _n + x) * 4 + 1];
  double lum(int x, int y) {
    final i = (y * _n + x) * 4;
    return (px[i] + px[i + 1] + px[i + 2]) / 3;
  }
}

Future<_Shot> _draw(MakeupRecipe m, {void Function(Canvas c)? under}) async {
  final rec = ui.PictureRecorder();
  final c = Canvas(rec)..drawColor(_skin, BlendMode.src);
  under?.call(c);
  paintMakeup(
    c,
    const Size(2000, 2000),
    m,
    [testFace()],
    baseW: _n,
    baseH: _n,
    toOut: (x, y) => Offset(x * _n, y * _n),
  );
  final im = await rec.endRecording().toImage(_n, _n);
  return _Shot((await im.toByteData())!.buffer.asUint8List());
}

/// 사진과 섞는 층(saveLayer)이 몇 번인지 센다.
class _Counter implements Canvas {
  new(this._to);

  final Canvas _to;
  int layers = 0;

  @override
  void saveLayer(Rect? bounds, Paint paint) {
    layers++;
    _to.saveLayer(bounds, paint);
  }

  @override
  void save() => _to.save();
  @override
  void restore() => _to.restore();
  @override
  void clipRect(Rect rect, {ui.ClipOp clipOp = ui.ClipOp.intersect, bool doAntiAlias = true}) =>
      _to.clipRect(rect);
  @override
  void clipPath(Path path, {bool doAntiAlias = true}) => _to.clipPath(path);
  @override
  void drawPath(Path path, Paint paint) {
    // 그라데이션 + 번짐을 섞는 층 안에서 같이 쓰면 안드로이드(OpenGLES) 흉내 폰이 통째로 멈춘다.
    expect(paint.shader != null && paint.maskFilter != null, isFalse, reason: '그라데이션 + 번짐');
    _to.drawPath(path, paint);
  }

  @override
  void drawOval(Rect rect, Paint paint) => _to.drawOval(rect, paint);
  @override
  void drawCircle(Offset c, double radius, Paint paint) => _to.drawCircle(c, radius, paint);
  @override
  void drawLine(Offset p1, Offset p2, Paint paint) => _to.drawLine(p1, p2, paint);

  @override
  Object? noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  test('부위를 다 켜고 여러 명이어도 사진과 섞는 층은 다섯을 넘지 않는다 (발열·아이폰 시간 초과)', () {
    final counter = _Counter(Canvas(ui.PictureRecorder()));
    const part = MakeupPart(Color(0xFF8A4A38), 0.8);
    const all = MakeupRecipe(
      lip: part,
      lipFinish: LipFinish.glossy,
      blush: part,
      shadow: part,
      brow: part,
      lens: part,
      darkCircle: 1,
      aegyo: 1,
      contourShade: 1,
      contourHighlight: 1,
      eyeliner: MakeupStyle('wing', 1),
      lashes: MakeupStyle('volume', 1),
      glitter: GlitterLook('eyelid', Color(0xFFF2D4A8), 1, 0.5),
    );
    paintMakeup(
      counter,
      const Size(2000, 2000),
      all,
      [testFace(cx: 0.3, size: 0.5), testFace(cx: 0.7, size: 0.5), testFace(size: 0.4)],
      baseW: _n,
      baseH: _n,
      toOut: (x, y) => Offset(x * _n, y * _n),
    );
    expect(counter.layers, inInclusiveRange(3, MakeupStage.layers));
    expect(MakeupStage.layers, 5);
  });

  test('속눈썹은 빗살이 아니다: 간격이 들쭉날쭉하고 끝으로 갈수록 가늘다', () async {
    final s = await _draw(const MakeupRecipe(lashes: MakeupStyle('volume', 1)));
    final skin = await _draw(MakeupRecipe.none).then((b) => b.lum(10, 10));
    // testFace 왼눈: 가운데 (800, 900), 반지름 70×24 → 위 눈꺼풀을 따라 [k] 배 바깥 줄을 훑는다.
    List<bool> ring(double lift) => [
      for (var a = 200.0; a <= 340; a += 0.25)
        s.lum(
              (800 + 70 * math.cos(a * math.pi / 180)).round(),
              (900 - lift + 24 * math.sin(a * math.pi / 180)).round(),
            ) <
            skin - 45,
    ];
    final near = ring(5);
    int ink(List<bool> r) => r.where((v) => v).length;
    expect(ink(near), greaterThan(20), reason: '털이 있다');
    expect(ink(ring(15)), lessThan(ink(near) * 0.7), reason: '끝으로 갈수록 성기고 가늘다');
    final starts = [
      for (var i = 1; i < near.length; i++)
        if (near[i] && !near[i - 1]) i,
    ];
    final gaps = [for (var i = 1; i < starts.length; i++) (starts[i] - starts[i - 1]).toDouble()];
    expect(gaps.length, greaterThan(5));
    final mean = gaps.reduce((a, b) => a + b) / gaps.length;
    final sd = math.sqrt(
      gaps.map((g) => (g - mean) * (g - mean)).reduce((a, b) => a + b) / gaps.length,
    );
    expect(sd / mean, greaterThan(0.45), reason: '간격이 고르면 빗살처럼 보인다');
  });

  test('눈썹은 결을 살린다: 털이 살보다 더 진해지고, 앞머리는 꼬리보다 옅다', () async {
    // 눈썹 자리에 옅은 털 무늬를 깔아 둔다 (세로 줄 4px 털 · 4px 살).
    void hairs(Canvas c) {
      for (var x = 680; x < 920; x += 8) {
        c.drawRect(
          Rect.fromLTWH(x.toDouble(), 700, 4, 160),
          Paint()..color = const Color(0xFF9A7A68),
        );
      }
    }

    final plain = await _draw(MakeupRecipe.none, under: hairs);
    final done = await _draw(
      const MakeupRecipe(brow: MakeupPart(Color(0xFF4A3A32), 0.7)),
      under: hairs,
    );
    var hair = 0.0;
    var flesh = 0.0;
    var inner = 0.0;
    var outer = 0.0;
    var n = 0;
    for (var x = 680; x < 920; x++) {
      for (var y = 750; y < 800; y++) {
        final d = plain.lum(x, y) - done.lum(x, y);
        ((x - 680) % 8 < 4) ? hair += d : flesh += d;
        // 왼눈썹: 코 쪽(앞머리)이 오른쪽.
        if (x > 840 && x < 880) inner += d;
        if (x > 720 && x < 760) outer += d;
        n++;
      }
    }
    expect(hair / n, greaterThan(2), reason: '눈썹이 진해졌다');
    expect(hair, greaterThan(flesh * 1.1), reason: '살까지 똑같이 칠하면 회색 띠가 된다');
    expect(outer, greaterThan(inner * 1.3), reason: '앞머리는 옅게 시작한다');
  });

  for (final finish in [LipFinish.matte, LipFinish.glossy]) {
    test('입술은 한 색으로 채우지 않는다: 안쪽이 진하고 가장자리로 옅어진다 (${finish.name})', () async {
      final face = testFace();
      final top = face.upperLip.map((p) => p.dy).reduce(math.min) * _n;
      final low = face.mouth.map((p) => p.dy).reduce(math.max) * _n;
      final s = await _draw(
        MakeupRecipe(lip: const MakeupPart(Color(0xFFB0233F), 0.8), lipFinish: finish),
      );
      int tint(double y) => s.red(1000, y.round()) - s.green(1000, y.round());
      final base = _skin.r * 255 - _skin.g * 255;
      final center = tint((top + low) / 2) - base;
      final edge = tint(low - (low - top) * 0.1) - base;
      expect(center, greaterThan(40), reason: '색은 확실히 난다');
      expect(edge, greaterThan(5), reason: '가장자리도 물든다');
      expect(center, greaterThan(edge * 1.35));
    });
  }
}
