import 'dart:async';
import 'dart:math' as math;

import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/l10n/labels.g.dart';
import 'package:beautychange/core/widgets/side_fade.dart';
import 'package:beautychange/features/editor/param_icons.dart';
import 'package:beautychange/features/editor/tool_icons.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// 조절판 한 칸: 아이콘 + 이름 + 값 범위.
@immutable
class DeckItem {
  const new({
    required this.id,
    required this.label,
    required this.min,
    required this.max,
    required this.defaultValue,
    required this.value,
    this.icon,
    this.toolId,
  });

  final String id;
  final String label;

  /// 값 하나의 아이콘. 도구 하나짜리 칸이면 [toolId] 의 그림을 쓴다 (편집기와 같은 그림).
  final IconData? icon;
  final String? toolId;
  final int min;
  final int max;
  final int defaultValue;
  final int value;

  bool get changed => value != defaultValue;
}

/// 아이콘 줄 + 큰 막대 하나 (카메라 보정 앱처럼, 오너 2026-12-21).
///
/// 아이콘을 누르면 그 값만 위 막대로 조절한다. 손댄 값엔 작은 점, 막대를 두 번 누르면 원래 값으로
/// (모든 화면 공통 동작: 두 번 탭 = 기본값). 편집기 조정·카메라 보정이 같이 쓴다.
class SliderDeck extends StatefulWidget {
  const new({
    super.key,
    required this.items,
    required this.onChanged,
    this.onChangeEnd,
    this.onCamera = false,
  });

  final List<DeckItem> items;
  final void Function(String id, int value) onChanged;
  final void Function(String id)? onChangeEnd;

  /// 카메라 위(검은 바탕 흰 글자)에 놓일 때.
  final bool onCamera;

  @override
  State<SliderDeck> createState() => _SliderDeckState();
}

double _labelLine(BuildContext context) {
  final style = Theme.of(context).textTheme.labelSmall;
  final size = style?.fontSize ?? BcType.caption.size;
  return MediaQuery.textScalerOf(context).scale(size) * (style?.height ?? 1.4);
}

/// '세밀하게' 를 켰을 때 막대에 보이는 범위 (지금 값 ± 이만큼) — 막대 끝에서 끝이 20 이라 1 단위로 맞추기 쉽다.
const fineSpan = 10;

/// − / + 를 꾹 누르고 있으면 이 간격으로 1씩.
const stepRepeat = Duration(milliseconds: 90);

class _SliderDeckState extends State<SliderDeck> {
  String? _selected;

  /// 세밀하게: 막대가 지금 값 ±[fineSpan] 만 보여 준다. 손을 떼면 그 자리를 가운데로 다시 잡는다.
  bool _fine = false;
  int? _fineCenter;
  Timer? _repeat;

  @override
  void didUpdateWidget(SliderDeck old) {
    super.didUpdateWidget(old);
    if (!_fine) return;
    // 끌어서는 막대 밖으로 못 나간다 → 밖에 있으면 다른 도구로 옮겼거나 두 번 눌러 되돌린 것이다. 그 값에서 다시 잡는다.
    final c = _current;
    final (lo, hi) = _range(c);
    if (c.value < lo || c.value > hi) _fineCenter = c.value;
  }

  @override
  void dispose() {
    _repeat?.cancel();
    super.dispose();
  }

  void _step(int delta) {
    final c = _current;
    _set((c.value + delta).clamp(c.min, c.max));
  }

  void _startRepeat(int delta) {
    _repeat?.cancel();
    _repeat = Timer.periodic(stepRepeat, (_) => _step(delta));
  }

  void _stopRepeat() {
    if (_repeat == null) return;
    _repeat?.cancel();
    _repeat = null;
    widget.onChangeEnd?.call(_current.id);
  }

  /// 막대가 보여 줄 범위.
  (int, int) _range(DeckItem c) {
    if (!_fine) return (c.min, c.max);
    final center = (_fineCenter ?? c.value).clamp(c.min, c.max);
    var lo = center - fineSpan;
    var hi = center + fineSpan;
    if (lo < c.min) {
      hi += c.min - lo;
      lo = c.min;
    }
    if (hi > c.max) {
      lo -= hi - c.max;
      hi = c.max;
    }
    return (lo.clamp(c.min, c.max), hi.clamp(c.min, c.max));
  }

  DeckItem get _current =>
      widget.items.firstWhere((i) => i.id == _selected, orElse: () => widget.items.first);

  void _set(int v) {
    final c = _current;
    if (v == c.value) return;
    // 기본값을 지날 때 살짝 진동 (손으로 0 을 찾기 쉽게).
    if ((c.value - c.defaultValue).sign != (v - c.defaultValue).sign || v == c.defaultValue) {
      unawaited(HapticFeedback.selectionClick());
    }
    widget.onChanged(c.id, v);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = BcTheme.of(context);
    final fg = widget.onCamera ? p.onCamera : p.textPrimary;
    final muted = widget.onCamera ? p.onCameraMuted : p.textSecondary;
    // 카메라 위(검은 바탕)에선 포인트 글자색이 어두워 안 보인다 → 흰색.
    final picked = widget.onCamera ? p.onCamera : p.accentText;
    final l = AppLocalizations.of(context);
    final c = _current;
    final (lo, hi) = _range(c);
    Widget stepper(int delta, IconData icon, String tip, String key) => Listener(
      // 전화가 오는 등 손가락이 끊기면 길게 누르기가 끝났다는 소식이 안 온다.
      onPointerCancel: (_) => _stopRepeat(),
      child: GestureDetector(
        onLongPressStart: (_) => _startRepeat(delta),
        onLongPressEnd: (_) => _stopRepeat(),
        // 이름 말풍선도 길게 누르기라 안쪽인 그쪽이 먼저 가져간다 → 말풍선은 손으로 안 띄운다 (이름은 그대로 읽어 준다).
        child: TooltipTheme(
          data: TooltipTheme.of(context).copyWith(triggerMode: TooltipTriggerMode.manual),
          child: IconButton(
            key: ValueKey(key),
            tooltip: tip,
            color: fg,
            onPressed: (delta < 0 ? c.value > c.min : c.value < c.max) ? () => _step(delta) : null,
            icon: Icon(icon),
          ),
        ),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            // 값 알약 = 지금 값 + '세밀하게' 켜고 끄기: 막대가 지금 값 ±10 만 보여 줘서 1 단위로 맞춘다
            // (오너 2026-12-21 '10단위 말고 1단위처럼').
            Tooltip(
              message: l.deckFineMode,
              child: Semantics(
                button: true,
                selected: _fine,
                label: '${c.label} ${c.value}, ${l.deckFineMode}',
                excludeSemantics: true,
                child: InkResponse(
                  key: const ValueKey('deck.fine'),
                  radius: BcSize.touchTarget / 2,
                  onTap: () => setState(() {
                    _fine = !_fine;
                    _fineCenter = c.value;
                  }),
                  child: SizedBox(
                    width: BcSize.touchTarget,
                    height: BcSize.touchTarget,
                    child: Center(
                      child: AnimatedContainer(
                        duration: BcMotion.fast,
                        constraints: const BoxConstraints(minWidth: BcSize.valuePill),
                        padding: const EdgeInsets.symmetric(vertical: BcSpace.xs),
                        decoration: BoxDecoration(
                          color: _fine ? p.accentSoft : Colors.transparent,
                          border: Border.all(
                            color: _fine ? p.accent : muted.withValues(alpha: 0.4),
                          ),
                          borderRadius: BorderRadius.circular(BcRadius.pill),
                        ),
                        child: Text(
                          '${c.value}',
                          key: const ValueKey('deck.value'),
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: _fine ? p.onAccentSoft : fg,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            stepper(-1, Icons.remove, l.deckStepDown, 'deck.minus'),
            Expanded(
              child: GestureDetector(
                onDoubleTap: () => _set(c.defaultValue),
                child: SliderTheme(
                  // 0 이 가운데인 값(밝기 −50~50)은 0 부터 칠한다 — 왼쪽 끝부터 칠하면 0 인데도 반이 차 보인다.
                  data: SliderTheme.of(context).copyWith(
                    trackShape: _FromZeroTrack(((0.0 - lo) / math.max(1, hi - lo)).clamp(0.0, 1.0)),
                    tickMarkShape: SliderTickMarkShape.noTickMark,
                  ),
                  child: Slider(
                    key: const ValueKey('deck.slider'),
                    value: c.value.clamp(lo, hi).toDouble(),
                    min: lo.toDouble(),
                    max: hi.toDouble(),
                    // 1 단위로 멈춘다 (범위가 100 이면 칸 100개).
                    divisions: hi > lo ? hi - lo : null,
                    semanticFormatterCallback: (x) => '${c.label} ${x.round()}',
                    onChanged: (x) => _set(x.round()),
                    onChangeEnd: (_) {
                      if (_fine) setState(() => _fineCenter = _current.value);
                      widget.onChangeEnd?.call(c.id);
                    },
                  ),
                ),
              ),
            ),
            stepper(1, Icons.add, l.deckStepUp, 'deck.plus'),
          ],
        ),
        if (widget.items.length > 1)
          SizedBox(
            // 아이콘 + 이름 한 줄 (기기 글자 크기만큼 늘어난다 — 큰 글씨에서 넘치지 않게).
            height: math.max(
              BcSize.touchTarget,
              BcSize.deckIcon + BcSpace.xxs + _labelLine(context) + BcSpace.xs,
            ),
            child: SideFade(
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: widget.items.length,
                separatorBuilder: (_, _) => const SizedBox(width: BcSpace.sm),
                itemBuilder: (context, i) {
                  final item = widget.items[i];
                  final selected = item.id == c.id;
                  return Semantics(
                    button: true,
                    selected: selected,
                    label: item.label,
                    excludeSemantics: true,
                    child: InkResponse(
                      key: ValueKey('deck.item.${item.id}'),
                      onTap: () => setState(() {
                        _selected = item.id;
                        _fineCenter = item.value;
                      }),
                      radius: BcSize.touchTarget / 2,
                      child: SizedBox(
                        width: BcSize.touchTarget + BcSpace.md,
                        child: Column(
                          children: [
                            SizedBox.square(
                              dimension: BcSize.deckIcon,
                              child: switch (item.toolId) {
                                final id? => ToolIcon(
                                  id,
                                  size: BcSize.toolIcon,
                                  color: selected ? picked : fg,
                                ),
                                null => Icon(
                                  item.icon,
                                  size: BcSize.toolIcon,
                                  color: selected ? picked : fg,
                                ),
                              },
                            ),
                            const SizedBox(height: BcSpace.xxs),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (item.changed)
                                  Container(
                                    key: ValueKey('deck.item.${item.id}.changed'),
                                    width: BcSpace.xs,
                                    height: BcSpace.xs,
                                    margin: const EdgeInsets.only(right: BcSpace.xxs),
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: p.accent,
                                    ),
                                  ),
                                Flexible(
                                  child: Text(
                                    item.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: selected ? picked : muted,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
      ],
    );
  }
}

/// 막대를 0 자리([zero], 0~1)부터 손잡이까지만 칠한다. 0 이 왼쪽 끝이면 보통 막대와 같다.
class _FromZeroTrack extends SliderTrackShape with BaseSliderTrackShape {
  const new(this.zero);

  final double zero;

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required Offset thumbCenter,
    required TextDirection textDirection,
    Offset? secondaryOffset,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) {
    final track = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    if (track.isEmpty) return;
    final r = Radius.circular(track.height / 2);
    final at = textDirection == TextDirection.rtl ? 1 - zero : zero;
    final from = track.left + track.width * at;
    final canvas = context.canvas
      ..drawRRect(
        RRect.fromRectAndRadius(track, r),
        Paint()..color = sliderTheme.inactiveTrackColor ?? const Color(0x00000000),
      );
    final active = Paint()..color = sliderTheme.activeTrackColor ?? const Color(0x00000000);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(
          math.min(from, thumbCenter.dx),
          track.top,
          math.max(from, thumbCenter.dx),
          track.bottom,
        ),
        r,
      ),
      active,
    );
    if (zero > 0 && zero < 1) {
      canvas.drawCircle(Offset(from, track.center.dy), track.height, active);
    }
  }
}

/// 편집 도구 값들을 [SliderDeck] 으로.
class ParamDeck extends StatelessWidget {
  const new({super.key, required this.params, required this.values, required this.onChanged});

  final List<ParamDef> params;
  final Map<String, Object?> values;
  final void Function(String name, Object? value) onChanged;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return SliderDeck(
      items: [
        for (final p in params)
          DeckItem(
            id: p.name,
            label: paramLabel(l, p.name),
            icon: paramIcon(p.name),
            min: p.type == ParamType.angle ? 0 : p.min ?? 0,
            max: p.type == ParamType.angle ? 359 : p.max ?? 100,
            defaultValue: (p.defaultValue as int?) ?? 0,
            value: (p.normalize(values[p.name]) as int?) ?? 0,
          ),
      ],
      onChanged: onChanged,
    );
  }
}
