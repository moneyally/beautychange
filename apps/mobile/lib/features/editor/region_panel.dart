import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/live/live_person.dart';
import 'package:beautychange/features/editor/param_deck.dart';
import 'package:beautychange/features/editor/param_icons.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:material_ui/material_ui.dart';

/// 부분 보정 판 (docs/design/EDIT_PLUS_PLAN.md 2장, ADR 0079): 알약으로 부분을 고르고, 아래는 다른 조정과 같은
/// 아이콘 줄 + 큰 막대. 알약을 두 번 누르면 그 부분을 처음 값으로 (모든 화면 공통: 두 번 탭 = 기본값).
class RegionPanel extends StatefulWidget {
  const new({super.key, required this.draft, required this.controller, required this.regions});

  final ToolDraft draft;
  final EditorController controller;

  /// 이 사진에서 고칠 수 있는 부분 (지도가 있는 것만).
  final List<Region> regions;

  @override
  State<RegionPanel> createState() => _RegionPanelState();
}

class _RegionPanelState extends State<RegionPanel> {
  Region? _picked;

  Region get _region {
    final p = _picked;
    return p != null && widget.regions.contains(p) ? p : widget.regions.first;
  }

  List<String> _values(Region r) => [
    for (final v in regionValues)
      if (widget.draft.tool.param(regionParam(r, v)) != null) v,
  ];

  int _of(String name) => (widget.draft.params[name] as num?)?.round() ?? 0;

  bool _changed(Region r) => _values(r).any((v) => _of(regionParam(r, v)) != 0);

  (Region, Duration)? _lastUp;

  void _tapped(Region r, Duration at) {
    final last = _lastUp;
    _lastUp = (r, at);
    if (last != null && last.$1 == r && at - last.$2 <= kDoubleTapTimeout) {
      _lastUp = null;
      _reset(r);
    }
  }

  void _reset(Region r) {
    for (final v in _values(r)) {
      final name = regionParam(r, v);
      if (_of(name) != 0) widget.controller.setParam(name, 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final region = _region;
    String regionLabel(Region r) => switch (r) {
      Region.person => l.regionPerson,
      Region.hair => l.regionHair,
      Region.clothes => l.regionClothes,
      Region.background => l.regionBackground,
    };
    String valueLabel(String v) => switch (v) {
      'Brightness' => l.paramBrightness,
      'Contrast' => l.paramContrast,
      'Saturation' => l.paramSaturation,
      'Temperature' => l.paramTemperature,
      _ => l.hslHue,
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          alignment: WrapAlignment.center,
          spacing: BcSpace.sm,
          children: [
            for (final r in widget.regions)
              Listener(
                // 두 번 누르기를 몸짓으로 받으면 한 번 누르기가 그만큼 늦게 먹는다 → 손을 뗀 때를 직접 잰다.
                onPointerUp: (e) => _tapped(r, e.timeStamp),
                child: ChoiceChip(
                  key: ValueKey('region.${r.name}'),
                  showCheckmark: false,
                  selected: r == region,
                  onSelected: (_) => setState(() => _picked = r),
                  label: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_changed(r)) ...[
                        Container(
                          key: ValueKey('region.${r.name}.changed'),
                          width: BcSpace.xs,
                          height: BcSpace.xs,
                          decoration: BoxDecoration(shape: BoxShape.circle, color: p.accent),
                        ),
                        const SizedBox(width: BcSpace.xxs),
                      ],
                      Text(regionLabel(r)),
                    ],
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: BcSpace.xs),
        SliderDeck(
          key: ValueKey('region.deck.${region.name}'),
          items: [
            for (final v in _values(region))
              if (widget.draft.tool.param(regionParam(region, v)) case final def?)
                DeckItem(
                  id: def.name,
                  label: valueLabel(v),
                  icon: paramIcon(def.name),
                  min: def.min ?? -50,
                  max: def.max ?? 50,
                  defaultValue: 0,
                  value: _of(def.name),
                ),
          ],
          onChanged: widget.controller.setParam,
        ),
      ],
    );
  }
}
