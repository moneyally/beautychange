import 'package:edit_core/edit_core.dart';
import 'package:test/test.dart';

void main() {
  FilterSwipeTracker tracker({int index = 3, int count = 10}) =>
      FilterSwipeTracker(width: 400, index: index, count: count);

  group('FilterSwipeTracker', () {
    test('왼쪽으로 35% 넘게 밀면 다음 필터', () {
      final t = tracker()
        ..start(200, 300)
        ..update(180, 302)
        ..update(40, 305);
      expect(t.phase, SwipePhase.dragging);
      expect(t.incomingIndex, 4);
      final f = t.frame;
      expect(f.leftIndex, 3);
      expect(f.rightIndex, 4);
      expect(f.split, closeTo(1 + t.progress, 1e-9));
      expect(t.end(0), SwipeOutcome.next);
      expect(t.index, 4);
    });

    test('짧게 밀어도 빠르게 튕기면 넘어간다', () {
      final t = tracker()
        ..start(200, 300)
        ..update(240, 300)
        ..update(260, 300);
      expect(t.end(900), SwipeOutcome.previous);
      expect(t.index, 2);
    });

    test('짧고 느리면 되돌린다', () {
      final t = tracker()
        ..start(200, 300)
        ..update(170, 300);
      expect(t.end(-100), SwipeOutcome.springBack);
      expect(t.index, 3);
    });

    test('멀리 밀었어도 반대로 튕기면 되돌린다', () {
      final t = tracker()
        ..start(300, 300)
        ..update(280, 300)
        ..update(120, 300);
      expect(t.end(800), SwipeOutcome.springBack);
      expect(t.index, 3);
    });

    test('세로 제스처와 가장자리 시작은 무시한다', () {
      final v = tracker()
        ..start(200, 300)
        ..update(205, 340);
      expect(v.phase, SwipePhase.rejected);
      expect(v.end(-2000), SwipeOutcome.none);
      final edge = tracker()..start(10, 300);
      expect(edge.phase, SwipePhase.rejected);
    });

    test('처음과 끝에서는 고무줄처럼 조금만 따라오고 넘어가지 않는다', () {
      final first = tracker(index: 0)
        ..start(100, 300)
        ..update(120, 300)
        ..update(380, 300);
      expect(first.progress, lessThanOrEqualTo(first.config.rubberBandMax));
      expect(first.incomingIndex, isNull);
      expect(first.frame.isSingle, isTrue);
      expect(first.end(2000), SwipeOutcome.springBack);
      expect(first.index, 0);
      final last = tracker(index: 9)
        ..start(300, 300)
        ..update(280, 300)
        ..update(20, 300);
      expect(last.end(-2000), SwipeOutcome.springBack);
      expect(last.index, 9);
    });

    test('잠그는 순간 화면이 튀지 않는다', () {
      final t = tracker()
        ..start(200, 300)
        ..update(190, 300);
      expect(t.progress.abs(), lessThan(0.01));
    });

    test('칩으로 이동', () {
      final t = tracker()..jumpTo(99);
      expect(t.index, 9);
    });
  });
}
