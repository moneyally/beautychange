import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/l10n/id_photo_labels.g.dart';
import 'package:beautychange/core/permissions/permission_flow.dart';
import 'package:beautychange/core/widgets/bc_top_bar.dart';
import 'package:beautychange/core/widgets/keep_words.dart';
import 'package:beautychange/core/widgets/photo_pick.dart';
import 'package:beautychange/features/id_photo/id_photo_maker.dart';
import 'package:beautychange/features/id_photo/id_photo_page.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// 증명사진 2단계: 얼굴이 규격 자리에 맞춰진 채 열리고, 용도가 허락한 것만 고른다.
class IdPhotoEditPage extends ConsumerStatefulWidget {
  const new({super.key, required this.specId, required this.sourcePath, this.fromAi = false});

  final String specId;
  final String sourcePath;

  /// AI 가 만든 사진. 고른 배경을 덮지 않고, 또 만들자고 권하지 않는다.
  final bool fromAi;

  @override
  ConsumerState<IdPhotoEditPage> createState() => _IdPhotoEditPageState();
}

enum _Load { working, ready, noFace }

class _IdPhotoEditPageState extends ConsumerState<IdPhotoEditPage> {
  late final IdPhotoMaker _maker = ref.read(idPhotoMakerProvider);
  late IdPhotoSpec _spec = builtInIdPhotos.firstWhere(
    (s) => s.id == widget.specId,
    orElse: () => builtInIdPhotos.first,
  );

  _Load _load = _Load.working;
  IdSubject? _subject;
  IdCrop? _crop;
  ui.Image? _whole;
  IdBackground? _background;

  late IdBackdrop _backdrop = widget.fromAi ? IdBackdrop.original : IdBackdrop.white;
  int _retouch = 0;
  int _dpi = idPhotoDpis.first;
  int _maxKb = 0;
  bool _saving = false;

  /// 늦게 온 옛 그림이 새 그림을 덮지 않게.
  int _turn = 0;

  bool get _free => _spec.edit == IdPhotoEdit.full;
  bool get _canReplace => _free && _subject?.mask != null;
  IdBackdrop get _shown => _canReplace ? _backdrop : IdBackdrop.original;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  @override
  void dispose() {
    _whole?.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    IdSubject? s;
    try {
      s = await _maker.open(widget.sourcePath);
    } on Object {
      s = null;
    }
    if (!mounted) return;
    if (s == null) {
      setState(() => _load = _Load.noFace);
      return;
    }
    _subject = s;
    _crop = _auto(s);
    await _repaint();
    if (mounted) setState(() => _load = _Load.ready);
  }

  IdCrop _auto(IdSubject s) => s.autoCrop(_spec, _shown);

  /// 보정·배경이 바뀌면 전체 그림을 다시 만든다. 자르기만 바뀌면 안 부른다.
  Future<void> _repaint() async {
    final s = _subject!;
    final mine = ++_turn;
    try {
      final path = await _maker.retouched(s.path, _free ? _retouch : 0);
      final image = await _maker.compose(s, path, _shown);
      if (!mounted || mine != _turn) {
        image.dispose();
        return;
      }
      setState(() {
        _whole?.dispose();
        _whole = image;
      });
    } on Object {
      // 못 만들면 앞 그림을 그대로 둔다.
    }
    if (!_free) unawaited(_measure());
  }

  Future<void> _measure() async {
    final bg = await _maker.background(_subject!, _crop!);
    if (mounted) setState(() => _background = bg);
  }

  void _pickSpec(IdPhotoSpec s) => setState(() {
    _spec = s;
    _crop = _auto(_subject!);
  });

  void _pickBackdrop(IdBackdrop b) {
    setState(() {
      _backdrop = b;
      _crop = _auto(_subject!);
    });
    unawaited(_repaint());
  }

  IdCrop? _from;

  void _move(ScaleUpdateDetails d, double boxH) {
    final s = _subject!;
    final from = _from!;
    final auto = _auto(s);
    // 자동 자리의 절반~두 배까지만 (그 밖은 증명사진이 아니다).
    final h = (from.height / d.scale).clamp(auto.height * 0.6, auto.height * 1.8);
    final w = h * _spec.aspect;
    final k = h / boxH;
    final cx = from.left + from.width / 2;
    final cy = from.top + from.height / 2;
    final moved = IdCrop(cx - w / 2 - _pan.dx * k, cy - h / 2 - _pan.dy * k, w, h);
    setState(() => _crop = s.fit(_spec, _shown, moved));
  }

  Offset _pan = Offset.zero;

  Set<IdPhotoIssue> get _issues => checkIdPhoto(
    _spec,
    crop: _crop!,
    head: _subject!.head,
    dpi: _dpi,
    background: _background,
    yaw: _subject!.turn,
  );

  Future<void> _save({required bool sheet}) async {
    if (_saving) return;
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final permission = await ensurePermission(context, ref, PermissionKind.photosAdd);
    if (!mounted) return;
    setState(() => _saving = true);
    final result = await _maker.save(
      _subject!,
      _spec,
      _crop!,
      backdrop: _shown,
      dpi: _dpi,
      maxKb: _maxKb,
      retouch: _retouch,
      sheet: sheet,
      toLibrary: permission.usable,
      album: l.appName,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(switch (result) {
            IdSaved(inLibrary: true, :final bytes) => l.idPhotoSavedToast((bytes / 1024).ceil()),
            IdSaved() || IdSaveFailed() => l.idPhotoSaveFailed,
            IdTooBig() => l.idPhotoTooBig,
          }),
        ),
      );
  }

  Future<void> _another() async {
    final path = (await pickPhotos(context, ref)).firstOrNull;
    if (path == null || !mounted) return;
    context.pushReplacement(Routes.idPhotoWith(spec: _spec.id, source: path));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: BcTopBar(title: idPhotoLabel(l, _spec.id)),
      body: switch (_load) {
        _Load.working => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: BcSpace.md),
              Text(l.idPhotoFinding, style: theme.textTheme.bodyMedium),
            ],
          ),
        ),
        _Load.noFace => Center(
          child: Padding(
            padding: const EdgeInsets.all(BcSpace.xxl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                KeepWordsText(
                  l.idPhotoNoFace,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyLarge,
                ),
                const SizedBox(height: BcSpace.lg),
                FilledButton(onPressed: _another, child: Text(l.idPhotoPickAnother)),
              ],
            ),
          ),
        ),
        _Load.ready => _ready(context),
      },
    );
  }

  Widget _ready(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final p = BcTheme.of(context);
    final issues = _issues;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(BcSpace.lg, BcSpace.sm, BcSpace.lg, BcSpace.lg),
            children: [
              _preview(context),
              const SizedBox(height: BcSpace.xs),
              Text(
                l.idPhotoMoveHint,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(color: p.textSecondary),
              ),
              if (!_free) ...[
                const SizedBox(height: BcSpace.md),
                _Checks(issues: issues, knowsBackground: _background != null),
              ] else
                // 자유 용도는 걸린 것만 알린다.
                for (final (issue, text) in [
                  (IdPhotoIssue.headTooBig, l.idPhotoIssueHeadBig),
                  (IdPhotoIssue.lowDetail, l.idPhotoIssueDetail),
                ])
                  if (issues.contains(issue))
                    Padding(
                      padding: const EdgeInsets.only(top: BcSpace.md),
                      child: _Line(ok: false, text: text),
                    ),
              if (_free && !widget.fromAi && ref.watch(idPhotoAiProvider))
                _AiOffer(
                  tilted: issues.contains(IdPhotoIssue.notFacing),
                  onTap: () => unawaited(
                    context.push(
                      Routes.aiTemplateWith(
                        idPhotoAiTemplate,
                        photo: widget.sourcePath,
                        idSpec: _spec.id,
                      ),
                    ),
                  ),
                ),
              _Options(
                title: l.idPhotoSize,
                children: [
                  for (final s in builtInIdPhotos)
                    if (s.section == _spec.section)
                      ChoiceChip(
                        key: ValueKey('idPhoto.size.${s.id}'),
                        label: Text(idPhotoLabel(l, s.id)),
                        selected: s.id == _spec.id,
                        onSelected: (_) => _pickSpec(s),
                      ),
                ],
              ),
              if (_free && !_canReplace)
                _Options(
                  title: l.idPhotoBackdrop,
                  children: [Text(l.idPhotoNoBackdrop, key: const ValueKey('idPhoto.noBackdrop'))],
                ),
              if (_canReplace)
                _Options(
                  title: l.idPhotoBackdrop,
                  children: [
                    for (final b in IdBackdrop.values)
                      ChoiceChip(
                        key: ValueKey('idPhoto.backdrop.${b.name}'),
                        // 고른 표시는 테두리·체크 대신 색 동그라미를 그대로 두고 칩 색으로 (동그라미가 가려지지 않게).
                        showCheckmark: b.color == null,
                        avatar: b.color == null
                            ? null
                            : Container(
                                key: ValueKey('idPhoto.swatch.${b.name}'),
                                width: BcSpace.xl,
                                height: BcSpace.xl,
                                decoration: BoxDecoration(
                                  color: Color(0xFF000000 | b.color!),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: b == _backdrop ? p.accent : p.border,
                                    width: b == _backdrop ? 2 : 1,
                                  ),
                                ),
                              ),
                        label: Text(switch (b) {
                          IdBackdrop.white => l.idPhotoBackdropWhite,
                          IdBackdrop.gray => l.idPhotoBackdropGray,
                          IdBackdrop.sky => l.idPhotoBackdropSky,
                          IdBackdrop.pink => l.idPhotoBackdropPink,
                          IdBackdrop.original => l.idPhotoBackdropOriginal,
                        }),
                        selected: b == _backdrop,
                        onSelected: (_) => _pickBackdrop(b),
                      ),
                  ],
                ),
              if (_free)
                _Options(
                  title: l.idPhotoRetouch,
                  children: [
                    for (final (amount, label) in [
                      (0, l.idPhotoRetouchNone),
                      (30, l.idPhotoRetouchLight),
                      (60, l.idPhotoRetouchMore),
                    ])
                      ChoiceChip(
                        key: ValueKey('idPhoto.retouch.$amount'),
                        label: Text(label),
                        selected: amount == _retouch,
                        onSelected: (_) {
                          setState(() => _retouch = amount);
                          unawaited(_repaint());
                        },
                      ),
                  ],
                ),
              _Options(
                title: l.idPhotoQuality,
                children: [
                  for (final dpi in idPhotoDpis)
                    ChoiceChip(
                      key: ValueKey('idPhoto.dpi.$dpi'),
                      label: Text(
                        '${dpi == idPhotoDpis.first ? l.idPhotoQualityNormal : l.idPhotoQualityHigh}'
                        ' · ${_spec.pixels(dpi).width}×${_spec.pixels(dpi).height}',
                      ),
                      selected: dpi == _dpi,
                      // 원본이 모자라면 못 고르게: 늘려 봐야 흐리기만 하다.
                      onSelected: dpi == idPhotoDpis.first || enoughDetail(_spec, _crop!, dpi)
                          ? (_) => setState(() => _dpi = dpi)
                          : null,
                    ),
                ],
              ),
              _Options(
                title: l.idPhotoFileSize,
                children: [
                  for (final kb in idPhotoFileKb)
                    ChoiceChip(
                      key: ValueKey('idPhoto.kb.$kb'),
                      label: Text(kb == 0 ? l.idPhotoFileSizeAny : l.idPhotoFileSizeMax(kb)),
                      selected: kb == _maxKb,
                      onSelected: (_) => setState(() => _maxKb = kb),
                    ),
                ],
              ),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(BcSpace.lg, BcSpace.sm, BcSpace.lg, BcSpace.lg),
            child: Row(
              spacing: BcSpace.md,
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: const ValueKey('idPhoto.sheet'),
                    onPressed: _saving ? null : () => _save(sheet: true),
                    child: Text(l.idPhotoSheetButton),
                  ),
                ),
                Expanded(
                  child: FilledButton(
                    key: const ValueKey('idPhoto.save'),
                    onPressed: _saving ? null : () => _save(sheet: false),
                    child: _saving
                        ? const SizedBox.square(
                            dimension: BcSpace.xl,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(l.idPhotoSaveButton),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _preview(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        final maxH = math.min(MediaQuery.sizeOf(context).height * 0.42, 420);
        final h = math.min(maxH, box.maxWidth / _spec.aspect).toDouble();
        final size = Size(h * _spec.aspect, h);
        final whole = _whole;
        final media = MediaQuery.of(context);
        return Center(
          child: Semantics(
            image: true,
            label: l.idPhotoPreview,
            // 옮기기는 넘기기보다 두 배 멀리 끌어야 알아본다 → 위아래로 끌면 목록이 먼저 가져간다.
            // 반으로 줄여 같은 거리에서 알아보게 하면 안쪽인 사진이 이긴다.
            child: MediaQuery(
              data: media.copyWith(
                gestureSettings: DeviceGestureSettings(
                  touchSlop: (media.gestureSettings.touchSlop ?? kTouchSlop) / 2,
                ),
              ),
              child: GestureDetector(
                key: const ValueKey('idPhoto.preview'),
                onScaleStart: (_) {
                  _from = _crop;
                  _pan = Offset.zero;
                },
                onScaleUpdate: (d) {
                  _pan += d.focalPointDelta;
                  _move(d, h);
                },
                onScaleEnd: (_) {
                  if (!_free) unawaited(_measure());
                },
                onDoubleTap: () => setState(() => _crop = _auto(_subject!)),
                child: Container(
                  width: size.width,
                  height: size.height,
                  decoration: BoxDecoration(border: Border.all(color: p.border)),
                  child: whole == null
                      ? null
                      : CustomPaint(
                          painter: _Preview(
                            whole: whole,
                            subject: _subject!,
                            crop: _crop!,
                            backdrop: _shown,
                            guide: p.accent,
                          ),
                        ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Preview extends CustomPainter {
  const new({
    required this.whole,
    required this.subject,
    required this.crop,
    required this.backdrop,
    required this.guide,
  });

  final ui.Image whole;
  final IdSubject subject;
  final IdCrop crop;
  final IdBackdrop backdrop;
  final Color guide;

  @override
  void paint(Canvas canvas, Size size) {
    paintIdPhoto(canvas, size, whole, subject, crop, backdrop);
    // 정수리·턱 안내선 (저장에는 안 들어간다). 가장자리에만 짧게 — 얼굴을 가리지 않는다.
    final line = Paint()
      ..color = guide
      ..strokeWidth = 2;
    final mark = size.width * 0.12;
    for (final y in [subject.head.crownY, subject.head.chinY]) {
      final dy = (y - crop.top) / crop.height * size.height;
      if (dy < 0 || dy > size.height) continue;
      canvas
        ..drawLine(Offset(0, dy), Offset(mark, dy), line)
        ..drawLine(Offset(size.width - mark, dy), Offset(size.width, dy), line);
    }
  }

  @override
  bool shouldRepaint(_Preview old) =>
      old.whole != whole || old.crop != crop || old.backdrop != backdrop || old.guide != guide;
}

class _Options extends StatelessWidget {
  const new({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: BcSpace.lg),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: BcSpace.sm),
        Wrap(spacing: BcSpace.sm, runSpacing: BcSpace.sm, children: children),
      ],
    ),
  );
}

/// 이력서·프로필만: AI 로 정면 사진을 새로 만들러 가는 칸. 자르기로는 기운 고개를 바로잡지 못한다.
class _AiOffer extends StatelessWidget {
  const new({required this.tilted, required this.onTap});

  final bool tilted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    const key = ValueKey('idPhoto.aiMake');
    final label = Text(l.idPhotoAiButton);
    return Padding(
      padding: const EdgeInsets.only(top: BcSpace.lg),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(BcRadius.lg),
        ),
        child: Padding(
          padding: const EdgeInsets.all(BcSpace.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              KeepWordsText(
                tilted ? l.idPhotoAiTilted : l.idPhotoAiOffer,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: BcSpace.md),
              // 정면 사진이면 저장이 먼저다 → 덜 튀게.
              if (tilted)
                FilledButton(key: key, onPressed: onTap, child: label)
              else
                OutlinedButton(key: key, onPressed: onTap, child: label),
            ],
          ),
        ),
      ),
    );
  }
}

/// 제출용 규격 검사 결과. 걸린 것은 할 수 있는 일을 말한다.
class _Checks extends StatelessWidget {
  const new({required this.issues, required this.knowsBackground});

  final Set<IdPhotoIssue> issues;
  final bool knowsBackground;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final small = issues.contains(IdPhotoIssue.headTooSmall);
    final big = issues.contains(IdPhotoIssue.headTooBig);
    final tinted = issues.contains(IdPhotoIssue.backgroundNotWhite);
    final uneven = issues.contains(IdPhotoIssue.backgroundUneven);
    final turned = issues.contains(IdPhotoIssue.notFacing);
    final low = issues.contains(IdPhotoIssue.lowDetail);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: BcSpace.xs,
      children: [
        _Line(
          ok: !small && !big,
          text: big
              ? l.idPhotoIssueHeadBig
              : small
              ? l.idPhotoIssueHeadSmall
              : l.idPhotoOkHead,
        ),
        if (knowsBackground)
          _Line(
            ok: !tinted && !uneven,
            text: tinted
                ? l.idPhotoIssueBackground
                : uneven
                ? l.idPhotoIssueShadow
                : l.idPhotoOkBackground,
          ),
        _Line(ok: !turned, text: turned ? l.idPhotoIssueTurned : l.idPhotoOkFacing),
        _Line(ok: !low, text: low ? l.idPhotoIssueDetail : l.idPhotoOkDetail),
        KeepWordsText(
          l.idPhotoOfficialNote,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: BcTheme.of(context).textSecondary),
        ),
      ],
    );
  }
}

class _Line extends StatelessWidget {
  const new({required this.ok, required this.text});

  final bool ok;
  final String text;

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          ok ? Icons.check_circle_outline : Icons.info_outline,
          size: BcSpace.xl,
          color: ok ? p.success : p.warning,
        ),
        const SizedBox(width: BcSpace.sm),
        Expanded(child: KeepWordsText(text, style: Theme.of(context).textTheme.bodyMedium)),
      ],
    );
  }
}
