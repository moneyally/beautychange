import 'dart:io';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/features/editor/live/live_decor.dart';
import 'package:beautychange/features/editor/live/live_draw.dart';
import 'package:beautychange/features/editor/tool_icons.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// 찍은 뒤 (docs/design/CAMERA_REMODEL_PLAN.md ③): 화면이 바뀌지 않고 찍은 사진이 그 자리에 남는다.
///
/// 오른쪽 = 바로 꾸미기(글자·스티커·그리기)와 돌리기·원본 보기, 아래 = 저장이 가장 크고 보정·공유가 양옆.
/// 꾸미기는 그 도구가 열린 편집기로 간다 — 고칠 수 있는 기록이 남아야 해서 여기서 따로 굽지 않는다.
class CaptureReview extends StatefulWidget {
  const new({
    super.key,
    required this.capture,
    required this.spins,
    required this.busy,
    required this.onRetake,
    required this.onRotate,
    required this.onSave,
    required this.onShare,
    required this.onEdit,
  });

  final CaptureResult capture;

  /// 돌리기를 누른 횟수 (90° 단위). 저장·편집기로도 이 방향 그대로 간다.
  final int spins;

  /// 저장·공유 준비 중 (같은 일을 두 번 하지 않게 단추를 잠근다).
  final bool busy;
  final VoidCallback onRetake;
  final VoidCallback onRotate;
  final VoidCallback onSave;
  final VoidCallback onShare;

  /// 편집기로. 도구 id 를 주면 그 도구가 열린 채로.
  final ValueChanged<String?> onEdit;

  @override
  State<CaptureReview> createState() => _CaptureReviewState();
}

class _CaptureReviewState extends State<CaptureReview> {
  bool _raw = false;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final raw = widget.capture.rawPath;
    final style = IconButton.styleFrom(
      foregroundColor: p.onCamera,
      backgroundColor: p.camera.withValues(alpha: 0.35),
    );
    Widget tool(String id, String label) => IconButton(
      key: ValueKey('camera.review.$id'),
      tooltip: label,
      style: style,
      onPressed: widget.busy ? null : () => widget.onEdit(id),
      icon: Icon(toolItemIcons[id]),
    );
    return ColoredBox(
      key: const ValueKey('camera.review'),
      color: p.camera,
      child: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: const BorderRadius.vertical(bottom: Radius.circular(BcRadius.xl)),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Center(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(BcRadius.lg),
                        child: RotatedBox(
                          key: const ValueKey('camera.review.rotation'),
                          quarterTurns: widget.spins % 4,
                          // 2400만 화소 원본을 다 풀면 찍자마자 100MB 가까이 쓰고 한 박자 멈춘다.
                          // 여긴 확대가 없으니 화면의 긴 변 화소만큼만 풀어도 보이는 건 같다.
                          child: Image(
                            image: ResizeImage(
                              FileImage(File(_raw && raw != null ? raw : widget.capture.path)),
                              width: screenLongSide(context),
                              height: screenLongSide(context),
                              policy: ResizeImagePolicy.fit,
                            ),
                            key: const ValueKey('camera.review.photo'),
                            fit: BoxFit.contain,
                            gaplessPlayback: true,
                            errorBuilder: (_, _, _) => const SizedBox.expand(),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: BcSpace.xs,
                      top: BcSpace.xs,
                      child: TextButton.icon(
                        key: const ValueKey('camera.review.retake'),
                        style: TextButton.styleFrom(
                          foregroundColor: p.onCamera,
                          backgroundColor: p.camera.withValues(alpha: 0.35),
                          minimumSize: const Size(BcSize.touchTarget, BcSize.touchTarget),
                        ),
                        onPressed: widget.onRetake,
                        icon: const Icon(Icons.arrow_back),
                        label: Text(l.captureReviewRetake),
                      ),
                    ),
                    Positioned(
                      right: BcSpace.xs,
                      top: BcSpace.xs,
                      bottom: BcSpace.xs,
                      // 낮은 화면(가로로 든 폰)에서도 다 닿게 넘긴다.
                      child: SingleChildScrollView(
                        child: Column(
                          spacing: BcSpace.xs,
                          children: [
                            tool(textTool, l.toolText),
                            tool(stickerTool, l.toolSticker),
                            tool(drawTool, l.toolDraw),
                            IconButton(
                              key: const ValueKey('camera.rotate'),
                              tooltip: l.cameraRotate,
                              style: style,
                              onPressed: widget.busy ? null : widget.onRotate,
                              icon: const Icon(Icons.rotate_90_degrees_cw_outlined),
                            ),
                            if (raw != null)
                              ReviewCompare(on: _raw, onChanged: (v) => setState(() => _raw = v)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(BcSpace.lg),
              child: Row(
                children: [
                  ReviewSide(
                    key: const ValueKey('camera.review.edit'),
                    icon: Icons.tune,
                    label: l.captureReviewEdit,
                    onTap: widget.busy ? null : () => widget.onEdit(null),
                  ),
                  const SizedBox(width: BcSpace.md),
                  Expanded(
                    child: FilledButton(
                      key: const ValueKey('camera.review.save'),
                      style: FilledButton.styleFrom(
                        backgroundColor: p.onCamera,
                        foregroundColor: p.camera,
                        disabledBackgroundColor: p.onCamera.withValues(alpha: 0.5),
                      ),
                      onPressed: widget.busy ? null : widget.onSave,
                      child: Text(l.captureReviewSave),
                    ),
                  ),
                  const SizedBox(width: BcSpace.md),
                  ReviewSide(
                    key: const ValueKey('camera.review.share'),
                    icon: Icons.ios_share,
                    label: l.captureReviewShare,
                    onTap: widget.busy ? null : widget.onShare,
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

/// 누르고 있는 동안 원본을 보여 주는 동그라미.
class ReviewCompare extends StatelessWidget {
  const new({super.key, required this.on, required this.onChanged});

  final bool on;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    return Semantics(
      button: true,
      label: AppLocalizations.of(context).captureReviewCompare,
      child: GestureDetector(
        key: const ValueKey('camera.review.compare'),
        onTapDown: (_) => onChanged(true),
        onTapUp: (_) => onChanged(false),
        onTapCancel: () => onChanged(false),
        child: Container(
          width: BcSize.touchTarget,
          height: BcSize.touchTarget,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: on ? p.onCamera : p.camera.withValues(alpha: 0.35),
          ),
          child: Icon(Icons.contrast, color: on ? p.camera : p.onCamera),
        ),
      ),
    );
  }
}

/// 양옆 단추: 그림 밑에 이름 (무엇을 하는지 바로 읽히게).
class ReviewSide extends StatelessWidget {
  const new({super.key, required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    final color = onTap == null ? p.onCameraMuted : p.onCamera;
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(BcRadius.md),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minWidth: BcSize.touchTarget + BcSpace.lg,
            minHeight: BcSize.touchTarget,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: color),
              const SizedBox(height: BcSpace.xxs),
              Text(
                label,
                maxLines: 1,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 화면 긴 변의 실제 화소 수 — 확대하지 않는 큰 사진은 이만큼만 풀면 된다 (돌려도 그대로).
int screenLongSide(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  final ratio = MediaQuery.devicePixelRatioOf(context);
  return (size.longestSide * ratio).ceil();
}
