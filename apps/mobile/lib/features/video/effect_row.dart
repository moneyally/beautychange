import 'dart:math' as math;

import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/l10n/labels.g.dart';
import 'package:beautychange/features/camera/fx/face_fx_thumb.dart';
import 'package:beautychange/features/editor/editor_tabs.dart';
import 'package:beautychange/features/editor/photo_choices.dart';
import 'package:beautychange/features/video/face_scan.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// 영상 보정의 얼굴 효과 줄 (ADR 0065): 묶음 탭 + 카드. 카드 그림은 이 영상에서 찾은 얼굴(아직이면 견본)에 실제로 그린 것.
class EffectRow extends StatefulWidget {
  const new({
    super.key,
    required this.selected,
    required this.scan,
    required this.onSelect,
    this.mine = const [],
  });

  final FaceEffectDef? selected;
  final FaceScan? scan;

  /// 카메라에서 저장해 둔 내 효과 (ADR 0059·0066). 있으면 맨 앞 묶음으로.
  final List<(String name, FaceEffectDef effect)> mine;
  final ValueChanged<FaceEffectDef?> onSelect;

  @override
  State<EffectRow> createState() => _EffectRowState();
}

class _EffectRowState extends State<EffectRow> {
  static const double _cell = 68;
  static const double _gap = BcSpace.sm;

  final _scroll = ScrollController();

  /// 내 효과 묶음 이름표.
  static const _mine = 'mine';

  /// 묶음 차례대로 늘어놓은 효과: (묶음, 저장한 이름, 효과). 맨 앞은 없음.
  late List<(String?, String?, FaceEffectDef?)> _all = _line();
  late String? _tab = _all[1].$1;

  List<(String?, String?, FaceEffectDef?)> _line() => [
    (null, null, null),
    for (final (name, e) in widget.mine) (_mine, name, e),
    for (final g in builtInFaceEffectGroups)
      for (final e in builtInFaceEffects)
        if (e.group == g.id) (g.id, null, e),
  ];

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_follow);
  }

  @override
  void didUpdateWidget(EffectRow old) {
    super.didUpdateWidget(old);
    if (listEquals(
      [for (final (n, e) in old.mine) (n, e.id)],
      [for (final (n, e) in widget.mine) (n, e.id)],
    )) {
      return;
    }
    // 저장한 것을 다 읽었다. 아직 안 넘겼으면 내 효과가 첫 묶음이다.
    _all = _line();
    if (!_scroll.hasClients || _scroll.offset == 0) _tab = _all[1].$1;
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _follow() {
    final i = (_scroll.offset / (_cell + _gap)).round().clamp(1, _all.length - 1);
    final tab = _all[i].$1;
    if (tab != _tab) setState(() => _tab = tab);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scan = widget.selected == null ? null : widget.scan;
    // 다 찾았고 얼굴이 있으면 할 말이 없다.
    final note = scan == null
        ? ''
        : !scan.done
        ? l.videoEditFindingFace((scan.progress * 100).round())
        : scan.failed
        ? l.videoEditFindStopped
        : scan.sawFace
        ? ''
        : l.videoEditNoFace;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        EditorTabs(
          keyPrefix: 'video.effect.tab',
          small: true,
          labels: [
            if (widget.mine.isNotEmpty) (_mine, l.myEffectTitle),
            for (final g in builtInFaceEffectGroups) (g.id, faceEffectGroupLabel(l, g.id)),
          ],
          selected: _tab,
          onSelect: (id) {
            final i = _all.indexWhere((e) => e.$1 == id);
            _scroll.animateTo(
              i <= 1 ? 0 : math.min(i * (_cell + _gap), _scroll.position.maxScrollExtent),
              duration: MediaQuery.disableAnimationsOf(context) ? BcMotion.fast : BcMotion.sheet,
              curve: Curves.easeOutCubic,
            );
          },
        ),
        SizedBox(
          height: _cell + choiceNameLine(context),
          child: ListView.separated(
            key: const ValueKey('video.effects'),
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg),
            itemCount: _all.length,
            separatorBuilder: (_, _) => const SizedBox(width: _gap),
            itemBuilder: (context, i) {
              final (tab, name, e) = _all[i];
              final mine = tab == _mine;
              return ChoiceCard(
                key: ValueKey('video.effect.${mine ? 'mine.${i - 1}' : e?.id ?? 'none'}'),
                label: e == null ? l.faceEffectNone : name ?? faceEffectLabel(l, e.id),
                selected: e?.id == widget.selected?.id,
                pro: e?.tier == ToolTier.pro,
                width: _cell,
                height: _cell,
                onTap: () => widget.onSelect(e),
                child: e == null
                    ? Icon(Icons.not_interested, color: BcTheme.of(context).textSecondary)
                    : FaceFxThumb(effect: e, photo: widget.scan?.me),
              );
            },
          ),
        ),
        const SizedBox(height: BcSpace.sm),
        // 자리를 늘 지켜서 글이 나왔다 사라져도 줄이 안 튄다.
        Semantics(
          liveRegion: true,
          child: Text(
            note,
            key: const ValueKey('video.effect.note'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    );
  }
}
