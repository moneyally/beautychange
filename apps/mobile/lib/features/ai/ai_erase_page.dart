import 'dart:async';
import 'dart:io';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/l10n/ai_labels.g.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/widgets/back_guard.dart';
import 'package:beautychange/core/widgets/bc_top_bar.dart';
import 'package:beautychange/core/widgets/keep_words.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_copy.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:beautychange/features/ai/ai_template_page.dart';
import 'package:beautychange/features/ai/ai_thread.dart';
import 'package:beautychange/features/ai/ai_upload.dart';
import 'package:beautychange/features/ai/erase_mask.dart';
import 'package:beautychange/features/editor/zoom_stage.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// 사진 경로 → 서버로 보낼 PNG (긴 변 2048 이하로 줄인 것). 시험은 바꿔 끼운다.
final aiErasePhotoLoaderProvider = Provider<Future<Uint8List> Function(String path)>(
  (ref) =>
      (path) async => await prepareForUpload(await File(path).readAsBytes()),
);

/// 지우기 붓 화면 (TABS_SPEC 'AI → 지우기'): 보낼 사진 그대로를 띄우고, 손가락으로 칠한 곳만
/// 마스크(알파 0)로 만들어 보낸다. 화면에 보이는 사진 = 서버로 가는 사진이라 칠한 자리가 어긋나지 않는다.
class AiErasePage extends ConsumerStatefulWidget {
  const new({super.key, required this.photoPath});

  final String photoPath;

  @override
  ConsumerState<AiErasePage> createState() => _AiErasePageState();
}

class _AiErasePageState extends ConsumerState<AiErasePage> {
  Uint8List? _png;
  (int, int)? _size;
  bool _failed = false;
  final List<EraseStroke> _strokes = [];

  /// 되돌린 획 (다시 하기). 새로 칠하면 비운다.
  final List<EraseStroke> _undone = [];
  EraseStroke? _current;

  /// 지우개를 들고 있나.
  bool _erasing = false;

  /// 사진 짧은 변에 대한 붓 굵기 (확대하지 않았을 때). 확대하면 손가락 아래 크기는 그대로, 닿는 자리만 작아진다.
  double _brush = 0.06;
  bool _busy = false;

  /// 같은 칠로 다시 보내면(끊김 뒤) 서버가 한 번만 만들고 한 번만 결제한다. 칠이 바뀌면 새 열쇠.
  String _clientKey = newClientKey();

  static const _brushMin = 0.02;
  static const _brushMax = 0.16;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final png = await ref.read(aiErasePhotoLoaderProvider)(widget.photoPath);
      final size = pngSize(png);
      if (!mounted) return;
      setState(() {
        _png = png;
        _size = size;
        _failed = size == null;
      });
    } on Object {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _changed(void Function() f) => setState(() {
    f();
    _clientKey = newClientKey();
  });

  void _done(EraseStroke stroke) => _changed(() {
    _strokes.add(stroke);
    _undone.clear();
    _current = null;
  });

  void _undo() => _changed(() => _undone.add(_strokes.removeLast()));

  void _redo() => _changed(() => _strokes.add(_undone.removeLast()));

  /// 모두 지우기도 다시 하기로 하나씩 되살릴 수 있다.
  void _clear() => _changed(() {
    _undone.addAll(_strokes.reversed);
    _strokes.clear();
  });

  bool get _painted => _strokes.any((s) => !s.erase);

  Future<void> _send() async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final png = _png;
    final size = _size;
    final t = ref.read(aiEraseProvider);
    if (_busy || png == null || size == null || t == null || !_painted) return;
    if (!await ensureAiConsent(context, ref, t.id) || !mounted) return;
    setState(() => _busy = true);
    try {
      final mask = await renderEraseMask(_strokes, size.$1, size.$2);
      if (mask == null) {
        messenger.showSnackBar(SnackBar(content: Text(l.aiEraseNothing)));
        return;
      }
      ref.read(analyticsProvider).aiJobStart(typeValue: t.id);
      final sentAt = DateTime.now();
      final job = await startAiJob(
        ref,
        template: t,
        photoPaths: const [],
        prepared: [png],
        mask: mask,
        variants: 1,
        prompt: null,
        consentOther: false,
        clientKey: _clientKey,
      );
      if (!mounted) return;
      // AI 대화창 안에서 바로 이어서 만든다 (오너 2026-12-27). 붓 화면은 닫힌다.
      ref
          .read(aiThreadProvider.notifier)
          .adopt(
            jobId: job.id,
            template: t.id,
            photos: [widget.photoPath],
            prompt: aiTemplateLabel(l, t.id),
            sentAt: sentAt,
          );
      context.go(Routes.ai);
    } on Object catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(aiProblemText(l, aiProblemOf(e)))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 보내는 중에도 나갈 수 있다 — 보낸 작업은 보관함에서 이어서 받는다.
  Future<void> _askLeave() async {
    if (await confirmLeave(context) && mounted) context.popOrHome();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final theme = Theme.of(context);
    final png = _png;
    final size = _size;
    return BackGuard(
      // 칠한 것이 있으면 묻고 나간다.
      canPop: _strokes.isEmpty && !_busy,
      onBack: () => unawaited(_askLeave()),
      child: Scaffold(
        appBar: BcTopBar(
          title: l.aiEraseTitle,
          fade: false,
          actions: [
            BcButtonPair(
              children: [
                IconButton(
                  key: const ValueKey('ai.erase.undo'),
                  tooltip: l.aiEraseUndo,
                  icon: const Icon(Icons.undo),
                  onPressed: _strokes.isEmpty || _busy ? null : _undo,
                ),
                IconButton(
                  key: const ValueKey('ai.erase.redo'),
                  tooltip: l.aiEraseRedo,
                  icon: const Icon(Icons.redo),
                  onPressed: _undone.isEmpty || _busy ? null : _redo,
                ),
              ],
            ),
            IconButton(
              key: const ValueKey('ai.erase.clear'),
              tooltip: l.aiEraseClearAll,
              icon: const Icon(Icons.layers_clear_outlined),
              onPressed: _strokes.isEmpty || _busy ? null : _clear,
            ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: switch ((png, size)) {
                  (final png?, final size?) => ZoomStage(
                    builder: (context, zoom) => Padding(
                      padding: const EdgeInsets.all(BcSpace.lg),
                      child: EraseCanvas(
                        png: png,
                        size: size,
                        strokes: [..._strokes, ?_current],
                        color: p.accent,
                        brush: _brush,
                        erasing: _erasing,
                        zoom: zoom,
                        enabled: !_busy,
                        onChanged: (s) => setState(() => _current = s),
                        onDone: _done,
                      ),
                    ),
                  ),
                  _ when _failed => Center(
                    child: Padding(
                      padding: const EdgeInsets.all(BcSpace.xxl),
                      child: KeepWordsText(
                        l.aiErrorPhoto,
                        key: const ValueKey('ai.erase.failed'),
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyLarge?.copyWith(color: p.textSecondary),
                      ),
                    ),
                  ),
                  _ => const Center(child: CircularProgressIndicator()),
                },
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(BcSpace.lg, 0, BcSpace.lg, BcSpace.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    KeepWordsText(
                      l.aiEraseHint,
                      style: theme.textTheme.bodySmall?.copyWith(color: p.textSecondary),
                    ),
                    const SizedBox(height: BcSpace.xs),
                    _tools(l),
                    const SizedBox(height: BcSpace.xs),
                    FilledButton(
                      key: const ValueKey('ai.erase.send'),
                      // 칠하기 전엔 흐리게 (위 안내가 할 일을 말한다). 알림 띄우기는 버튼을 가려서 쓰지 않는다.
                      onPressed: png == null || _busy || !_painted
                          ? null
                          : () => unawaited(_send()),
                      child: _busy
                          ? const SizedBox.square(
                              dimension: BcSpace.lg,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(l.aiEraseSendButton),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// [칠하기][지우개] 와 붓 크기. 글자가 커서 한 줄이 빠듯하면 막대를 다음 줄로 내린다.
  Widget _tools(AppLocalizations l) {
    final chips = [
      for (final (id, erase, label) in [
        ('paint', false, l.aiErasePaint),
        ('rubber', true, l.aiEraseRubber),
      ])
        ChoiceChip(
          key: ValueKey('ai.erase.$id'),
          showCheckmark: false,
          label: Text(label),
          selected: _erasing == erase,
          onSelected: _busy ? null : (_) => setState(() => _erasing = erase),
        ),
    ];
    final slider = Slider(
      key: const ValueKey('ai.erase.brush'),
      value: _brush,
      min: _brushMin,
      max: _brushMax,
      semanticFormatterCallback: (_) => l.aiEraseBrush,
      onChanged: _busy ? null : (v) => setState(() => _brush = v),
    );
    if (MediaQuery.textScalerOf(context).scale(1) > 1.2) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(spacing: BcSpace.xs, children: chips),
          slider,
        ],
      );
    }
    return Row(
      spacing: BcSpace.xs,
      children: [
        ...chips,
        Expanded(child: slider),
      ],
    );
  }
}

/// 사진을 틀 안에 꽉 차게(비율 유지) 띄우고, 그 사진 위 좌표(0~1)로 칠을 받는다.
/// 두 번째 손가락이 닿으면 긋던 획을 버리고 확대에 양보한다 (zoom_stage.dart).
class EraseCanvas extends StatefulWidget {
  const new({
    super.key,
    required this.png,
    required this.size,
    required this.strokes,
    required this.color,
    required this.brush,
    required this.erasing,
    required this.zoom,
    required this.enabled,
    required this.onChanged,
    required this.onDone,
    this.painter,
  });

  final Uint8List png;
  final (int, int) size;
  final List<EraseStroke> strokes;
  final Color color;
  final double brush;
  final bool erasing;
  final ValueListenable<double> zoom;
  final bool enabled;

  /// 긋는 동안의 획 (null = 버렸다).
  final ValueChanged<EraseStroke?> onChanged;
  final ValueChanged<EraseStroke> onDone;

  /// 칠한 것을 보여 주는 법 (없으면 [color] 를 반투명으로).
  final CustomPainter? painter;

  @override
  State<EraseCanvas> createState() => _CanvasState();
}

class _CanvasState extends State<EraseCanvas> {
  /// 붓 크기를 바꾸면 가운데에 크기 고리를 잠깐 보여 준다.
  static const Duration _peek = BcMotion.toast;

  final _down = <int>{};
  EraseStroke? _stroke;
  Offset? _finger;
  Timer? _peekTimer;
  bool _peeking = false;

  @override
  void didUpdateWidget(EraseCanvas old) {
    super.didUpdateWidget(old);
    if (old.brush != widget.brush) {
      _peeking = true;
      _peekTimer?.cancel();
      _peekTimer = Timer(_peek, () {
        if (mounted) setState(() => _peeking = false);
      });
    }
  }

  @override
  void dispose() {
    _peekTimer?.cancel();
    super.dispose();
  }

  double get _width => widget.brush / widget.zoom.value;

  void _put(EraseStroke s) {
    _stroke = s;
    widget.onChanged(s);
  }

  void _start(PointerDownEvent e, Offset Function(Offset) norm) {
    _down.add(e.pointer);
    if (_down.length > 1) {
      _drop();
      return;
    }
    if (!widget.enabled) return;
    setState(() => _finger = e.localPosition);
    _put(EraseStroke([norm(e.localPosition)], _width, erase: widget.erasing));
  }

  void _move(PointerMoveEvent e, Offset Function(Offset) norm) {
    final s = _stroke;
    if (s == null || !mounted) return;
    setState(() => _finger = e.localPosition);
    _put(EraseStroke([...s.points, norm(e.localPosition)], s.width, erase: s.erase));
  }

  void _end(PointerEvent e) {
    _down.remove(e.pointer);
    final s = _stroke;
    _stroke = null;
    if (!mounted) return;
    setState(() => _finger = null);
    if (s != null) widget.onDone(s);
  }

  void _drop() {
    if (!mounted || _stroke == null) return;
    _stroke = null;
    setState(() => _finger = null);
    widget.onChanged(null);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final fitted = applyBoxFit(
        BoxFit.contain,
        Size(widget.size.$1.toDouble(), widget.size.$2.toDouble()),
        box.biggest,
      ).destination;
      final rect = Alignment.center.inscribe(fitted, Offset.zero & box.biggest);
      Offset norm(Offset local) =>
          Offset((local.dx / rect.width).clamp(0.0, 1.0), (local.dy / rect.height).clamp(0.0, 1.0));
      final ring = _finger ?? (_peeking ? rect.size.center(Offset.zero) : null);
      return Stack(
        children: [
          Positioned.fromRect(
            rect: rect,
            child: Listener(
              key: const ValueKey('ai.erase.canvas'),
              behavior: HitTestBehavior.opaque,
              onPointerDown: (e) => _start(e, norm),
              onPointerMove: (e) => _move(e, norm),
              onPointerUp: _end,
              onPointerCancel: (e) {
                _down.remove(e.pointer);
                _drop();
              },
              child: ClipRRect(
                borderRadius: BorderRadius.circular(BcRadius.md),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.memory(widget.png, fit: BoxFit.fill, gaplessPlayback: true),
                    CustomPaint(
                      key: const ValueKey('ai.erase.strokes'),
                      painter: widget.painter ?? _StrokePainter(widget.strokes, widget.color),
                      foregroundPainter: ring == null
                          ? null
                          : _RingPainter(
                              ring,
                              _width * rect.shortestSide / 2,
                              1 / widget.zoom.value,
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}

/// 붓 크기 고리: 어두운 선 위에 흰 선 (밝은 사진·어두운 사진 모두에서 보이게).
class _RingPainter extends CustomPainter {
  const new(this.at, this.radius, this.thin);

  final Offset at;
  final double radius;

  /// 확대해도 선 굵기는 그대로.
  final double thin;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()..style = PaintingStyle.stroke;
    canvas
      ..drawCircle(
        at,
        radius,
        line
          ..color = const Color(0x80000000)
          ..strokeWidth = 3 * thin,
      )
      ..drawCircle(
        at,
        radius,
        line
          ..color = const Color(0xFFFFFFFF)
          ..strokeWidth = 1.5 * thin,
      );
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.at != at || old.radius != radius || old.thin != thin;
}

class _StrokePainter extends CustomPainter {
  const new(this.strokes, this.color);

  final List<EraseStroke> strokes;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // 칠한 곳을 반투명 한 겹으로 (겹친 곳이 더 진해지지 않게 레이어로 모아 한 번에 섞는다). 지우개는 그 레이어만 걷는다.
    canvas.saveLayer(Offset.zero & size, Paint()..color = color.withValues(alpha: 0.45));
    paintEraseStrokes(
      canvas,
      strokes,
      size,
      Paint()..color = color,
      back: Paint()..blendMode = BlendMode.clear,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_StrokePainter old) => true;
}
