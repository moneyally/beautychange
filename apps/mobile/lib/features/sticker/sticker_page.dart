import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/storage/app_dirs.dart';
import 'package:beautychange/core/widgets/back_guard.dart';
import 'package:beautychange/core/widgets/bc_top_bar.dart';
import 'package:beautychange/core/widgets/keep_words.dart';
import 'package:beautychange/features/ai/ai_erase_page.dart';
import 'package:beautychange/features/ai/erase_mask.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:beautychange/features/editor/zoom_stage.dart';
import 'package:beautychange/features/id_photo/person_mask.dart';
import 'package:beautychange/features/sticker/cutout.dart';
import 'package:beautychange/features/sticker/my_stickers.dart';
import 'package:beautychange/features/sticker/subject_segmenter.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

typedef _Sticker = ({Uint8List png, int width, int height});

/// 내 사진에서 스티커 오려 내기 (ADR 0055). 열면 바로 오려 낸 모습이 보이고, 아쉬우면 [다듬기] 로 칠한다.
/// [사진에 붙이기] 를 누르면 만든 스티커의 이름으로 닫힌다. 전부 기기 안에서.
class StickerPage extends ConsumerStatefulWidget {
  const new({super.key, required this.photoPath});

  final String photoPath;

  /// 오려 낼 그림의 긴 변.
  static const longEdge = 1280;

  @override
  ConsumerState<StickerPage> createState() => _StickerPageState();
}

class _StickerPageState extends ConsumerState<StickerPage> {
  /// 붓 판에 깔 사진과 그 픽셀.
  Uint8List? _photo;
  Uint8List? _rgba;
  (int, int) _size = (0, 0);

  /// 기기가 찾은 것 (못 찾으면 null — 칠해서 고른다).
  PersonMask? _mask;

  /// 고르지 않은 곳을 어둡게 덮는 그림 (붓 화면).
  ui.Image? _veil;
  _Sticker? _made;
  bool _failed = false;
  bool _busy = true;

  /// 다 만든 것을 붙이는 중 — 곧 저절로 닫힌다. 이때 말고는 언제든 나갈 수 있다.
  bool _using = false;
  bool _saving = false;
  bool _border = true;
  bool _touching = false;
  bool _removing = false;
  double _brush = 0.06;
  final _strokes = <EraseStroke>[];
  EraseStroke? _current;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  @override
  void dispose() {
    _veil?.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    try {
      final photo = await decodePhoto(widget.photoPath, maxLongEdge: StickerPage.longEdge);
      try {
        _size = (photo.width, photo.height);
        _rgba = (await photo.toByteData())!.buffer.asUint8List();
        _photo = (await photo.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
        _mask = await ref.read(stickerSegmenterProvider).segment(photo);
      } finally {
        photo.dispose();
      }
      if (_mask case final m?) {
        final veil = await _veilOf(m);
        if (!mounted) return veil.dispose();
        _veil = veil;
      }
      if (mounted) await _cut();
    } on Object {
      if (mounted) {
        setState(() {
          _failed = true;
          _busy = false;
        });
      }
    }
  }

  Future<void> _cut() async {
    final empty = AppLocalizations.of(context).stickerNotFound;
    setState(() => _busy = true);
    final touch = _strokes.isEmpty ? null : await _touchMap();
    final made = await _make(_rgba!, _size.$1, _size.$2, _mask, touch, _border);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _made = made ?? _made;
      _touching = made == null;
    });
    if (made == null && _strokes.isNotEmpty) _say(empty);
  }

  /// 보낼 수 있는 값만 받는 함수에서 Isolate 를 연다 (live_photo.dart 참고).
  static Future<_Sticker?> _make(
    Uint8List rgba,
    int w,
    int h,
    PersonMask? mask,
    Uint8List? touch,
    bool border,
  ) => Isolate.run(() {
    final c = cutSticker(rgba, w, h, mask: mask, touch: touch, border: border);
    if (c == null) return null;
    final image = img.Image.fromBytes(
      width: c.width,
      height: c.height,
      bytes: c.rgba.buffer,
      numChannels: 4,
    );
    return (png: img.encodePng(image), width: c.width, height: c.height);
  });

  /// 붓 자국 → 화소마다 더하기(255)·그대로(128)·빼기(0).
  Future<Uint8List> _touchMap() async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final size = Size(_size.$1.toDouble(), _size.$2.toDouble());
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF808080));
    paintEraseStrokes(
      canvas,
      _strokes,
      size,
      Paint()..color = const Color(0xFFFFFFFF),
      back: Paint()..color = const Color(0xFF000000),
    );
    final picture = recorder.endRecording();
    final image = await picture.toImage(_size.$1, _size.$2);
    picture.dispose();
    try {
      final px = (await image.toByteData())!.buffer.asUint8List();
      return Uint8List.fromList([for (var i = 0; i < px.length; i += 4) px[i]]);
    } finally {
      image.dispose();
    }
  }

  static Future<ui.Image> _veilOf(PersonMask m) {
    final px = Uint8List(m.width * m.height * 4);
    for (var i = 0; i < m.values.length; i++) {
      px[i * 4 + 3] = 255 - m.values[i];
    }
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(px, m.width, m.height, ui.PixelFormat.rgba8888, done.complete);
    return done.future;
  }

  void _say(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _use() async {
    final s = _made;
    if (s == null || _busy) return;
    setState(() => _busy = _using = true);
    try {
      final id = await ref.read(myStickersProvider).add(s.png, s.width, s.height);
      if (mounted) context.pop(id);
    } on FileSystemException {
      if (!mounted) return;
      setState(() => _busy = _using = false);
      _say(AppLocalizations.of(context).aiSaveFailedToast);
    }
  }

  /// 투명 PNG 를 잠깐 파일로 만들어 [then] 에 넘기고 지운다.
  Future<bool> _withFile(Future<void> Function(String path) then) async {
    final dir = await Directory.systemTemp.createTemp('bc_sticker');
    try {
      final f = File('${dir.path}/sticker_${DateTime.now().millisecondsSinceEpoch}.png');
      await f.writeAsBytes(_made!.png, flush: true);
      await then(f.path);
      return true;
    } on Object {
      return false;
    } finally {
      await dir.delete(recursive: true).catchError((Object _) => dir);
    }
  }

  Future<void> _save() async {
    // 연달아 누르면 같은 것이 두 장 들어간다.
    if (_saving) return;
    _saving = true;
    final l = AppLocalizations.of(context);
    final ok = await _withFile((p) => ref.read(mediaLibraryProvider).save(p, album: l.appName));
    _saving = false;
    if (mounted) _say(ok ? l.stickerSaved : l.aiSaveFailedToast);
  }

  /// 공유 창이 파일을 나중에 읽을 수 있어 앱 폴더의 결과 자리에 두고 지우지 않는다 ('임시 파일 지우기' 가 치운다).
  Future<void> _share() async {
    final l = AppLocalizations.of(context);
    try {
      final path = await ref.read(stickerShareFileProvider)(_made!.png);
      await ref.read(sharerProvider).share(path);
    } on Object {
      if (mounted) _say(l.aiShareFailedToast);
    }
  }

  Future<void> _askLeave() async {
    if (_using) return;
    if (await confirmLeave(context) && mounted) context.popOrHome();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final ready = _made != null && !_touching;
    return BackGuard(
      // 칠한 것이 있으면 묻고 나간다.
      canPop: _strokes.isEmpty && !_using,
      onBack: () => unawaited(_askLeave()),
      child: Scaffold(
        appBar: BcTopBar(
          title: l.stickerTitle,
          actions: [
            if (_touching)
              IconButton(
                key: const ValueKey('sticker.undo'),
                tooltip: l.aiEraseUndo,
                icon: const Icon(Icons.undo),
                onPressed: _strokes.isEmpty || _busy ? null : () => setState(_strokes.removeLast),
              )
            else if (ready) ...[
              IconButton(
                key: const ValueKey('sticker.share'),
                tooltip: l.stickerShare,
                icon: const Icon(Icons.ios_share),
                onPressed: _busy ? null : () => unawaited(_share()),
              ),
              BcSaveButton(
                key: const ValueKey('sticker.save'),
                label: l.commonSave,
                onPressed: _busy ? null : () => unawaited(_save()),
              ),
            ],
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(child: _stage(l)),
              if (!_failed && _photo != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    BcSpace.lg,
                    BcSpace.sm,
                    BcSpace.lg,
                    BcSpace.md,
                  ),
                  child: _touching ? _brushBar(l) : _doneBar(l),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _stage(AppLocalizations l) {
    final p = BcTheme.of(context);
    final style = Theme.of(context).textTheme.bodyLarge?.copyWith(color: p.textSecondary);
    if (_failed) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(BcSpace.xxl),
          child: KeepWordsText(
            l.aiErrorPhoto,
            key: const ValueKey('sticker.failed'),
            textAlign: TextAlign.center,
            style: style,
          ),
        ),
      );
    }
    if (_touching) {
      return ZoomStage(
        builder: (context, zoom) => Padding(
          padding: const EdgeInsets.all(BcSpace.lg),
          child: EraseCanvas(
            png: _photo!,
            size: _size,
            strokes: const [],
            color: p.accent,
            brush: _brush,
            erasing: _removing,
            zoom: zoom,
            enabled: !_busy,
            onChanged: (s) => setState(() => _current = s),
            onDone: (s) => setState(() {
              _strokes.add(s);
              _current = null;
            }),
            painter: _VeilPainter(_veil, [..._strokes, ?_current]),
          ),
        ),
      );
    }
    return Stack(
      alignment: Alignment.center,
      children: [
        if (_made case final s?)
          Padding(
            padding: const EdgeInsets.all(BcSpace.xl),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(BcRadius.lg),
              child: CustomPaint(
                painter: _Checker(p.surface, p.surfaceRaised),
                child: Padding(
                  padding: const EdgeInsets.all(BcSpace.lg),
                  child: Image.memory(
                    s.png,
                    key: const ValueKey('sticker.made'),
                    semanticLabel: l.stickerMine,
                    gaplessPlayback: true,
                    fit: BoxFit.contain,
                  ),
                ),
              ),
            ),
          ),
        if (_busy)
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(),
              if (_made == null) ...[
                const SizedBox(height: BcSpace.lg),
                Text(l.stickerCutting, style: style),
              ],
            ],
          ),
      ],
    );
  }

  Widget _doneBar(AppLocalizations l) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          TextButton.icon(
            key: const ValueKey('sticker.touch'),
            onPressed: _busy ? null : () => setState(() => _touching = true),
            icon: const Icon(Icons.brush_outlined),
            label: Text(l.stickerTouchUp),
          ),
          FilterChip(
            key: const ValueKey('sticker.border'),
            label: Text(l.stickerBorder),
            selected: _border,
            onSelected: _busy
                ? null
                : (on) {
                    _border = on;
                    unawaited(_cut());
                  },
          ),
        ],
      ),
      const SizedBox(height: BcSpace.xs),
      FilledButton(
        key: const ValueKey('sticker.use'),
        onPressed: _made == null || _busy ? null : () => unawaited(_use()),
        child: Text(l.stickerUse),
      ),
    ],
  );

  Widget _brushBar(AppLocalizations l) {
    final any = _mask != null || _strokes.any((s) => !s.erase);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KeepWordsText(
          _mask == null ? l.stickerNotFound : l.stickerTouchHint,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: BcTheme.of(context).textSecondary),
        ),
        const SizedBox(height: BcSpace.xs),
        Row(
          spacing: BcSpace.xs,
          children: [
            for (final (id, off, label) in [
              ('add', false, l.stickerAdd),
              ('remove', true, l.stickerRemove),
            ])
              ChoiceChip(
                key: ValueKey('sticker.brush.$id'),
                showCheckmark: false,
                label: Text(
                  label,
                  textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
                ),
                selected: _removing == off,
                onSelected: _busy ? null : (_) => setState(() => _removing = off),
              ),
            Expanded(
              child: Slider(
                key: const ValueKey('sticker.brush.size'),
                value: _brush,
                min: 0.015,
                max: 0.16,
                semanticFormatterCallback: (_) => l.aiEraseBrush,
                onChanged: _busy ? null : (v) => setState(() => _brush = v),
              ),
            ),
          ],
        ),
        const SizedBox(height: BcSpace.xs),
        FilledButton(
          key: const ValueKey('sticker.cut'),
          onPressed: _busy || !any ? null : () => unawaited(_cut()),
          child: _busy
              ? const SizedBox.square(
                  dimension: BcSpace.lg,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(l.stickerTouchDone),
        ),
      ],
    );
  }
}

/// 공유할 스티커 파일 (내보낸 결과 폴더 — '임시 파일 지우기' 가 치운다). 시험은 바꿔 끼운다.
final stickerShareFileProvider = Provider<Future<String> Function(Uint8List png)>(
  (ref) => (png) async {
    final dir = await (await ref.read(appDirsProvider.future)).exports;
    final f = File('${dir.path}/sticker_${DateTime.now().millisecondsSinceEpoch}.png');
    await f.writeAsBytes(png, flush: true);
    return f.path;
  },
);

/// 고르지 않은 곳을 어둡게. 더하기는 걷고, 빼기는 덮는다.
class _VeilPainter extends CustomPainter {
  const new(this.veil, this.strokes);

  final ui.Image? veil;
  final List<EraseStroke> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    final all = Offset.zero & size;
    const black = Color(0xFF000000);
    canvas.saveLayer(all, Paint()..color = const Color(0x99000000));
    if (veil case final v?) {
      canvas.drawImageRect(
        v,
        Rect.fromLTWH(0, 0, v.width.toDouble(), v.height.toDouble()),
        all,
        Paint()..filterQuality = FilterQuality.medium,
      );
    } else {
      canvas.drawRect(all, Paint()..color = black);
    }
    paintEraseStrokes(
      canvas,
      strokes,
      size,
      Paint()..blendMode = BlendMode.clear,
      back: Paint()..color = black,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_VeilPainter old) => true;
}

/// 투명한 곳을 보여 주는 바둑판.
class _Checker extends CustomPainter {
  const new(this.a, this.b);

  final Color a;
  final Color b;

  @override
  void paint(Canvas canvas, Size size) {
    const cell = BcSpace.md;
    canvas.drawRect(Offset.zero & size, Paint()..color = a);
    final ink = Paint()..color = b;
    for (var y = 0; y * cell < size.height; y++) {
      for (var x = y.isEven ? 0 : 1; x * cell < size.width; x += 2) {
        canvas.drawRect(Rect.fromLTWH(x * cell, y * cell, cell, cell), ink);
      }
    }
  }

  @override
  bool shouldRepaint(_Checker old) => old.a != a || old.b != b;
}
