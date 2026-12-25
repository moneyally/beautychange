import 'dart:async';

import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/features/camera/capture_review.dart';
import 'package:beautychange/features/camera/live/live_camera_engine.dart';
import 'package:beautychange/features/camera/live/live_camera_preview.dart';
import 'package:beautychange/features/camera/video/video_shot.dart';
import 'package:beautychange/features/camera/video/video_stage.dart';
import 'package:beautychange/features/editor/live/live_decor.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// 찍은 동영상 확인 (ADR 0048). 사진 확인 화면과 같은 자리·같은 단추.
///
/// 굽지 않은 파일을 틀고 그 위에 카메라 미리보기와 **같은 그리기**로 필터를 얹는다 → 기다림 없이 바로 보이고,
/// 버릴 영상을 굽느라 폰이 뜨거워지지 않는다. 굽는 건 [저장]·[공유]를 누를 때 한 번.
class VideoReview extends ConsumerStatefulWidget {
  const new({
    super.key,
    required this.shot,
    required this.progress,
    required this.onRetake,
    required this.onSave,
    required this.onCancel,
  });

  final VideoShot shot;

  /// 굽는 중이면 0~1, 아니면 null.
  final double? progress;
  final VoidCallback onRetake;

  /// share 면 앨범 대신 공유 창으로.
  final void Function({
    required Size file,
    required Duration length,
    required bool sound,
    required bool share,
  })
  onSave;
  final VoidCallback onCancel;

  @override
  ConsumerState<VideoReview> createState() => _VideoReviewState();
}

class _VideoReviewState extends ConsumerState<VideoReview> {
  late final VideoStage _stage = ref.read(videoStageProvider)(widget.shot.path);
  late final LiveLook _look = LiveLook.replay(
    widget.shot,
    () => widget.shot.flip ? Transform.flip(flipX: true, child: _stage.view()) : _stage.view(),
  );

  /// 즉석 사진 묶음이면 종이 테두리 (저장본과 같게 두른다).
  late final Frame? _frame = LiveRecipe.from(
    capturePlan(widget.shot.layer, beauty: widget.shot.beauty),
  ).frame;
  bool _ready = false;
  bool _failed = false;
  late bool _sound = widget.shot.hasSound;
  bool _raw = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      await _stage.load();
    } on Object {
      if (mounted) setState(() => _failed = true);
      return;
    }
    if (!mounted) return;
    _stage.position.addListener(_follow);
    _follow();
    setState(() => _ready = true);
    await _stage.play();
  }

  /// 얼굴 효과·반짝이를 지금 재생 시각의 자리로.
  void _follow() {
    final track = widget.shot.track;
    if (track.isEmpty) return;
    final at = _stage.position.value;
    _look.faces.value = track.facesAt(at, _stage.length);
    _look.sparkles.value = track.sparklesAt(at, _stage.length);
  }

  @override
  void didUpdateWidget(VideoReview old) {
    super.didUpdateWidget(old);
    // 굽는 동안엔 재생을 멈춘다: 둘 다 그림 장치를 쓰니 같이 돌리면 더 오래 걸리고 뜨겁다.
    if ((old.progress == null) == (widget.progress == null) || !_ready) return;
    unawaited(widget.progress == null ? _stage.play() : _stage.pause());
  }

  @override
  void dispose() {
    unawaited(_stage.dispose());
    _look.dispose();
    super.dispose();
  }

  void _compare(bool on) {
    setState(() => _raw = on);
    _look.showOriginal(widget.shot, original: on);
  }

  void _save({required bool share}) => widget.onSave(
    file: _stage.size,
    length: _stage.length,
    sound: _sound && widget.shot.hasSound,
    share: share,
  );

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final busy = widget.progress != null;
    final style = IconButton.styleFrom(
      foregroundColor: p.onCamera,
      backgroundColor: p.camera.withValues(alpha: 0.35),
    );
    return ColoredBox(
      key: const ValueKey('camera.videoReview'),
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
                    if (_failed)
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.all(BcSpace.xxl),
                          child: Text(
                            l.cameraVideoFailed,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(color: p.onCamera),
                          ),
                        ),
                      )
                    else if (_ready)
                      Center(
                        child: _Paper(
                          frame: _raw ? null : _frame,
                          aspectRatio: widget.shot.aspectRatio,
                          child: LiveCameraPreview(
                            key: const ValueKey('camera.videoReview.play'),
                            look: _look,
                          ),
                        ),
                      ),
                    Positioned(
                      left: BcSpace.xs,
                      top: BcSpace.xs,
                      child: TextButton.icon(
                        key: const ValueKey('camera.videoReview.retake'),
                        style: TextButton.styleFrom(
                          foregroundColor: p.onCamera,
                          backgroundColor: p.camera.withValues(alpha: 0.35),
                          minimumSize: const Size(BcSize.touchTarget, BcSize.touchTarget),
                        ),
                        onPressed: busy ? null : widget.onRetake,
                        icon: const Icon(Icons.arrow_back),
                        label: Text(l.captureReviewRetake),
                      ),
                    ),
                    if (_ready)
                      Positioned(
                        right: BcSpace.xs,
                        top: BcSpace.xs,
                        child: Column(
                          spacing: BcSpace.xs,
                          children: [
                            if (widget.shot.hasSound)
                              IconButton(
                                key: const ValueKey('camera.videoReview.sound'),
                                tooltip: _sound ? l.videoSoundOn : l.videoSoundOff,
                                style: style,
                                onPressed: busy
                                    ? null
                                    : () {
                                        setState(() => _sound = !_sound);
                                        unawaited(_stage.setSound(on: _sound));
                                      },
                                icon: Icon(
                                  _sound ? Icons.volume_up_outlined : Icons.volume_off_outlined,
                                ),
                              ),
                            if (widget.shot.filterId != null)
                              ReviewCompare(on: _raw, onChanged: _compare),
                          ],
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
                  Expanded(
                    child: busy
                        ? _Baking(value: widget.progress!)
                        : FilledButton(
                            key: const ValueKey('camera.videoReview.save'),
                            style: FilledButton.styleFrom(
                              backgroundColor: p.onCamera,
                              foregroundColor: p.camera,
                              disabledBackgroundColor: p.onCamera.withValues(alpha: 0.5),
                            ),
                            onPressed: _ready ? () => _save(share: false) : null,
                            child: Text(l.captureReviewSave),
                          ),
                  ),
                  const SizedBox(width: BcSpace.md),
                  if (busy)
                    ReviewSide(
                      key: const ValueKey('camera.videoReview.cancel'),
                      icon: Icons.close,
                      label: l.videoCancel,
                      onTap: widget.onCancel,
                    )
                  else
                    ReviewSide(
                      key: const ValueKey('camera.videoReview.share'),
                      icon: Icons.ios_share,
                      label: l.captureReviewShare,
                      onTap: _ready ? () => _save(share: true) : null,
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

/// 영상 둘레의 종이 테두리. 없으면 둥근 모서리만.
class _Paper extends StatelessWidget {
  const new({required this.frame, required this.aspectRatio, required this.child});

  final Frame? frame;
  final double aspectRatio;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final frame = this.frame;
    if (frame == null) {
      return AspectRatio(
        aspectRatio: aspectRatio,
        child: ClipRRect(borderRadius: BorderRadius.circular(BcRadius.lg), child: child),
      );
    }
    final photo = Size(aspectRatio * 1000, 1000);
    return AspectRatio(
      aspectRatio: framedSize(frame, photo).aspectRatio,
      child: LayoutBuilder(
        builder: (context, box) {
          final inner = photoIn(frame, photo, box.biggest);
          return Stack(
            key: const ValueKey('camera.videoReview.paper'),
            children: [
              Positioned.fromRect(rect: inner, child: child),
              Positioned.fill(child: CustomPaint(painter: _PaperPainter(frame, inner))),
            ],
          );
        },
      ),
    );
  }
}

class _PaperPainter extends CustomPainter {
  const new(this.frame, this.inner);

  final Frame frame;
  final Rect inner;

  @override
  void paint(Canvas canvas, Size size) {
    paintFrameBack(canvas, size, inner, frame);
    paintFrameFront(canvas, size, inner, frame);
  }

  @override
  bool shouldRepaint(_PaperPainter old) => old.frame != frame || old.inner != inner;
}

/// 저장 버튼 자리에서 차오르는 진행.
class _Baking extends StatelessWidget {
  const new({required this.value});

  final double value;

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    final text = AppLocalizations.of(context).videoSaving((value * 100).round());
    return Semantics(
      liveRegion: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(BcRadius.pill),
        child: SizedBox(
          key: const ValueKey('camera.videoReview.progress'),
          height: BcSize.touchTarget,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: p.onCamera.withValues(alpha: 0.18)),
              FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: value.clamp(0, 1),
                child: ColoredBox(color: p.onCamera.withValues(alpha: 0.35)),
              ),
              Center(
                child: Text(
                  text,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: p.onCamera,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
