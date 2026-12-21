import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/widgets/keep_words.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_copy.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:beautychange/features/ai/ai_template_page.dart';
import 'package:beautychange/features/ai/ai_upload.dart';
import 'package:beautychange/features/ai/erase_mask.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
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
  List<Offset>? _current;

  /// 사진 짧은 변에 대한 붓 굵기.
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

  void _start(Offset p) => setState(() => _current = [p]);

  void _move(Offset p) => setState(() => _current?.add(p));

  void _end() {
    final line = _current;
    if (line == null || line.isEmpty) return;
    _changed(() {
      _strokes.add(EraseStroke(List.unmodifiable(line), _brush));
      _current = null;
    });
  }

  Future<void> _send() async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final png = _png;
    final size = _size;
    final t = ref.read(aiEraseProvider);
    if (_busy || png == null || size == null || t == null || _strokes.isEmpty) return;
    if (!await ensureAiConsent(context, ref, t.id) || !mounted) return;
    setState(() => _busy = true);
    ref.read(analyticsProvider).aiJobStart(typeValue: t.id);
    try {
      final mask = await renderEraseMask(_strokes, size.$1, size.$2);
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
      // 뒤로 가면 AI 탭으로 (붓 화면에 다시 서지 않게).
      context.pushReplacement(Routes.aiJobWith(job.id));
    } on Object catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(aiProblemText(l, aiProblemOf(e)))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final theme = Theme.of(context);
    final png = _png;
    final size = _size;
    return Scaffold(
      appBar: AppBar(
        title: Text(l.aiEraseTitle),
        actions: [
          IconButton(
            key: const ValueKey('ai.erase.undo'),
            tooltip: l.aiEraseUndo,
            icon: const Icon(Icons.undo),
            onPressed: _strokes.isEmpty || _busy ? null : () => _changed(_strokes.removeLast),
          ),
          IconButton(
            key: const ValueKey('ai.erase.clear'),
            tooltip: l.aiEraseClearAll,
            icon: const Icon(Icons.layers_clear_outlined),
            onPressed: _strokes.isEmpty || _busy ? null : () => _changed(_strokes.clear),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: switch ((png, size)) {
                (final png?, final size?) => Padding(
                  padding: const EdgeInsets.all(BcSpace.lg),
                  child: _Canvas(
                    png: png,
                    size: size,
                    strokes: _strokes,
                    current: _current == null ? null : EraseStroke(_current!, _brush),
                    color: p.accent,
                    onStart: _busy ? null : _start,
                    onMove: _move,
                    onEnd: _end,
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
                  Row(
                    children: [
                      Tooltip(
                        message: l.aiEraseBrush,
                        child: Icon(Icons.brush_outlined, color: p.textSecondary),
                      ),
                      Expanded(
                        child: Slider(
                          key: const ValueKey('ai.erase.brush'),
                          value: _brush,
                          min: _brushMin,
                          max: _brushMax,
                          semanticFormatterCallback: (_) => l.aiEraseBrush,
                          onChanged: _busy ? null : (v) => setState(() => _brush = v),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: BcSpace.xs),
                  FilledButton(
                    key: const ValueKey('ai.erase.send'),
                    // 칠하기 전엔 흐리게 (위 안내가 할 일을 말한다). 알림 띄우기는 버튼을 가려서 쓰지 않는다.
                    onPressed: png == null || _busy || _strokes.isEmpty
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
    );
  }
}

/// 사진을 틀 안에 꽉 차게(비율 유지) 띄우고, 그 사진 위 좌표(0~1)로 칠을 받는다.
class _Canvas extends StatelessWidget {
  const new({
    required this.png,
    required this.size,
    required this.strokes,
    required this.current,
    required this.color,
    required this.onStart,
    required this.onMove,
    required this.onEnd,
  });

  final Uint8List png;
  final (int, int) size;
  final List<EraseStroke> strokes;
  final EraseStroke? current;
  final Color color;
  final ValueChanged<Offset>? onStart;
  final ValueChanged<Offset> onMove;
  final VoidCallback onEnd;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final fitted = applyBoxFit(
        BoxFit.contain,
        Size(size.$1.toDouble(), size.$2.toDouble()),
        box.biggest,
      ).destination;
      final rect = Alignment.center.inscribe(fitted, Offset.zero & box.biggest);
      Offset norm(Offset local) =>
          Offset((local.dx / rect.width).clamp(0.0, 1.0), (local.dy / rect.height).clamp(0.0, 1.0));
      return Stack(
        children: [
          Positioned.fromRect(
            rect: rect,
            child: GestureDetector(
              key: const ValueKey('ai.erase.canvas'),
              behavior: HitTestBehavior.opaque,
              onPanStart: onStart == null ? null : (d) => onStart!(norm(d.localPosition)),
              onPanUpdate: onStart == null ? null : (d) => onMove(norm(d.localPosition)),
              onPanEnd: onStart == null ? null : (_) => onEnd(),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(BcRadius.md),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.memory(png, fit: BoxFit.fill, gaplessPlayback: true),
                    CustomPaint(painter: _StrokePainter([...strokes, ?current], color)),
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

class _StrokePainter extends CustomPainter {
  const new(this.strokes, this.color);

  final List<EraseStroke> strokes;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // 칠한 곳을 반투명 장미빛 한 겹으로 (겹친 곳이 더 진해지지 않게 레이어로 모아 한 번에 섞는다).
    canvas.saveLayer(Offset.zero & size, Paint()..color = color.withValues(alpha: 0.45));
    paintEraseStrokes(canvas, strokes, size, Paint()..color = color);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_StrokePainter old) => true;
}
