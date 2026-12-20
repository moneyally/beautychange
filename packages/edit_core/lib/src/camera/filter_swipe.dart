import 'package:meta/meta.dart';

/// 필터 스와이프 판정 값 (ssot/remote_config.yaml 기본값, 설계서 19.5).
@immutable
class FilterSwipeConfig {
  const new({
    this.commitProgress = 0.35,
    this.commitVelocity = 600,
    this.lockRatio = 1.5,
    this.touchSlop = 8,
    this.edgeGuard = 24,
    this.rubberBand = 0.3,
    this.rubberBandMax = 0.12,
  });

  /// 화면 너비 대비 이만큼 넘기면 손을 떼도 넘어간다.
  final double commitProgress;

  /// 이 속도(dp/s) 이상으로 튕기면 거리와 상관없이 넘어간다.
  final double commitVelocity;

  /// |dx| > lockRatio × |dy| 일 때만 가로 스와이프로 잠근다.
  final double lockRatio;

  /// 방향을 정하기 전 무시하는 이동 거리 (dp).
  final double touchSlop;

  /// 화면 양 끝에서 시작한 제스처는 시스템 뒤로 가기에 양보한다 (dp).
  final double edgeGuard;

  /// 첫·마지막 필터에서 더 밀 때 따라오는 비율과 최대치.
  final double rubberBand;
  final double rubberBandMax;
}

enum SwipePhase { idle, pending, dragging, rejected }

/// 손을 뗐을 때의 결과.
enum SwipeOutcome { next, previous, springBack, none }

/// 엔진에 보낼 분할 화면 한 장: 화면 x 비율 [split] 왼쪽은 [leftIndex], 오른쪽은 [rightIndex].
@immutable
class SplitFrame {
  const new({required this.leftIndex, required this.rightIndex, required this.split});

  final int leftIndex;
  final int rightIndex;

  /// 0~1. 왼쪽 필터가 차지하는 비율.
  final double split;

  bool get isSingle => leftIndex == rightIndex;
}

/// 카메라·에디터 공용 필터 스와이프 판정기. 픽셀도 위젯도 모른다.
///
/// 왼쪽으로 밀면 다음 필터가 오른쪽에서 들어오고, 오른쪽으로 밀면 이전 필터가 왼쪽에서 들어온다.
/// 끝에서는 넘어가지 않고 고무줄처럼 조금만 따라온다.
class FilterSwipeTracker {
  new({
    required this.width,
    required this.index,
    required this.count,
    this.config = const FilterSwipeConfig(),
  }) : assert(width > 0, 'width must be positive'),
       assert(count > 0, 'count must be positive');

  final FilterSwipeConfig config;

  /// 미리보기 너비 (dp).
  double width;

  /// 지금 필터 칸.
  int index;
  int count;

  SwipePhase _phase = SwipePhase.idle;
  double _startX = 0;
  double _startY = 0;
  double _dx = 0;

  SwipePhase get phase => _phase;

  /// -1~1. 음수 = 다음 쪽으로 미는 중.
  double get progress {
    if (_phase != SwipePhase.dragging) return 0;
    final raw = (_dx / width).clamp(-1.0, 1.0);
    final towardNext = raw < 0;
    final blocked = towardNext ? index >= count - 1 : index <= 0;
    if (!blocked) return raw;
    final band = (raw.abs() * config.rubberBand).clamp(0.0, config.rubberBandMax);
    return towardNext ? -band : band;
  }

  /// 들어오는 필터 칸. 움직이지 않으면 null.
  int? get incomingIndex {
    final p = progress;
    if (p < 0 && index < count - 1) return index + 1;
    if (p > 0 && index > 0) return index - 1;
    return null;
  }

  /// 지금 그릴 분할 화면.
  SplitFrame get frame {
    final p = progress;
    final incoming = incomingIndex;
    if (incoming == null) return SplitFrame(leftIndex: index, rightIndex: index, split: 1);
    if (p < 0) {
      return SplitFrame(leftIndex: index, rightIndex: incoming, split: 1 + p);
    }
    return SplitFrame(leftIndex: incoming, rightIndex: index, split: p);
  }

  void start(double x, double y) {
    _dx = 0;
    _startX = x;
    _startY = y;
    final nearEdge = x < config.edgeGuard || x > width - config.edgeGuard;
    _phase = nearEdge ? SwipePhase.rejected : SwipePhase.pending;
  }

  void update(double x, double y) {
    final dx = x - _startX;
    final dy = y - _startY;
    switch (_phase) {
      case SwipePhase.pending:
        if (dx.abs() < config.touchSlop && dy.abs() < config.touchSlop) return;
        if (dx.abs() > config.lockRatio * dy.abs()) {
          _phase = SwipePhase.dragging;
          // 잠그는 순간까지 움직인 거리는 빼서 화면이 튀지 않게 한다.
          _startX += dx.sign * config.touchSlop;
          _dx = x - _startX;
        } else {
          _phase = SwipePhase.rejected; // 세로 제스처는 강도 슬라이더·줌에 넘긴다.
        }
      case SwipePhase.dragging:
        _dx = dx;
      case SwipePhase.idle:
      case SwipePhase.rejected:
        return;
    }
  }

  /// 손을 뗀다. [velocityX] 는 dp/s (오른쪽이 양수). 결과대로 [index] 를 옮긴다.
  SwipeOutcome end(double velocityX) {
    if (_phase != SwipePhase.dragging) {
      _reset();
      return SwipeOutcome.none;
    }
    final p = progress;
    final incoming = incomingIndex;
    _reset();
    if (incoming == null) return SwipeOutcome.springBack;
    final towardNext = p < 0;
    final flung = towardNext
        ? velocityX <= -config.commitVelocity
        : velocityX >= config.commitVelocity;
    final far = p.abs() > config.commitProgress;
    // 반대 방향으로 튕기면 거리가 넘었어도 되돌린다.
    final flungBack = towardNext
        ? velocityX >= config.commitVelocity
        : velocityX <= -config.commitVelocity;
    if ((far || flung) && !flungBack) {
      index = incoming;
      return towardNext ? SwipeOutcome.next : SwipeOutcome.previous;
    }
    return SwipeOutcome.springBack;
  }

  void cancel() => _reset();

  /// 칩 탭처럼 스와이프 없이 칸을 옮긴다.
  void jumpTo(int target) {
    _reset();
    index = target.clamp(0, count - 1);
  }

  void _reset() {
    _phase = SwipePhase.idle;
    _dx = 0;
  }
}
