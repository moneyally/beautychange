import 'dart:async';
import 'dart:ui' as ui;

import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:beautychange/features/editor/live/per_face.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// 여러 명 사진에서 고칠 사람 고르기 (ADR 0037): [모두] + 얼굴 동그라미들 (사진 속 왼쪽부터).
/// 사진에서 얼굴을 눌러도 같은 일을 한다 (editor_page 미리보기).
class FacePicker extends StatefulWidget {
  const new({
    super.key,
    required this.sourcePath,
    required this.faces,
    required this.selected,
    required this.onPick,
  });

  final String sourcePath;
  final List<FaceGeometry> faces;

  /// 고른 얼굴 번호 (faceIdOf). null = 모두.
  final int? selected;

  /// null = 모두.
  final ValueChanged<FaceGeometry?> onPick;

  @override
  State<FacePicker> createState() => _FacePickerState();
}

class _FacePickerState extends State<FacePicker> {
  ui.Image? _photo;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(FacePicker old) {
    super.didUpdateWidget(old);
    if (old.sourcePath != widget.sourcePath) unawaited(_load());
  }

  /// 동그라미에 넣을 얼굴 그림. 못 풀면 동그라미에 사람 모양 아이콘이 남는다.
  Future<void> _load() async {
    final path = widget.sourcePath;
    try {
      final image = await decodePhoto(path, maxLongEdge: LivePhoto.previewLongEdge);
      if (!mounted || path != widget.sourcePath) {
        image.dispose();
        return;
      }
      setState(() {
        _photo?.dispose();
        _photo = image;
      });
    } on Object {
      return;
    }
  }

  @override
  void dispose() {
    _photo?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    Widget cell({
      required String key,
      required String label,
      required bool on,
      required VoidCallback onTap,
      required Widget child,
    }) => Semantics(
      button: true,
      selected: on,
      label: label,
      excludeSemantics: true,
      child: InkResponse(
        key: ValueKey(key),
        onTap: onTap,
        radius: BcSize.touchTarget / 2,
        child: SizedBox.square(
          dimension: BcSize.touchTarget,
          child: Center(
            child: AnimatedContainer(
              duration: BcMotion.fast,
              width: BcSize.faceChip,
              height: BcSize.faceChip,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: p.surface,
                shape: BoxShape.circle,
                border: Border.all(
                  color: on ? p.accent : p.border,
                  width: on ? 2.5 : 1,
                  strokeAlign: BorderSide.strokeAlignOutside,
                ),
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
    return SizedBox(
      height: BcSize.touchTarget,
      child: Center(
        child: SingleChildScrollView(
          key: const ValueKey('editor.faces'),
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg),
          child: Row(
            children: [
              cell(
                key: 'editor.face.all',
                label: l.editorFaceAll,
                on: widget.selected == null,
                onTap: () => widget.onPick(null),
                child: Center(
                  child: Text(
                    l.editorFaceAll,
                    maxLines: 1,
                    textScaler: TextScaler.noScaling,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(color: p.textPrimary),
                  ),
                ),
              ),
              for (final (i, f) in widget.faces.indexed)
                Padding(
                  padding: const EdgeInsets.only(left: BcSpace.sm),
                  child: cell(
                    key: 'editor.face.$i',
                    label: l.editorFaceNumber(i + 1),
                    on: faceIdOf(f) == widget.selected,
                    onTap: () => widget.onPick(f),
                    child: _photo == null
                        ? const Icon(Icons.person_outline, size: BcSize.toolIcon)
                        : CustomPaint(painter: _FacePainter(_photo!, faceBox(f))),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 사진에서 얼굴 칸만 동그라미에 꽉 차게.
class _FacePainter extends CustomPainter {
  new(this.photo, this.box);

  final ui.Image photo;
  final Rect box;

  @override
  void paint(Canvas canvas, Size size) {
    final w = photo.width.toDouble();
    final h = photo.height.toDouble();
    final side = [
      box.width * w * 1.25,
      box.height * h * 1.25,
      w,
      h,
    ].reduce((a, b) => a < b ? a : b);
    final left = (box.center.dx * w - side / 2).clamp(0.0, w - side);
    final top = (box.center.dy * h - side / 2).clamp(0.0, h - side);
    canvas.drawImageRect(
      photo,
      Rect.fromLTWH(left, top, side, side),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  @override
  bool shouldRepaint(_FacePainter old) => old.photo != photo || old.box != box;
}
