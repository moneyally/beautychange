import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beautychange/features/editor/live/live_makeup.dart' show warpForward;
import 'package:beautychange/features/editor/live/push_field.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';

/// 손으로 다듬기 그물 (ADR 0041).
void main() {
  PushStroke stroke(PushMode mode, List<Offset> points, {double r = 0.1, double k = 1}) =>
      PushStroke(mode: mode, r: r, k: k, points: points);

  ui.Size sizeOf(PushField f) => ui.Size(f.width.toDouble(), f.height.toDouble());

  List<Offset> line(Offset a, Offset b, [int n = 12]) => [
    for (var i = 0; i <= n; i++) Offset.lerp(a, b, i / n)!,
  ];

  double minDet(PushField f) {
    var least = double.infinity;
    for (var y = 2.0; y < f.height - 2; y += 7) {
      for (var x = 2.0; x < f.width - 2; x += 7) {
        final u = f.source(Offset(x, y));
        final ux = f.source(Offset(x + 1, y)) - u;
        final uy = f.source(Offset(x, y + 1)) - u;
        least = math.min(least, ux.dx * uy.dy - ux.dy * uy.dx);
      }
    }
    return least;
  }

  test('밀기: 손가락 아래 내용이 손가락을 따라오고, 붓 밖은 그대로', () {
    final f = PushField(1000, 800)
      ..add(stroke(PushMode.push, line(const Offset(0.4, 0.5), const Offset(0.46, 0.5))));
    final moved = warpForward(const Offset(400, 400), [FieldWarp(f, sizeOf(f))]);
    expect(moved.dx, closeTo(460, 14), reason: '60 픽셀 민 만큼 거의 따라온다');
    expect(moved.dy, closeTo(400, 1));
    for (final p in const [
      Offset(430, 280),
      Offset(250, 400),
      Offset(600, 400),
      Offset(430, 520),
    ]) {
      expect(f.source(p), p, reason: '$p 는 붓 밖');
    }
  });

  test('세기가 약하면 덜 밀린다', () {
    double at(double k) {
      final f = PushField(1000, 1000)
        ..add(stroke(PushMode.push, line(const Offset(0.5, 0.5), const Offset(0.55, 0.5)), k: k));
      return warpForward(const Offset(500, 500), [FieldWarp(f, sizeOf(f))]).dx - 500;
    }

    expect(at(0), greaterThan(5), reason: '0 이어도 조금은 움직인다');
    expect(at(0.5), greaterThan(at(0) + 5));
    expect(at(1), greaterThan(at(0.5) + 5));
  });

  test('키우기는 가운데에서 밀어내고, 줄이기는 모은다', () {
    final dabs = List.filled(8, const Offset(0.5, 0.5));
    final big = PushField(1000, 1000)..add(stroke(PushMode.bloat, dabs));
    final small = PushField(1000, 1000)..add(stroke(PushMode.pinch, dabs));
    const p = Offset(540, 500);
    expect(warpForward(p, [FieldWarp(big, sizeOf(big))]).dx, greaterThan(544));
    expect(warpForward(p, [FieldWarp(small, sizeOf(small))]).dx, lessThan(536));
    const c = Offset(500, 500);
    expect((big.source(c) - c).distance, lessThan(0.01), reason: '가운데는 제자리');
  });

  test('되살리기: 민 자리를 문지르면 원본으로 돌아온다', () {
    final f = PushField(1000, 1000)
      ..add(stroke(PushMode.push, line(const Offset(0.5, 0.5), const Offset(0.56, 0.5))));
    const p = Offset(560, 500);
    final before = (f.source(p) - p).distance;
    f.add(stroke(PushMode.restore, List.filled(6, const Offset(0.56, 0.5)), r: 0.2));
    expect((f.source(p) - p).distance, lessThan(before * 0.25));
    f.add(stroke(PushMode.restore, [for (var i = 0; i < 60; i++) const Offset(0.56, 0.5)], r: 0.3));
    expect((f.source(p) - p).distance, lessThan(0.5));
  });

  test('같은 자리를 계속 밀고 키워도 그림이 접히지 않는다', () {
    final f = PushField(900, 1200);
    for (var i = 0; i < 12; i++) {
      final a = Offset(0.4 + 0.01 * i, 0.4 + 0.02 * (i % 3));
      f.add(stroke(PushMode.push, line(a, a + Offset(0.12, i.isEven ? 0.05 : -0.05)), r: 0.08));
    }
    f.add(stroke(PushMode.bloat, List.filled(40, const Offset(0.5, 0.45)), r: 0.12));
    expect(minDet(f), greaterThan(0));
    // 멈춘 자리도 되살리기로 풀 수 있다.
    f.add(stroke(PushMode.restore, List.filled(80, const Offset(0.5, 0.45)), r: 0.4));
    const c = Offset(450, 540);
    expect((f.source(c) - c).distance, lessThan(1));
  });

  test('그물 계산은 끄는 동안 한 프레임(16ms) 안에 끝난다', () {
    final f = PushField(1400, 1050);
    final points = line(const Offset(0.2, 0.3), const Offset(0.8, 0.7), 200);
    final w = Stopwatch()..start();
    f.add(stroke(PushMode.push, points, r: 0.16));
    // 200 점 = 끄는 동안 200 번. 한 번에 1ms 남짓이면 넉넉하다 (느린 기계에서도 떨어지지 않게 여유를 둔다).
    expect(w.elapsedMilliseconds / 200, lessThan(8));
    w.reset();
    f.mesh()!.dispose();
    expect(w.elapsedMilliseconds, lessThan(120));
  });

  test('사진 밖에서 가져오지 않는다 (가장자리를 안으로 밀어도 빈 칸이 없다)', () {
    final f = PushField(1000, 700)
      ..add(stroke(PushMode.push, line(const Offset(0.01, 0.5), const Offset(0.2, 0.5))));
    for (var y = 0.0; y <= 700; y += 25) {
      for (final x in [0.0, 5.0, 60.0, 150.0]) {
        final u = f.source(Offset(x, y));
        expect(u.dx, inInclusiveRange(0, 1000));
        expect(u.dy, inInclusiveRange(0, 700));
      }
    }
  });

  test('큰 사진(저장)과 작은 사진(미리보기)이 같은 모양이다', () {
    final s = [
      stroke(PushMode.push, line(const Offset(0.3, 0.4), const Offset(0.4, 0.45))),
      stroke(PushMode.pinch, List.filled(5, const Offset(0.6, 0.5)), k: 0.5),
    ];
    final small = PushField(600, 800);
    final big = PushField(3000, 4000);
    for (final x in s) {
      small.add(x);
      big.add(x);
    }
    for (final p in const [
      Offset(200, 330),
      Offset(240, 360),
      Offset(370, 410),
      Offset(100, 700),
    ]) {
      expect((big.source(p * 5) / 5 - small.source(p)).distance, lessThan(0.05), reason: '$p');
      expect((small.source(p * 5, w: 3000, h: 4000) - big.source(p * 5)).distance, lessThan(0.1));
    }
  });

  test('끄는 동안 새 점만 더해도, 처음부터 다시 한 것과 같다', () {
    final points = line(const Offset(0.3, 0.3), const Offset(0.5, 0.42), 20);
    final first = stroke(PushMode.bloat, List.filled(4, const Offset(0.35, 0.35)));
    final live = PushFieldCache();
    PushField? f;
    for (var n = 1; n <= points.length; n++) {
      f = live.of([first, stroke(PushMode.push, points.sublist(0, n))], 800, 600);
    }
    final whole = PushFieldCache().of([first, stroke(PushMode.push, points)], 800, 600)!;
    for (final p in const [Offset(280, 200), Offset(330, 220), Offset(390, 250)]) {
      expect((f!.source(p) - whole.source(p)).distance, lessThan(1e-3), reason: '$p');
      expect((f.source(p) - p).distance, greaterThan(1));
    }
    // 되돌리면(획이 줄면) 처음부터.
    final undone = live.of([first], 800, 600)!;
    final only = PushFieldCache().of([first], 800, 600)!;
    expect(undone.source(const Offset(390, 250)), only.source(const Offset(390, 250)));
    expect(live.of(const [], 800, 600), isNull);
  });

  test('저장 값 왕복, 틀린 값은 버린다', () {
    final s = stroke(PushMode.pinch, const [Offset(0.12345, 0.5), Offset(0.2, 1)], r: 0.08, k: 0.4);
    final back = PushStroke.parse(s.toJson())!;
    expect(back.mode, PushMode.pinch);
    expect(back.points, const [Offset(0.1235, 0.5), Offset(0.2, 1)]);
    expect((back.r, back.k), (0.08, 0.4));
    for (final bad in <Object?>[
      null,
      'x',
      {'m': 'push'},
      {
        'm': 'push',
        'r': 0.1,
        'k': 1,
        'p': ['a', 1],
      },
      {'m': 'push', 'r': 0, 'k': 1, 'p': <num>[]},
    ]) {
      expect(PushStroke.parse(bad), isNull, reason: '$bad');
    }
    final plan = RenderPlan.build(
      EditStack.empty.apply(
        EditOp(
          id: 'a',
          type: pushTool,
          params: {
            'strokes': [
              s.toJson(),
              'x',
              stroke(PushMode.push, const [Offset(0.5, 0.5)]).toJson(),
            ],
          },
          createdAt: DateTime(2026),
        ),
      ),
    );
    expect(pushStrokesOf(plan), [back], reason: '한 점짜리 밀기는 그릴 게 없다');
  });

  testWidgets('그린 그림 = 계산한 자리 (픽셀 색에 자기 좌표를 넣은 그림)', (tester) async {
    await tester.runAsync(() async {
      const n = 256;
      final px = Uint8List(n * n * 4);
      for (var y = 0; y < n; y++) {
        for (var x = 0; x < n; x++) {
          final i = (y * n + x) * 4;
          px[i] = x;
          px[i + 1] = y;
          px[i + 3] = 255;
        }
      }
      final desc = ui.ImageDescriptor.raw(
        await ui.ImmutableBuffer.fromUint8List(px),
        width: n,
        height: n,
        pixelFormat: ui.PixelFormat.rgba8888,
      );
      final src = (await (await desc.instantiateCodec()).getNextFrame()).image;
      final f = PushField(n, n)
        ..add(
          stroke(PushMode.push, line(const Offset(0.4, 0.5), const Offset(0.55, 0.42)), r: 0.18),
        )
        ..add(stroke(PushMode.bloat, List.filled(6, const Offset(0.7, 0.7)), r: 0.15));
      for (final out in [pushImageSync(src, f), await pushImage(src, f)]) {
        final got = (await out.toByteData())!.buffer.asUint8List();
        var moved = 0;
        for (var y = 3; y < n - 3; y += 4) {
          for (var x = 3; x < n - 3; x += 4) {
            final want = f.source(Offset(x + 0.5, y + 0.5));
            final i = (y * n + x) * 4;
            final at = Offset(got[i] + 0.5, got[i + 1] + 0.5);
            expect((at - want).distance, lessThan(1.6), reason: '($x, $y)');
            if ((want - Offset(x + 0.5, y + 0.5)).distance > 2) moved++;
          }
        }
        expect(moved, greaterThan(100));
      }
      expect(identical(pushImageSync(src, PushField(n, n)), src), isTrue);
    });
  });
}
