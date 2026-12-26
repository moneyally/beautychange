import 'dart:async';
import 'dart:math' as math;

import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/widgets/side_fade.dart';
import 'package:beautychange/features/editor/live/live_color.dart';
import 'package:beautychange/features/editor/param_deck.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// 띠·채널 표시 색 (OkLCh 띠 가운데 색 — 셰이더가 쓰는 같은 값에서 만든다, 색을 따로 적지 않음).
Color bandSwatch(int band) {
  final c = okLchToSrgb((l: 0.68, c: 0.15, h: hslCenters[band]));
  return Color.from(alpha: 1, red: c.r, green: c.g, blue: c.b);
}

String bandLabel(AppLocalizations l, String band) => switch (band) {
  'red' => l.hslBandRed,
  'orange' => l.hslBandOrange,
  'yellow' => l.hslBandYellow,
  'green' => l.hslBandGreen,
  'aqua' => l.hslBandAqua,
  'blue' => l.hslBandBlue,
  'purple' => l.hslBandPurple,
  _ => l.hslBandMagenta,
};

/// 곡선 편집판 (adjust.curve). 채널 칩 [전체·빨강·초록·파랑] + 정사각 판.
///
/// - 점을 끌면 그 점이 움직인다 (양 끝 점은 위아래로만). 빈 곳을 누르거나 끌기 시작하면 점이 생긴다.
/// - 가운데 점을 판 위아래 밖으로 멀리 끌면 지운다. 판을 두 번 누르면 그 채널을 곧은 선으로 (앱 공통: 두 번 탭 = 기본값).
/// - 값은 edit_core `ToneCurve` 모양 그대로 ([[x, y], …], 0~255) — 바뀔 때마다 [onChanged].
class CurveEditor extends StatefulWidget {
  const new({super.key, required this.value, required this.onChanged});

  final Object? value;
  final ValueChanged<Map<String, Object?>?> onChanged;

  @override
  State<CurveEditor> createState() => _CurveEditorState();
}

class _CurveEditorState extends State<CurveEditor> {
  String _channel = 'rgb';
  int? _drag;

  // 손가락 하나의 흐름: 내린 자리·움직였는지, 지난 누르기 (두 번 누르기 판정).
  Offset? _downAt;
  bool _moved = false;
  int? _downHit;
  Duration? _lastTap;
  Offset? _lastTapAt;

  void _down(Offset o, double side) {
    _downAt = o;
    _moved = false;
    _downHit = _hit(o, side);
  }

  void _moveTo(Offset o, double side) {
    final start = _downAt;
    if (start == null) return;
    if (!_moved) {
      if ((o - start).distance < kTouchSlop) return;
      _moved = true;
      final grab = _downHit ?? _add(start, side);
      if (grab != null) unawaited(HapticFeedback.selectionClick());
      setState(() => _drag = grab);
    }
    final i = _drag;
    if (i != null) _move(i, o, side);
  }

  void _up(Offset o, Duration at, double side) {
    final wasDrag = _moved;
    _downAt = null;
    _moved = false;
    if (wasDrag) {
      setState(() => _drag = null);
      return;
    }
    final last = _lastTap;
    // 같은 자리(점 잡는 거리 안)를 빨리 두 번 — 다른 자리를 연달아 누르면 점이 두 개 생긴다.
    final near = _lastTapAt != null && (o - _lastTapAt!).distance <= _grab;
    if (last != null && near && at - last < kDoubleTapTimeout) {
      _lastTap = null;
      _reset();
      return;
    }
    _lastTap = at;
    _lastTapAt = o;
    if (_downHit == null) _add(o, side);
  }

  /// 이 채널을 곧은 선으로 (두 번 누르기).
  void _reset() {
    widget.onChanged(
      ToneCurve.normalize({
        for (final e in _curve.entries)
          if (e.key != _channel) e.key: e.value,
      }),
    );
  }

  /// 판 밖으로 이만큼(판 크기 대비) 끌면 점을 지운다.
  static const _removeBeyond = 0.18;

  /// 손가락과 점 사이가 이 거리(dp) 안이면 그 점을 잡는다.
  static const double _grab = BcSize.touchTarget / 2;

  Map<String, List<List<int>>> get _curve => ToneCurve.normalize(widget.value) ?? const {};

  // 방금 보낸 점 목록. 화면이 새 값으로 다시 그려지기 전에 손가락 이벤트가 연달아 와도 같은 목록을 보게
  // (빈 곳에서 끌기 시작하면 '점 생김 → 그 점 옮김' 이 한 번에 온다 — 옛 목록을 보면 엉뚱한 점이 움직였다).
  List<List<int>>? _live;
  String? _liveChannel;

  @override
  void didUpdateWidget(CurveEditor old) {
    super.didUpdateWidget(old);
    _live = null;
  }

  List<List<int>> get _points => [
    if (_live != null && _liveChannel == _channel)
      for (final p in _live!) [p[0], p[1]]
    else
      for (final p
          in _curve[_channel] ??
              const [
                [0, 0],
                [255, 255],
              ])
        [p[0], p[1]],
  ];

  void _emit(List<List<int>> pts) {
    _live = [
      for (final p in pts) [p[0], p[1]],
    ];
    _liveChannel = _channel;
    final next = {
      for (final e in _curve.entries)
        if (e.key != _channel) e.key: e.value,
      _channel: pts,
    };
    widget.onChanged(ToneCurve.normalize(next));
  }

  Offset _toBox(List<int> p, double side) => Offset(p[0] / 255 * side, (1 - p[1] / 255) * side);

  (int, int) _fromBox(Offset o, double side) =>
      ((o.dx / side * 255).round().clamp(0, 255), ((1 - o.dy / side) * 255).round().clamp(0, 255));

  int? _hit(Offset o, double side) {
    final pts = _points;
    int? best;
    var bestD = double.infinity;
    for (var i = 0; i < pts.length; i++) {
      final d = (_toBox(pts[i], side) - o).distance;
      if (d < bestD) {
        bestD = d;
        best = i;
      }
    }
    return bestD <= _grab ? best : null;
  }

  /// 빈 곳에 점 하나. 이웃과 너무 가깝거나 점이 다 찼으면 null.
  int? _add(Offset o, double side) {
    final pts = _points;
    if (pts.length >= ToneCurve.maxPoints) return null;
    final (x, y) = _fromBox(o, side);
    final at = pts.indexWhere((p) => p[0] > x);
    if (at <= 0) return null;
    if (x - pts[at - 1][0] < ToneCurve.minGap || pts[at][0] - x < ToneCurve.minGap) return null;
    pts.insert(at, [x, y]);
    _emit(pts);
    return at;
  }

  void _move(int i, Offset o, double side) {
    final pts = _points;
    if (i >= pts.length) return;
    final last = pts.length - 1;
    final out = o.dy < -side * _removeBeyond || o.dy > side * (1 + _removeBeyond);
    if (out && i != 0 && i != last) {
      pts.removeAt(i);
      _drag = null;
      unawaited(HapticFeedback.selectionClick());
      _emit(pts);
      return;
    }
    var (x, y) = _fromBox(o, side);
    if (i == 0 || i == last) {
      x = pts[i][0];
    } else {
      x = x.clamp(pts[i - 1][0] + ToneCurve.minGap, pts[i + 1][0] - ToneCurve.minGap);
    }
    pts[i] = [x, y];
    _emit(pts);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final channels = {
      'rgb': (l.curveChannelAll, p.textPrimary),
      'r': (l.hslBandRed, bandSwatch(0)),
      'g': (l.hslBandGreen, bandSwatch(3)),
      'b': (l.hslBandBlue, bandSwatch(5)),
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: BcSpace.sm,
          children: [
            for (final MapEntry(key: ch, value: (name, _)) in channels.entries)
              ChoiceChip(
                key: ValueKey('curve.channel.$ch'),
                label: Text(name),
                selected: ch == _channel,
                showCheckmark: false,
                onSelected: (_) => setState(() {
                  _channel = ch;
                  _drag = null;
                }),
              ),
          ],
        ),
        const SizedBox(height: BcSpace.sm),
        LayoutBuilder(
          builder: (context, box) {
            final side = math.min(box.maxWidth, BcSize.curveBox);
            return Semantics(
              label: l.toolCurve,
              hint: l.curveHint,
              // 판에 손을 대면 판이 손가락을 바로 잡는다 (감싼 스크롤이 위아래 끌기를 가져가지 않게).
              // 누르기·두 번 누르기·끌기는 손가락 이벤트로 직접 판정 — 누를 때 두 번 누르기를 기다리는 지연도 없다.
              child: RawGestureDetector(
                key: const ValueKey('curve.box'),
                behavior: HitTestBehavior.opaque,
                gestures: {
                  EagerGestureRecognizer:
                      GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
                        EagerGestureRecognizer.new,
                        (_) {},
                      ),
                },
                child: Listener(
                  onPointerDown: (e) => _down(e.localPosition, side),
                  onPointerMove: (e) => _moveTo(e.localPosition, side),
                  onPointerUp: (e) => _up(e.localPosition, e.timeStamp, side),
                  onPointerCancel: (_) => setState(() => _drag = null),
                  child: SizedBox.square(
                    dimension: side,
                    child: CustomPaint(
                      painter: _CurvePainter(
                        points: _points,
                        others: [
                          for (final MapEntry(:key, :value) in _curve.entries)
                            if (key != _channel) (value, channels[key]!.$2),
                        ],
                        color: channels[_channel]!.$2,
                        grid: p.border,
                        fill: p.surface,
                        knob: p.canvas,
                        active: _drag,
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _CurvePainter extends CustomPainter {
  new({
    required this.points,
    required this.others,
    required this.color,
    required this.grid,
    required this.fill,
    required this.knob,
    required this.active,
  });

  final List<List<int>> points;
  final List<(List<List<int>>, Color)> others;
  final Color color;
  final Color grid;
  final Color fill;
  final Color knob;
  final int? active;

  Path _path(List<List<int>> pts, Size s) {
    final t = ToneCurve.table(pts);
    final path = Path()..moveTo(0, (1 - t[0]) * s.height);
    for (var i = 1; i < 256; i++) {
      path.lineTo(i / 255 * s.width, (1 - t[i]) * s.height);
    }
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(BcRadius.md));
    canvas
      ..drawRRect(r, Paint()..color = fill)
      ..save()
      ..clipRRect(r);
    final line = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var k = 1; k < 4; k++) {
      final x = size.width * k / 4;
      final y = size.height * k / 4;
      canvas
        ..drawLine(Offset(x, 0), Offset(x, size.height), line)
        ..drawLine(Offset(0, y), Offset(size.width, y), line);
    }
    canvas.drawLine(Offset(0, size.height), Offset(size.width, 0), line);
    for (final (pts, c) in others) {
      canvas.drawPath(
        _path(pts, size),
        Paint()
          ..color = c.withValues(alpha: 0.35)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
    canvas
      ..drawPath(
        _path(points, size),
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = BcSize.curveLine,
      )
      ..restore();
    for (final (i, p) in points.indexed) {
      final o = Offset(p[0] / 255 * size.width, (1 - p[1] / 255) * size.height);
      final rad = i == active ? BcSize.curveKnobActive : BcSize.curveKnob;
      canvas
        ..drawCircle(o, rad, Paint()..color = knob)
        ..drawCircle(
          o,
          rad,
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = BcSize.curveLine,
        );
    }
  }

  @override
  bool shouldRepaint(_CurvePainter old) => true;
}

/// 색상별 조정판 (adjust.hsl). 8색 칩 중 하나를 고르고, 아래 막대 셋(색상·채도·밝기)으로 그 띠를 바꾼다.
/// 손댄 띠엔 점이 찍힌다. 막대 판은 편집기·카메라와 같은 [SliderDeck] (두 번 탭 = 0).
class HslPanel extends StatefulWidget {
  const new({super.key, required this.value, required this.onChanged});

  final Object? value;
  final ValueChanged<Map<String, Object?>?> onChanged;

  @override
  State<HslPanel> createState() => _HslPanelState();
}

class _HslPanelState extends State<HslPanel> {
  int _band = 1; // 주황 — 피부·노을, 가장 많이 만지는 띠.

  Map<String, List<int>> get _hsl => Hsl8.normalize(widget.value) ?? const {};

  void _set(int part, int v) {
    final band = Hsl8.bands[_band];
    final now = [
      ...(_hsl[band] ?? const [0, 0, 0]),
    ];
    now[part] = v;
    widget.onChanged(Hsl8.normalize({..._hsl, band: now}));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final values = _hsl[Hsl8.bands[_band]] ?? const [0, 0, 0];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: BcSize.touchTarget,
          child: SideFade(
            child: ListView(
              key: const ValueKey('hsl.bands'),
              scrollDirection: Axis.horizontal,
              children: [
                for (final (i, band) in Hsl8.bands.indexed)
                  Padding(
                    padding: const EdgeInsets.only(right: BcSpace.sm),
                    child: ChoiceChip(
                      key: ValueKey('hsl.band.$band'),
                      avatar: CircleAvatar(backgroundColor: bandSwatch(i)),
                      label: Text(bandLabel(l, band) + (_hsl.containsKey(band) ? ' ·' : '')),
                      selected: i == _band,
                      showCheckmark: false,
                      side: BorderSide(color: i == _band ? p.accent : p.border),
                      onSelected: (_) => setState(() => _band = i),
                    ),
                  ),
              ],
            ),
          ),
        ),
        SliderDeck(
          key: ValueKey('hsl.deck.$_band'),
          items: [
            for (final (part, id, label, icon) in [
              (0, 'hue', l.hslHue, Icons.palette_outlined),
              (1, 'saturation', l.paramSaturation, Icons.water_drop_outlined),
              (2, 'lightness', l.paramBrightness, Icons.light_mode_outlined),
            ])
              DeckItem(
                id: id,
                label: label,
                icon: icon,
                min: -100,
                max: 100,
                defaultValue: 0,
                value: values[part],
              ),
          ],
          onChanged: (id, v) => _set(switch (id) {
            'hue' => 0,
            'saturation' => 1,
            _ => 2,
          }, v),
        ),
      ],
    );
  }
}
