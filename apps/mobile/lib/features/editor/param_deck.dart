import 'dart:async';

import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/l10n/labels.g.dart';
import 'package:beautychange/features/editor/param_icons.dart';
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
    required this.icon,
    required this.min,
    required this.max,
    required this.defaultValue,
    required this.value,
  });

  final String id;
  final String label;
  final IconData icon;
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

class _SliderDeckState extends State<SliderDeck> {
  String? _selected;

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
    final c = _current;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                c.label,
                key: const ValueKey('deck.label'),
                style: theme.textTheme.labelLarge?.copyWith(color: fg),
              ),
            ),
            Text(
              '${c.value}',
              key: const ValueKey('deck.value'),
              style: theme.textTheme.labelLarge?.copyWith(color: fg),
            ),
          ],
        ),
        GestureDetector(
          onDoubleTap: () => _set(c.defaultValue),
          child: Slider(
            key: const ValueKey('deck.slider'),
            value: c.value.clamp(c.min, c.max).toDouble(),
            min: c.min.toDouble(),
            max: c.max.toDouble(),
            semanticFormatterCallback: (x) => '${c.label} ${x.round()}',
            onChanged: (x) => _set(x.round()),
            onChangeEnd: (_) => widget.onChangeEnd?.call(c.id),
          ),
        ),
        SizedBox(
          // 동그라미 + 이름 한 줄 (기기 글자 크기만큼 늘어난다 — 큰 글씨에서 넘치지 않게).
          height: BcSize.touchTarget + BcSpace.xxs + _labelLine(context) + BcSpace.xs,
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
                  onTap: () => setState(() => _selected = item.id),
                  radius: BcSize.touchTarget / 2,
                  child: SizedBox(
                    width: BcSize.touchTarget + BcSpace.md,
                    child: Column(
                      children: [
                        AnimatedContainer(
                          duration: BcMotion.fast,
                          width: BcSize.touchTarget,
                          height: BcSize.touchTarget,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: selected ? p.accentSoft : Colors.transparent,
                            border: Border.all(color: selected ? p.accent : muted),
                          ),
                          child: Icon(
                            item.icon,
                            size: BcSize.toolIcon,
                            color: selected ? p.onAccentSoft : fg,
                          ),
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
                                decoration: BoxDecoration(shape: BoxShape.circle, color: p.accent),
                              ),
                            Flexible(
                              child: Text(
                                item.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: selected ? fg : muted,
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
      ],
    );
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
