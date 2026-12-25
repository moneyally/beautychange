import 'package:edit_core/edit_core.dart';
import 'package:test/test.dart';

void main() {
  const page = CollageBox(0, 0, 1080, 1350);

  group('틀', () {
    test('적힌 장수와 실제 칸 수가 같고, 칸끼리 겹치지 않고 종이를 꽉 채운다', () {
      for (final l in builtInCollages) {
        final node = l.node;
        expect(node.cells, l.photos, reason: l.id);
        final boxes = node.place(page, 0);
        expect(boxes.length, l.photos, reason: l.id);
        final area = boxes.fold<double>(0, (s, b) => s + b.width * b.height);
        expect(area, closeTo(page.width * page.height, 1), reason: l.id);
        for (final (i, a) in boxes.indexed) {
          // 얼굴이 들어갈 만한 크기.
          expect(a.width, greaterThan(200), reason: '${l.id} $i');
          for (final b in boxes.skip(i + 1)) {
            final over =
                a.left < b.right - 0.01 &&
                b.left < a.right - 0.01 &&
                a.top < b.bottom - 0.01 &&
                b.top < a.bottom - 0.01;
            expect(over, isFalse, reason: '${l.id}: $a $b');
          }
        }
      }
    });

    test('간격은 칸 사이에만 들어간다', () {
      final b = CollageNode.parse('h(o,v(o,o))').place(page, 20);
      expect(b[1].left - b[0].right, closeTo(20, 1e-9));
      expect(b[2].top - b[1].bottom, closeTo(20, 1e-9));
      expect(b[0].left, 0);
      expect(b[1].right, closeTo(1080, 1e-9));
    });

    test('틀린 글은 읽지 않는다', () {
      for (final bad in ['', 'h(o)', 'h(o,o', 'x(o,o)', 'h(o,,o)', 'h(o,o))', '0o', 'h(0o,o)']) {
        expect(() => CollageNode.parse(bad), throwsFormatException, reason: bad);
      }
    });

    test('모든 장수에 고를 틀이 있고 네컷 틀은 종이 비율을 스스로 정한다', () {
      for (var n = 2; n <= collageMaxPhotos; n++) {
        expect(builtInCollages.any((l) => l.photos == n && l.strip == null), isTrue);
      }
      final strip = builtInCollages.firstWhere((l) => l.id == 'strip_four');
      final c = Collage.start(strip, photos: const [], aspect: 1, paper: '#FFFFFF');
      expect(c.paperAspect, closeTo(1 / 3, 1e-6));
      final foot = c.footerBox(600, 1800)!;
      expect(c.boxes(600, 1800).last.bottom, lessThanOrEqualTo(foot.top + 0.01));
    });
  });

  group('금 끌기', () {
    final node = CollageNode.parse('h(2o,v(o,o))');

    test('끈 만큼 칸이 커지고 옆 칸이 그만큼 줄어든다', () {
      final d = node.dividers(page, 0);
      expect(d.length, 2);
      expect(d[0].sideBySide, isTrue);
      expect(d[0].x, closeTo(720, 1e-6));
      expect(d[1].path, [1]);
      final moved = node.moved(d[0].path, d[0].index, 108 / d[0].span).place(page, 0);
      expect(moved[0].width, closeTo(828, 1e-6));
      expect(moved[1].left, closeTo(828, 1e-6));
      final inner = node.moved(d[1].path, d[1].index, -135 / d[1].span).place(page, 0);
      expect(inner[1].height, closeTo(675 - 135, 1e-6));
      expect(inner[0].width, closeTo(720, 1e-6), reason: '다른 칸은 그대로');
    });

    test('아무리 끌어도 칸이 사라지지 않는다', () {
      for (final by in [-5.0, 5.0, double.nan, double.infinity]) {
        for (final b in node.moved(const [], 0, by).place(page, 0)) {
          expect(b.width, greaterThanOrEqualTo(1080 * minCollageShare - 1e-6));
        }
      }
      expect(node.moved(const [9], 0, 0.1), node);
      expect(node.moved(const [], 7, 0.1), node);
    });
  });

  group('사진 자리', () {
    test('어떻게 밀고 벌리고 돌려도 칸에 빈 데가 없다', () {
      for (final aspect in [0.5, 0.75, 1.0, 1.9]) {
        for (final turns in [0, 1, 2, 3]) {
          var p = CollagePhoto(path: 'a', turns: turns);
          for (final (dx, dy, s) in [
            (900.0, -40.0, 1.3),
            (-3000.0, 800.0, 0.2),
            (7.0, 9000.0, 9.0),
          ]) {
            p = p.dragged(cellW: 300, cellH: 500, aspect: aspect, dx: dx, dy: dy, scale: s);
            final b = p.within(300, 500, aspect);
            expect(b.left, lessThanOrEqualTo(1e-6));
            expect(b.top, lessThanOrEqualTo(1e-6));
            expect(b.right, greaterThanOrEqualTo(300 - 1e-6));
            expect(b.bottom, greaterThanOrEqualTo(500 - 1e-6));
            expect(p.zoom, inInclusiveRange(1, CollagePhoto.maxZoom));
          }
        }
      }
    });

    test('손가락으로 민 만큼 그대로 따라오고, 벌리면 손가락 가운데가 제자리에 남는다', () {
      const p = CollagePhoto(path: 'a', zoom: 2);
      final a = p.within(400, 400, 1);
      final b = p.dragged(cellW: 400, cellH: 400, aspect: 1, dx: 30, dy: -12).within(400, 400, 1);
      expect(b.left - a.left, closeTo(30, 1e-6));
      expect(b.top - a.top, closeTo(-12, 1e-6));
      final z = p
          .dragged(cellW: 400, cellH: 400, aspect: 1, scale: 1.5, fx: 100, fy: 250)
          .within(400, 400, 1);
      expect((100 - z.left) / z.width, closeTo((100 - a.left) / a.width, 1e-6));
      expect((250 - z.top) / z.height, closeTo((250 - a.top) / a.height, 1e-6));
    });

    test('얼굴 자리(cx·cy)는 칸 모양이 바뀌어도 가운데에 온다', () {
      const p = CollagePhoto(path: 'a', cy: 0.3);
      for (final (w, h) in [(400.0, 200.0), (300.0, 100.0)]) {
        final b = p.within(w, h, 0.5);
        expect(b.top + b.height * 0.3, closeTo(h / 2, 1e-6));
      }
    });

    test('돌리기 네 번·뒤집기 두 번이면 처음 그대로, 뒤집힌 사진도 보이는 대로 시계 방향', () {
      const p = CollagePhoto(path: 'a', cx: 0.2, cy: 0.4);
      expect(p.turned().turned().turned().turned().turns, 0);
      expect(p.turned().cx, closeTo(0.6, 1e-9));
      expect(p.turned().cy, closeTo(0.2, 1e-9));
      expect(p.flipped().flipped().flip, isFalse);
      expect(p.flipped().flipped().cx, closeTo(0.2, 1e-9));
      // 뒤집힌 뒤 90° = (90° 돌린 걸 뒤집은 것)이 아니라 270° 돌린 걸 뒤집은 것.
      expect(p.flipped().turned().turns, 3);
    });
  });

  group('한 장', () {
    CollageLayout by(String id) => builtInCollages.firstWhere((l) => l.id == id);
    List<CollagePhoto> some(int n) => [for (var i = 0; i < n; i++) CollagePhoto(path: 'p$i')];

    test('작은 틀로 갔다가 큰 틀로 돌아와도 넣은 사진을 잃지 않는다', () {
      final c = Collage.start(by('four_square'), photos: some(4), aspect: 1, paper: '#FFFFFF');
      final small = c.withLayout(by('two_side'));
      expect(small.collage.photos.map((p) => p!.path), ['p0', 'p1']);
      expect(small.spare.map((p) => p.path), ['p2', 'p3']);
      final back = small.collage.withLayout(by('four_square'), spare: small.spare);
      expect(back.collage.photos.map((p) => p!.path), ['p0', 'p1', 'p2', 'p3']);
      expect(back.spare, isEmpty);
    });

    test('빈 칸 채우기·맞바꾸기·빼기', () {
      var c = Collage.start(by('three_side'), photos: some(1), aspect: 1, paper: '#FFFFFF');
      expect(c.empty, 2);
      expect(c.full, isFalse);
      c = c.filled(const [
        CollagePhoto(path: 'x'),
        CollagePhoto(path: 'y'),
        CollagePhoto(path: 'z'),
      ]);
      expect(c.photos.map((p) => p!.path), ['p0', 'x', 'y']);
      expect(c.full, isTrue);
      expect(c.swapped(0, 2).photos.map((p) => p!.path), ['y', 'x', 'p0']);
      expect(c.withPhoto(1, null).empty, 1);
    });

    test('여백·간격 막대 0 이면 종이 끝까지, 모서리 100 이면 동그라미', () {
      final c = Collage.start(by('two_side'), photos: some(2), aspect: 1, paper: '#FFFFFF');
      final tight = c.copyWith(margin: 0, gap: 0, radius: 100);
      final b = tight.boxes(1000, 1000);
      expect(b.first.left, 0);
      expect(b.last.right, closeTo(1000, 1e-9));
      expect(tight.cornerOf(b.first), closeTo(250, 1e-9));
      expect(c.copyWith(margin: 50).boxes(1000, 1000).first.left, closeTo(60, 1e-9));
    });
  });
}
