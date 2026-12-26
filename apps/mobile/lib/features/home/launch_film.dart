import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/l10n/camera_labels.g.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/widgets/keep_words.dart';
import 'package:beautychange/features/camera/look_bake.dart';
import 'package:beautychange/features/home/home_film.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// 출시 기념 창을 띄울 때인가: 원격 설정이 켜져 있고 아직 안 봤다.
final launchFilmProvider = Provider<bool>(
  (ref) =>
      ref.watch(remoteConfigProvider).launchFilm &&
      !ref.watch(appSettingsProvider.select((s) => s.launchFilmSeen)),
);

/// 홈을 감싼다. **내 사진이 생긴 뒤 홈에 돌아왔을 때 한 번만** 출시 기념 창을 띄운다
/// (근거: docs/research/reviews_popup_minor_2026-12-25.md — 앱을 켜자마자 막지 않는다).
class LaunchFilmGate extends ConsumerStatefulWidget {
  const new({super.key, required this.projects, required this.child});

  /// 최근 것부터.
  final List<Project> projects;
  final Widget child;

  @override
  ConsumerState<LaunchFilmGate> createState() => _LaunchFilmGateState();
}

class _LaunchFilmGateState extends ConsumerState<LaunchFilmGate> {
  bool _visible = false;

  /// 이미 해 본 사진 (못 읽는 사진이면 다시 시도하지 않는다).
  String? _tried;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = TickerMode.valuesOf(context).enabled;
    unawaited(_maybeShow());
  }

  @override
  void didUpdateWidget(covariant LaunchFilmGate old) {
    super.didUpdateWidget(old);
    unawaited(_maybeShow());
  }

  bool get _ready => _visible && (ModalRoute.of(context)?.isCurrent ?? false);

  Future<void> _maybeShow() async {
    final path = widget.projects.firstOrNull?.sourcePath;
    if (path == null || path == _tried || !_visible || !ref.read(launchFilmProvider)) return;
    _tried = path;
    final photo = await _load(path);
    if (photo == null) return;
    // 홈이 먼저 보인 다음에.
    await Future<void>.delayed(BcMotion.toast);
    if (!mounted) return photo.dispose();
    if (!_ready || !ref.read(launchFilmProvider)) {
      _tried = null;
      return photo.dispose();
    }
    ref.read(appSettingsProvider.notifier).update((s) => s.copyWith(launchFilmSeen: true));
    ref.read(analyticsProvider).launchFilm(action: EvAction.shown);
    final picked = await showGeneralDialog<CameraDef>(
      context: context,
      transitionDuration: BcMotion.sheet,
      pageBuilder: (_, _, _) => LaunchFilm(photo: photo),
      transitionBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
    );
    if (!mounted) return;
    ref
        .read(analyticsProvider)
        .launchFilm(action: picked == null ? EvAction.closed : EvAction.camera);
    if (picked == null) return;
    await context.push(Routes.cameraWith(filterId: FilterSlot.cameraSlotId(picked.id)));
  }

  static Future<ui.Image?> _load(String path) async {
    try {
      final codec = await ui.instantiateImageCodec(
        await File(path).readAsBytes(),
        targetWidth: LaunchFilm.photoWidth,
      );
      final frame = await codec.getNextFrame();
      codec.dispose();
      return frame.image;
    } on Object {
      return null; // 원본이 지워졌거나 못 읽는 사진.
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// 필름 통에서 필름을 당기면 내 사진이 카메라 8개로 한 칸씩 현상돼 나온다. 칸을 누르면 그 카메라가 결과로 나간다.
/// 그림은 전부 이 기기에서 만든다.
class LaunchFilm extends ConsumerStatefulWidget {
  const new({super.key, required this.photo});

  /// 최근 사진 (이 창이 버린다).
  final ui.Image photo;

  static const photoWidth = 400;

  @override
  ConsumerState<LaunchFilm> createState() => _LaunchFilmState();
}

class _LaunchFilmState extends ConsumerState<LaunchFilm> {
  static const double _frameW = 184;
  static const double _frameH = 246;
  static const double _holes = 18;

  /// 처음에 통 밖으로 나와 있는 필름 끝.
  static const double _tongue = 44;

  final _scroll = ScrollController();
  final _looks = <String, Future<ui.Image?>>{};
  final _made = <ui.Image>[];
  Future<void> _queue = Future.syncValue(null);
  int _out = 0;
  bool _pulled = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onPull);
  }

  @override
  void dispose() {
    _scroll.dispose();
    widget.photo.dispose();
    for (final image in _made) {
      image.dispose();
    }
    super.dispose();
  }

  /// 한 칸이 다 나올 때마다 톡 (필름 톱니 느낌).
  void _onPull() {
    final out = ((_scroll.offset + _tongue - BcSpace.xl) / _frameW).floor();
    if (out == _out) return;
    if (out > _out) unawaited(HapticFeedback.selectionClick());
    if (!_pulled) {
      _pulled = true;
      ref.read(analyticsProvider).launchFilm(action: EvAction.pulled);
    }
    setState(() => _out = out);
  }

  /// 당기지 못해도 된다: 통을 누르면 두 칸씩 나온다.
  void _pullMore() {
    final to = math.min(_scroll.offset + _frameW * 2, _scroll.position.maxScrollExtent);
    if (MediaQuery.disableAnimationsOf(context)) return _scroll.jumpTo(to);
    _scroll.animateTo(to, duration: BcMotion.toast, curve: Curves.easeOutCubic);
  }

  /// 통에서 나오는 칸만, 한 번에 하나씩 입힌다.
  Future<ui.Image?> _look(CameraDef c) => _looks[c.id] ??= () {
    final luts = ref.read(lutCacheProvider);
    final job = _queue.then((_) async {
      if (!mounted) return null;
      try {
        final f = FilterShelf.all.firstWhere((f) => f.id == c.filterId);
        final image = await bakeLook(
          widget.photo,
          FilterLayer.camera(c, f, CameraLens.rear),
          luts,
          paper: false,
        );
        if (!mounted) {
          image.dispose();
          return null;
        }
        _made.add(image);
        return image;
      } on Object {
        return null;
      }
    });
    _queue = job.then((_) {}, onError: (Object _) {});
    return job;
  }();

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final theme = Theme.of(context).textTheme;
    const height = _frameH + _holes * 2;
    final film = SizedBox(
      height: height + _Canister.overhang * 2,
      child: Stack(
        children: [
          Positioned.fill(
            left: _Canister.width - BcSpace.sm,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: _Canister.overhang),
              child: LayoutBuilder(
                // 거꾸로 가는 목록 = 첫 칸이 오른쪽 끝, 오른쪽으로 당기면 왼쪽 통에서 다음 칸이 나온다.
                builder: (_, box) => ListView.builder(
                  key: const ValueKey('launch.film'),
                  controller: _scroll,
                  reverse: true,
                  scrollDirection: Axis.horizontal,
                  padding: EdgeInsets.only(right: math.max(0, box.maxWidth - _tongue)),
                  itemCount: builtInCameras.length + 1,
                  itemBuilder: (_, i) {
                    if (i == 0) return const _Leader(width: _tongue);
                    final c = builtInCameras[i - 1];
                    return _Frame(
                      key: ValueKey('launch.frame.${c.id}'),
                      photo: widget.photo,
                      look: _look(c),
                      out: i <= _out,
                      name: cameraLabel(l, c.id),
                      semantics: l.launchFilmFrame(cameraLabel(l, c.id)),
                      width: _frameW,
                      holes: _holes,
                      onTap: () => Navigator.of(context).pop(c),
                    );
                  },
                ),
              ),
            ),
          ),
          Semantics(
            button: true,
            label: l.launchFilmPull,
            child: GestureDetector(
              key: const ValueKey('launch.canister'),
              behavior: HitTestBehavior.opaque,
              onTap: _pullMore,
              child: const _Canister(),
            ),
          ),
        ],
      ),
    );
    final hint = _out > 0 ? l.launchFilmPick : l.launchFilmPull;
    return Material(
      color: p.canvas,
      child: SafeArea(
        child: CustomScrollView(
          slivers: [
            SliverFillRemaining(
              hasScrollBody: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      BcSpace.xxl,
                      BcSpace.huge,
                      BcSpace.xxl,
                      BcSpace.xxl,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        KeepWordsText(l.launchFilmTitle, style: theme.headlineMedium),
                        const SizedBox(height: BcSpace.sm),
                        KeepWordsText(
                          l.launchFilmBody(builtInCameras.length),
                          style: theme.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  film,
                  Padding(
                    padding: const EdgeInsets.all(BcSpace.xxl),
                    child: AnimatedSwitcher(
                      duration: BcMotion.baseValue,
                      child: KeepWordsText(
                        hint,
                        key: ValueKey(hint),
                        textAlign: TextAlign.center,
                        style: theme.bodyMedium,
                      ),
                    ),
                  ),
                  const Spacer(),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(BcSpace.xxl, 0, BcSpace.xxl, BcSpace.lg),
                    child: OutlinedButton(
                      key: const ValueKey('launch.close'),
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text(l.commonClose),
                    ),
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

/// 필름 끝 (사진 없는 자투리, 한쪽이 깎여 있다).
class _Leader extends StatelessWidget {
  const new({required this.width});

  final double width;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: CustomPaint(painter: _LeaderPainter(BcTheme.of(context).camera)),
  );
}

class _LeaderPainter extends CustomPainter {
  const new(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final (w, h) = (size.width, size.height);
    canvas.drawPath(
      Path()
        ..moveTo(-1, 0)
        ..lineTo(w * 0.3, 0)
        ..cubicTo(w * 0.62, 0, w * 0.4, h * 0.42, w * 0.78, h * 0.42)
        ..quadraticBezierTo(w, h * 0.42, w, h * 0.5)
        ..lineTo(w, h * 0.94)
        ..quadraticBezierTo(w, h, w * 0.8, h)
        ..lineTo(-1, h)
        ..close(),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_LeaderPainter old) => old.color != color;
}

/// 필름 한 칸. 나올 때는 음화였다가 카메라 색으로 현상된다.
class _Frame extends StatefulWidget {
  const new({
    super.key,
    required this.photo,
    required this.look,
    required this.out,
    required this.name,
    required this.semantics,
    required this.width,
    required this.holes,
    required this.onTap,
  });

  final ui.Image photo;
  final Future<ui.Image?> look;

  /// 통 밖으로 다 나왔다 → 현상을 시작한다.
  final bool out;
  final String name;
  final String semantics;
  final double width;
  final double holes;
  final VoidCallback onTap;

  @override
  State<_Frame> createState() => _FrameState();
}

class _FrameState extends State<_Frame> with AutomaticKeepAliveClientMixin {
  ui.Image? _done;
  bool _developed = false;

  /// 음화: 밝기를 뒤집고 필름 바탕의 주황빛을 남긴다.
  static const _negative = ColorFilter.matrix([
    -0.9, 0, 0, 0, 245, //
    0, -0.75, 0, 0, 190, //
    0, 0, -0.6, 0, 140, //
    0, 0, 0, 1, 0, //
  ]);

  /// 한 번 현상된 칸은 다시 음화로 돌아가지 않는다.
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    unawaited(
      widget.look.then((image) {
        if (mounted && image != null) setState(() => _done = image);
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final p = BcTheme.of(context);
    final still = MediaQuery.disableAnimationsOf(context);
    _developed = _developed || widget.out;
    final done = _developed ? _done : null;
    final photo = done == null
        ? ColorFiltered(
            key: const ValueKey('negative'),
            colorFilter: _negative,
            child: RawImage(image: widget.photo, fit: BoxFit.cover),
          )
        : RawImage(key: const ValueKey('done'), image: done, fit: BoxFit.cover);
    return Semantics(
      button: true,
      label: widget.semantics,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: widget.onTap,
        child: DecoratedBox(
          // 어두운 화면에서도 필름 가장자리가 바탕에 묻히지 않게.
          decoration: BoxDecoration(
            color: p.camera,
            border: Border.symmetric(horizontal: BorderSide(color: p.border)),
          ),
          child: SizedBox(
            width: widget.width,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilmHoles(height: widget.holes),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: BcSpace.xxs),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        AnimatedSwitcher(
                          duration: still ? Duration.zero : BcMotion.focusRing,
                          layoutBuilder: (current, old) =>
                              Stack(fit: StackFit.expand, children: [...old, ?current]),
                          child: photo,
                        ),
                        Positioned(
                          left: BcSpace.xs,
                          right: BcSpace.xs,
                          bottom: BcSpace.xs,
                          child: Text(
                            widget.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                              color: p.onCamera,
                              shadows: [Shadow(color: p.camera, blurRadius: BcSpace.xs)],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                FilmHoles(height: widget.holes),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 필름 통. 색은 앱 포인트 색, 옆면에 앱 이름.
class _Canister extends StatelessWidget {
  const new();

  static const double width = 78;

  /// 필름보다 위아래로 더 나온 길이.
  static const double overhang = 22;

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    return SizedBox(
      width: width,
      child: CustomPaint(
        painter: _CanisterPainter(body: p.accent, metal: p.textSecondary, light: p.onAccent),
        child: Center(
          child: RotatedBox(
            quarterTurns: 3,
            child: Text(
              '${AppLocalizations.of(context).appName}  ${builtInCameras.length}',
              textScaler: TextScaler.noScaling,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(color: p.onAccent),
            ),
          ),
        ),
      ),
    );
  }
}

class _CanisterPainter extends CustomPainter {
  const new({required this.body, required this.metal, required this.light});

  final Color body;
  final Color metal;
  final Color light;

  @override
  void paint(Canvas canvas, Size size) {
    final (w, h) = (size.width, size.height);
    const cap = 12.0;
    final dark = Paint()..color = metal;
    // 감개 꼭지.
    canvas
      ..drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.34, 0, w * 0.26, cap),
          const Radius.circular(3),
        ),
        dark,
      )
      ..drawRect(Rect.fromLTRB(0, cap, w - 8, h - cap), Paint()..color = body)
      // 옆면의 빛 한 줄.
      ..drawRect(
        Rect.fromLTRB(w * 0.1, cap, w * 0.17, h - cap),
        Paint()..color = light.withValues(alpha: 0.28),
      )
      // 필름이 나오는 입.
      ..drawRect(Rect.fromLTRB(w - 8, cap + 6, w - 3, h - cap - 6), dark);
    for (final top in [8.0, h - cap - 6]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTRB(-4, top, w - 2, top + cap), const Radius.circular(4)),
        dark,
      );
    }
  }

  @override
  bool shouldRepaint(_CanisterPainter old) => old.body != body || old.metal != metal;
}
