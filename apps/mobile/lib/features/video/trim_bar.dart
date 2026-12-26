import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/widgets/keep_words.dart';
import 'package:beautychange/features/camera/video/recording_hud.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// 영상에서 쓸 구간 고르기: 양 끝 손잡이와 지금 재생 자리.
///
/// 한쪽을 밀어 [longest] 보다 길어지면 반대쪽이 따라온다 → 긴 영상에서 구간을 통째로 옮길 수 있다.
class TrimBar extends StatefulWidget {
  const new({
    super.key,
    required this.length,
    required this.start,
    required this.end,
    required this.longest,
    required this.position,
    required this.onChanged,
    this.speed = 1,
    this.saves = const Duration(seconds: 60),
  });

  final Duration length;
  final Duration start;
  final Duration end;

  /// 고를 수 있는 가장 긴 구간 (원본 시각).
  final Duration longest;

  /// 빠르기. 보여 주는 길이는 저장될 길이(고른 구간 ÷ 빠르기).
  final double speed;

  /// 저장되는 가장 긴 길이 (안내 글).
  final Duration saves;
  final ValueNotifier<Duration> position;

  /// 미는 동안은 moving, 놓으면 한 번 더.
  final void Function(Duration start, Duration end, {required bool moving}) onChanged;

  /// 이보다 짧게는 못 자른다.
  static const shortest = Duration(seconds: 1);

  @override
  State<TrimBar> createState() => _TrimBarState();
}

class _TrimBarState extends State<TrimBar> {
  static const double _grip = BcSize.touchTarget;
  static const double _height = BcSize.touchTarget;

  double _width = 1;

  /// 지금 구간. 한 화면이 그려지기 전에 손가락이 여러 번 움직여도 이어서 셈한다.
  late Duration _start = widget.start;
  late Duration _end = widget.end;

  /// 손가락이 가리키는 자리 (끝에 닿은 뒤 더 민 만큼도 잊지 않는다).
  Duration _finger = Duration.zero;

  @override
  void didUpdateWidget(TrimBar old) {
    super.didUpdateWidget(old);
    _start = widget.start;
    _end = widget.end;
  }

  Duration _clamp(Duration v, Duration low, Duration high) => v < low
      ? low
      : v > high
      ? high
      : v;

  /// 손잡이 하나를 [to] 로.
  void _move({required bool first, required Duration to, required bool moving}) {
    final w = widget;
    final least = w.length < TrimBar.shortest ? w.length : TrimBar.shortest;
    var (start, end) = (_start, _end);
    if (first) {
      start = _clamp(to, Duration.zero, w.length - least);
      if (end - start < least) end = start + least;
      if (end - start > w.longest) end = start + w.longest;
    } else {
      end = _clamp(to, least, w.length);
      if (end - start < least) start = end - least;
      if (end - start > w.longest) start = end - w.longest;
    }
    _start = start;
    _end = end;
    w.onChanged(start, end, moving: moving);
  }

  double _x(Duration at) => widget.length == Duration.zero
      ? 0
      : at.inMicroseconds / widget.length.inMicroseconds * _width;

  Widget _handle(BuildContext context, {required bool first}) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final at = first ? widget.start : widget.end;
    final clock = recordingClock(at);
    const step = Duration(seconds: 1);
    void nudge(Duration by) => _move(first: first, to: at + by, moving: false);
    return Positioned(
      left: _x(at) + (first ? 0 : _grip),
      width: _grip,
      height: _height,
      child: Semantics(
        slider: true,
        label: first ? l.videoEditStart(clock) : l.videoEditEnd(clock),
        onIncrease: () => nudge(step),
        onDecrease: () => nudge(-step),
        child: GestureDetector(
          key: ValueKey(first ? 'video.trim.start' : 'video.trim.end'),
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (_) => _finger = first ? _start : _end,
          onHorizontalDragUpdate: (d) {
            _finger += widget.length * (d.delta.dx / _width);
            _move(first: first, to: _finger, moving: true);
          },
          onHorizontalDragEnd: (_) => widget.onChanged(_start, _end, moving: false),
          onHorizontalDragCancel: () => widget.onChanged(_start, _end, moving: false),
          child: Align(
            alignment: first ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              width: BcSpace.lg,
              height: _height,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: p.accent,
                borderRadius: BorderRadius.horizontal(
                  left: first ? const Radius.circular(BcRadius.sm) : Radius.zero,
                  right: first ? Radius.zero : const Radius.circular(BcRadius.sm),
                ),
              ),
              child: Container(width: 2, height: BcSpace.lg, color: p.onAccent),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final style = Theme.of(context).textTheme.labelMedium
        ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: BcSpace.sm),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: BcSpace.sm,
        children: [
          Text(
            recordingClock((widget.end - widget.start) * (1 / widget.speed)),
            key: const ValueKey('video.trim.length'),
            style: style?.copyWith(color: p.accentText),
          ),
          SizedBox(
            height: _height,
            child: LayoutBuilder(
              builder: (context, box) {
                _width = box.maxWidth - _grip * 2;
                return Stack(
                  children: [
                    // 전체 길이.
                    Positioned(
                      left: _grip,
                      width: _width,
                      top: _height / 2 - BcSpace.xs,
                      height: BcSpace.sm,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: p.border,
                          borderRadius: BorderRadius.circular(BcRadius.pill),
                        ),
                      ),
                    ),
                    // 고른 구간.
                    Positioned(
                      left: _grip + _x(widget.start),
                      width: _x(widget.end) - _x(widget.start),
                      height: _height,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: p.accent.withValues(alpha: 0.16),
                          border: Border.symmetric(
                            horizontal: BorderSide(color: p.accent, width: 2),
                          ),
                        ),
                      ),
                    ),
                    ValueListenableBuilder(
                      valueListenable: widget.position,
                      builder: (context, at, _) => Positioned(
                        left: _grip + _x(_clamp(at, widget.start, widget.end)) - 1,
                        width: 2,
                        height: _height,
                        child: IgnorePointer(child: ColoredBox(color: p.textPrimary)),
                      ),
                    ),
                    _handle(context, first: true),
                    _handle(context, first: false),
                  ],
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg),
            child: Text(
              keepWords(l.videoEditTrimHint(widget.saves.inSeconds)),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: p.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}
