import 'dart:async';
import 'dart:math' as math;

import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/design/page_width.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/widgets/bc_pressable.dart';
import 'package:beautychange/core/widgets/keep_words.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// 홈 배너 한 장. 사진은 그 기능을 실제로 입힌 결과다 (test_shots/home_banner_test.dart 로 굽는다).
/// 사진은 가로 3:2, 얼굴은 오른쪽 — 글자는 왼쪽에 앱이 얹는다.
enum HomeSlide {
  scene('home_scene', EvBanner.scene),
  effects('home_effects', EvBanner.effects),
  makeup('home_makeup', EvBanner.makeup),
  film('home_film', EvBanner.film),
  beauty('home_beauty', EvBanner.beauty);

  new(this._file, this.event);

  final String _file;
  final EvBanner event;

  String get asset => 'assets/brand/$_file.webp';

  /// AI 장은 서버가 있는 빌드에서만 (없는 기능을 보여주지 않는다).
  bool shown({required bool ai}) => this != scene || ai;

  ({String title, String body, String button}) copy(AppLocalizations l) => switch (this) {
    scene => (title: l.homeBannerTitle, body: l.homeBannerBody, button: l.homeBannerButton),
    effects => (
      title: l.homeBannerEffectsTitle,
      body: l.homeBannerEffectsBody,
      button: l.homeBannerEffectsButton,
    ),
    makeup => (
      title: l.homeBannerMakeupTitle,
      body: l.homeBannerMakeupBody,
      button: l.homeBannerMakeupButton,
    ),
    film => (
      title: l.homeBannerFilmTitle,
      body: l.homeBannerFilmBody,
      button: l.homeBannerFilmButton,
    ),
    beauty => (
      title: l.homeBannerBeautyTitle,
      body: l.homeBannerBeautyBody,
      button: l.homeBannerBeautyButton,
    ),
  };
}

/// 홈 배너 비율 (가로/세로). 넓은 화면(600dp↑)에서는 더 납작하게 — 배너가 화면을 다 차지하지 않게.
abstract final class HomeBannerRatio {
  static const double phone = 16 / 10;
  static const double wide = 21 / 9;

  static double of(double width) => isWideWidth(width) ? wide : phone;
}

/// 옆으로 넘어가는 홈 배너. 끝이 없이 돈다.
///
/// 저절로 넘기는 규칙 (Baymard 홈 배너 연구, WCAG 2.2.2 멈춤):
/// - [BcMotion.bannerHold] 마다 한 장. 손을 대고 있으면 기다린다.
/// - 손으로 넘기면 저절로 넘기기를 멈춘다. 다른 탭·화면에 갔다 오면 다시 돈다.
/// - 움직임 줄이기·화면 읽어 주기를 켠 기기에서는 저절로 넘기지 않는다.
/// - 다른 탭·앱이 뒤로 감·스크롤로 안 보일 때는 넘기지 않는다 (발열).
class HomeBanner extends StatefulWidget {
  const new({super.key, required this.slides, required this.onTap});

  final List<HomeSlide> slides;
  final ValueChanged<HomeSlide> onTap;

  @override
  State<HomeBanner> createState() => _HomeBannerState();
}

class _HomeBannerState extends State<HomeBanner> with WidgetsBindingObserver {
  /// 왼쪽으로도 끝없이 넘길 수 있게 가운데에서 시작한다. (장 수로 나눈 나머지가 보이는 장)
  late final _pages = PageController(initialPage: widget.slides.length * 1000);
  late int _page = _pages.initialPage;

  Timer? _timer;
  bool _allowed = false;
  bool _foreground = true;
  bool _stoppedByHand = false;

  int get _index => _page % widget.slides.length;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final media = MediaQuery.of(context);
    final allowed =
        TickerMode.valuesOf(context).enabled &&
        !media.disableAnimations &&
        !media.accessibleNavigation;
    if (allowed && !_allowed) _stoppedByHand = false;
    _allowed = allowed;
    _arm();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _arm();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _pages.dispose();
    super.dispose();
  }

  void _arm() {
    _timer?.cancel();
    if (!_allowed || !_foreground || _stoppedByHand || widget.slides.length < 2) return;
    _timer = Timer(BcMotion.bannerHold, _next);
  }

  Future<void> _next() async {
    if (!mounted || !_pages.hasClients) return;
    if (_onScreen) {
      await _pages.nextPage(duration: BcMotion.sheet, curve: Curves.easeInOut);
    }
    if (mounted) _arm();
  }

  bool get _onScreen {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return false;
    final middle = box.localToGlobal(box.size.center(Offset.zero)).dy;
    return middle > 0 && middle < MediaQuery.sizeOf(context).height;
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final count = widget.slides.length;
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        final photoW = (width * MediaQuery.devicePixelRatioOf(context)).round();
        // 다음 장 사진을 미리 풀어 둔다 (넘어가는 중에 빈칸이 보이지 않게).
        unawaited(
          precacheImage(
            ResizeImage(AssetImage(widget.slides[(_index + 1) % count].asset), width: photoW),
            context,
          ),
        );
        return SizedBox(
          height: math.max(
            width / HomeBannerRatio.of(width),
            _Slide.tallestText(context, widget.slides, width),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(BcRadius.xl),
            child: Stack(
              children: [
                Positioned.fill(
                  child: Listener(
                    onPointerDown: (_) => _timer?.cancel(),
                    onPointerUp: (_) => _arm(),
                    onPointerCancel: (_) => _arm(),
                    child: NotificationListener<ScrollStartNotification>(
                      onNotification: (n) {
                        if (n.dragDetails != null) {
                          _stoppedByHand = true;
                          _timer?.cancel();
                        }
                        return false;
                      },
                      child: PageView.builder(
                        key: const ValueKey('home.banner'),
                        controller: _pages,
                        onPageChanged: (i) => setState(() => _page = i),
                        itemBuilder: (context, i) {
                          final slide = widget.slides[i % count];
                          return _Slide(
                            key: ValueKey('home.banner.${slide.name}'),
                            slide: slide,
                            photoW: photoW,
                            onTap: () => widget.onTap(slide),
                          );
                        },
                      ),
                    ),
                  ),
                ),
                if (count > 1)
                  Positioned(
                    right: BcSpace.md,
                    bottom: BcSpace.md,
                    child: Semantics(
                      label: l.homeBannerPosition(_index + 1, count),
                      child: _Dots(count: count, index: _index),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// 배너 한 장: 사진 + 왼쪽 어두운 막 + 흰 글자 + 알약 버튼. 어디를 눌러도 버튼과 같다.
class _Slide extends StatelessWidget {
  const new({super.key, required this.slide, required this.photoW, required this.onTap});

  final HomeSlide slide;
  final int photoW;
  final VoidCallback onTap;

  /// 글자가 차지하는 너비 몫 (나머지는 얼굴 자리).
  static const _textShare = 0.62;

  static ({TextStyle title, TextStyle body, TextStyle button}) _styles(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final p = BcTheme.of(context);
    return (
      title: t.titleLarge!.copyWith(color: p.onCamera, fontWeight: FontWeight.w700),
      body: t.bodyMedium!.copyWith(color: p.onCameraMuted),
      button: t.labelMedium!.copyWith(color: p.camera),
    );
  }

  /// 모든 장이 같은 높이여야 넘길 때 화면이 안 흔들린다 → 글자가 가장 긴 장에 맞춘 높이 (글자를 키운 기기 포함).
  static double tallestText(BuildContext context, List<HomeSlide> slides, double width) {
    final l = AppLocalizations.of(context);
    final s = _styles(context);
    final max = (width - BcSpace.lg * 2) * _textShare;
    double h(String text, TextStyle style, double max) {
      final painter = TextPainter(
        text: TextSpan(text: keepWords(text), style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        locale: Localizations.localeOf(context),
      )..layout(maxWidth: max);
      final height = painter.height;
      painter.dispose();
      return height;
    }

    return slides
        .map((b) => b.copy(l))
        .map(
          (c) =>
              h(c.title, s.title, max) +
              BcSpace.xs +
              h(c.body, s.body, max) +
              BcSpace.md +
              h(c.button, s.button, max - BcSpace.md * 2) +
              BcSpace.xs * 2 +
              BcSpace.lg * 2,
        )
        .fold<double>(0, math.max)
        .ceilToDouble();
  }

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    final s = _styles(context);
    final copy = slide.copy(AppLocalizations.of(context));
    return BcPressable(
      child: Material(
        color: p.surface,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image.asset(
                slide.asset,
                fit: BoxFit.cover,
                alignment: const Alignment(0.6, -0.4),
                cacheWidth: photoW,
                excludeFromSemantics: true,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    stops: const [0, 0.65],
                    colors: [p.scrim, p.scrim.withValues(alpha: 0)],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(BcSpace.lg),
                child: FractionallySizedBox(
                  widthFactor: _textShare,
                  alignment: Alignment.centerLeft,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      KeepWordsText(copy.title, style: s.title),
                      const SizedBox(height: BcSpace.xs),
                      KeepWordsText(copy.body, style: s.body),
                      const SizedBox(height: BcSpace.md),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: p.onCamera,
                          borderRadius: BorderRadius.circular(BcRadius.pill),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: BcSpace.md,
                            vertical: BcSpace.xs,
                          ),
                          child: Text(copy.button, style: s.button),
                        ),
                      ),
                    ],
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

/// 몇 번째 장인지 점으로. 지금 장은 길쭉하게. 밝은 사진 위에서도 보이게 어두운 알약 위에 놓는다.
class _Dots extends StatelessWidget {
  const new({required this.count, required this.index});

  final int count;
  final int index;

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    final move = MediaQuery.disableAnimationsOf(context) ? Duration.zero : BcMotion.baseValue;
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: p.scrim.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(BcRadius.pill),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: BcSpace.sm, vertical: BcSpace.xs),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: BcSpace.xs,
            children: [
              for (var i = 0; i < count; i++)
                AnimatedContainer(
                  duration: move,
                  width: i == index ? BcSize.bannerDotActive : BcSize.bannerDot,
                  height: BcSize.bannerDot,
                  decoration: BoxDecoration(
                    color: i == index ? p.onCamera : p.onCameraMuted.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(BcRadius.pill),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
