import 'dart:async';
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/l10n/camera_labels.g.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/widgets/back_guard.dart';
import 'package:beautychange/core/widgets/keep_words.dart';
import 'package:beautychange/features/camera/look_bake.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

enum _Step { value, age, tooYoung }

/// 첫 실행 화면. 사진 한 장에 카메라를 직접 바꿔 보고, 태어난 해만 고르면 홈이다.
/// 권한은 묻지 않는다: 사진은 고를 때, 카메라는 찍을 때 묻는다.
class OnboardingPage extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends ConsumerState<OnboardingPage> {
  _Step _step = _Step.value;
  late int _year = DateTime.now().year - 20;

  @override
  void initState() {
    super.initState();
    ref.read(analyticsProvider).onboardingStepView(step: 0);
  }

  void _back() => _go(_step == _Step.tooYoung ? _Step.age : _Step.value);

  void _go(_Step next) {
    setState(() => _step = next);
    ref.read(analyticsProvider).onboardingStepView(step: next.index);
  }

  void _confirmAge() {
    final settings = AppSettings(birthYear: _year);
    // 올해 15살이 안 되면 시작하지 않는다 (ADR 0044). 고른 해도 저장하지 않는다 — 잘못 골랐으면 다시 고른다.
    if (settings.ageBand(DateTime.now()) == AgeBand.under14) {
      _go(_Step.tooYoung);
      // 여기까지의 사용 기록도 남기지 않는다.
      return ref.read(minorGateProvider).drop();
    }
    ref.read(appSettingsProvider.notifier).update((s) => s.copyWith(birthYear: _year));
    ref.read(analyticsProvider).onboardingComplete();
    // 끝났다고 적으면 라우터가 홈으로 보낸다.
    ref.read(appSettingsProvider.notifier).completeOnboarding();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    // 시스템 뒤로 = 앞 단계 (첫 단계에서만 앱을 닫는다, 설계서 1장).
    return BackGuard(
      canPop: _step == _Step.value,
      onBack: _back,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        // 첫 단계는 사진의 밝은 하늘이 시계 뒤에 온다 → 화면이 어두워도 검은 시계.
        value: systemBarsOn(
          _step == _Step.value ? Brightness.light : Theme.of(context).brightness,
          bottom: Theme.of(context).brightness,
        ),
        child: Scaffold(
          body: AnimatedSwitcher(
            duration: BcMotion.baseValue,
            child: KeyedSubtree(
              key: ValueKey(_step),
              child: switch (_step) {
                _Step.value => _ValueStep(onStart: () => _go(_Step.age)),
                _Step.age => _AgeStep(
                  year: _year,
                  onChanged: (y) => _year = y,
                  onConfirm: _confirmAge,
                ),
                _Step.tooYoung => _StepScaffold(
                  title: l.onboardingTooYoungTitle,
                  body: l.onboardingTooYoungBody,
                  primary: l.onboardingTooYoungButton,
                  onPrimary: _back,
                ),
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _StepScaffold extends StatelessWidget {
  const new({
    required this.title,
    required this.body,
    required this.primary,
    required this.onPrimary,
    this.child,
  });

  final String title;
  final String body;
  final String primary;
  final VoidCallback onPrimary;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    // 글자를 크게 키운 기기에서도 넘치지 않게: 화면에 맞으면 버튼이 아래에 붙고, 넘치면 통째로 스크롤.
    return SafeArea(
      child: CustomScrollView(
        slivers: [
          SliverFillRemaining(
            hasScrollBody: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                BcSpace.xxl,
                BcSpace.huge,
                BcSpace.xxl,
                BcSpace.lg,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  KeepWordsText(title, style: theme.headlineMedium),
                  const SizedBox(height: BcSpace.sm),
                  KeepWordsText(body, style: theme.bodyMedium),
                  const SizedBox(height: BcSpace.xxl),
                  Expanded(child: child ?? const SizedBox.shrink()),
                  FilledButton(onPressed: onPrimary, child: Text(primary)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 소개: 말로 설명하지 않고 사진 한 장에 카메라를 바꿔 보게 한다.
/// 이름을 누르거나 사진을 옆으로 밀면 바뀌고, 사진을 누르고 있으면 원본이다 (앱 안과 같은 손짓).
class _ValueStep extends ConsumerStatefulWidget {
  const new({required this.onStart});

  final VoidCallback onStart;

  @override
  ConsumerState<_ValueStep> createState() => _ValueStepState();
}

class _ValueStepState extends ConsumerState<_ValueStep> {
  /// 실제 사진 (CC0, docs/assets/sample_photos.md).
  static const _asset = 'assets/brand/first_photo.webp';

  /// 화면에서 사진이 차지하는 높이. 짧은 화면에서도 얼굴이 보일 만큼은 남기고 나머지는 스크롤.
  static const _share = 0.64;
  static const _minPhoto = 220.0;

  final _done = <int, ui.Image>{};
  final List<GlobalKey> _names = [for (final _ in builtInCameras) GlobalKey()];
  ui.Image? _photo;
  int _index = 0;
  bool _original = false;

  /// 지금 화면에 있는 필터 사진. 고른 것이 다 입혀질 때까지 앞 사진을 둔다 —
  /// 그 사이 원본을 보이면 한 번 누를 때 두 번 바뀐다 (오너 갤럭시, 2026-12-26).
  int? _shown;
  final _failed = <int>{};
  bool _baking = false;

  @override
  void initState() {
    super.initState();
    unawaited(_bake());
  }

  @override
  void dispose() {
    _photo?.dispose();
    for (final image in _done.values) {
      image.dispose();
    }
    super.dispose();
  }

  /// 한 번에 하나씩 입힌다: 지금 고른 것 먼저, 그다음 가까운 이름부터 미리 (누르면 바로 바뀌게).
  Future<void> _bake() async {
    if (_baking) return;
    _baking = true;
    final luts = ref.read(lutCacheProvider);
    while (mounted) {
      final left = [
        for (final i in builtInCameras.indexed.map((e) => e.$1))
          if (!_done.containsKey(i) && !_failed.contains(i)) i,
      ]..sort((a, b) => (a - _index).abs().compareTo((b - _index).abs()));
      if (left.isEmpty) break;
      final i = left.first;
      try {
        final photo = _photo ??= await _load();
        if (!mounted) return;
        final c = builtInCameras[i];
        final f = FilterShelf.all.firstWhere((f) => f.id == c.filterId);
        final image = await bakeLook(photo, FilterLayer.camera(c, f, CameraLens.rear), luts);
        if (!mounted) return image.dispose();
        setState(() {
          _done[i] = image;
          if (i == _index) _shown = i;
        });
      } on Object {
        // 못 입히면 보이던 사진 그대로다. 시작하기는 그대로 된다.
        _failed.add(i);
      }
    }
    _baking = false;
  }

  static Future<ui.Image> _load() async {
    final data = await rootBundle.load(_asset);
    final codec = await ui.instantiateImageCodec(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
    final frame = await codec.getNextFrame();
    codec.dispose();
    return frame.image;
  }

  void _pick(int i) {
    if (i < 0 || i >= builtInCameras.length || i == _index) return;
    setState(() {
      _index = i;
      if (_done.containsKey(i)) _shown = i;
    });
    unawaited(_bake());
    if (_names[i].currentContext case final c?) {
      Scrollable.ensureVisible(c, alignment: 0.5, duration: BcMotion.baseValue);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final theme = Theme.of(context).textTheme;
    final image = _original ? null : _done[_shown];
    // 종이 테두리가 있는 카메라는 테두리까지 다 보이게.
    final framed = builtInCameras[_shown ?? _index].ops.containsKey('overlay.frame');
    return LayoutBuilder(
      builder: (context, box) => CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Semantics(
              image: true,
              label: cameraLabel(l, builtInCameras[_index].id),
              child: GestureDetector(
                key: const ValueKey('onboarding.photo'),
                onHorizontalDragEnd: (d) {
                  final v = d.primaryVelocity ?? 0;
                  if (v != 0) _pick(_index + (v < 0 ? 1 : -1));
                },
                onLongPressStart: (_) => setState(() => _original = true),
                onLongPressEnd: (_) => setState(() => _original = false),
                onLongPressCancel: () => setState(() => _original = false),
                child: ColoredBox(
                  color: p.surface,
                  child: SizedBox(
                    height: (box.maxHeight * _share).clamp(_minPhoto, double.infinity),
                    child: AnimatedSwitcher(
                      duration: BcMotion.crossfade,
                      // 앞 사진은 그대로 두고 새 사진만 위에 떠오른다 (둘 다 옅어지면 가운데에서 바탕이 비쳐 깜빡인다).
                      switchOutCurve: const Threshold(0),
                      child: ColoredBox(
                        key: ValueKey(image),
                        color: p.surface,
                        child: SizedBox.expand(
                          child: image == null
                              ? Image.asset(
                                  _asset,
                                  fit: BoxFit.cover,
                                  excludeFromSemantics: true,
                                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                                )
                              : RawImage(image: image, fit: framed ? BoxFit.contain : BoxFit.cover),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          SliverFillRemaining(
            hasScrollBody: false,
            child: SafeArea(
              top: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg),
                    child: Row(
                      children: [
                        for (final (i, c) in builtInCameras.indexed)
                          Semantics(
                            key: _names[i],
                            selected: i == _index,
                            button: true,
                            child: InkWell(
                              key: ValueKey('onboarding.camera.${c.id}'),
                              onTap: () => _pick(i),
                              child: Container(
                                constraints: const BoxConstraints(minHeight: BcSize.touchTarget),
                                alignment: Alignment.center,
                                padding: const EdgeInsets.symmetric(horizontal: BcSpace.sm),
                                child: DecoratedBox(
                                  // 고른 이름 = 먹색 + 밑줄 (색만으로 가르지 않는다).
                                  decoration: BoxDecoration(
                                    border: Border(
                                      bottom: BorderSide(
                                        width: 2,
                                        color: i == _index
                                            ? p.textPrimary
                                            : p.textPrimary.withValues(alpha: 0),
                                      ),
                                    ),
                                  ),
                                  child: Text(
                                    cameraLabel(l, c.id),
                                    style: theme.titleSmall?.copyWith(
                                      color: i == _index ? p.textPrimary : p.textSecondary,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(BcSpace.xxl, BcSpace.lg, BcSpace.xxl, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        KeepWordsText(
                          l.onboardingValueTitle(builtInCameras.length),
                          style: theme.headlineMedium,
                        ),
                        const SizedBox(height: BcSpace.xs),
                        KeepWordsText(l.onboardingValueBody, style: theme.bodyMedium),
                      ],
                    ),
                  ),
                  const Spacer(),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      BcSpace.xxl,
                      BcSpace.lg,
                      BcSpace.xxl,
                      BcSpace.lg,
                    ),
                    child: FilledButton(
                      onPressed: widget.onStart,
                      child: Text(l.onboardingStartButton),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AgeStep extends StatefulWidget {
  const new({required this.year, required this.onChanged, required this.onConfirm});

  final int year;
  final ValueChanged<int> onChanged;
  final VoidCallback onConfirm;

  @override
  State<_AgeStep> createState() => _AgeStepState();
}

class _AgeStepState extends State<_AgeStep> {
  static const double _row = BcSize.touchTarget;
  static const _rows = 5;

  final List<int> _years = [
    for (var y = DateTime.now().year - 4; y >= DateTime.now().year - 90; y--) y,
  ];
  late int _at = _years.indexOf(widget.year).clamp(0, _years.length - 1);
  late final FixedExtentScrollController _wheel = FixedExtentScrollController(initialItem: _at);

  @override
  void dispose() {
    _wheel.dispose();
    super.dispose();
  }

  void _landed(int i) {
    unawaited(HapticFeedback.selectionClick());
    setState(() => _at = i);
    widget.onChanged(_years[i]);
  }

  /// 위아래에 보이는 해를 누르면 그 해가 칸으로 온다 (밀어야만 하는 줄 모르는 사람도 고르게).
  void _tap(TapUpDetails d) {
    final to = _at + ((d.localPosition.dy - _row * _rows / 2) / _row).round();
    if (to == _at || to < 0 || to >= _years.length) return;
    _wheel.animateToItem(to, duration: BcMotion.baseValue, curve: Curves.easeOutCubic);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final theme = Theme.of(context).textTheme;
    return _StepScaffold(
      title: l.onboardingAgeTitle,
      body: l.onboardingAgeBody,
      primary: l.onboardingAgeContinue,
      onPrimary: widget.onConfirm,
      // 다섯 줄만. Center 가 없으면 남는 자리를 다 채워 어느 해를 고른 건지 안 보인다 (오너 갤럭시, 2026-12-26).
      child: Center(
        child: SizedBox(
          height: _row * _rows,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // 고른 해가 놓이는 칸.
              Container(
                key: const ValueKey('onboarding.year.slot'),
                height: _row,
                decoration: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(BcRadius.lg),
                ),
              ),
              GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTapUp: _tap,
                child: ListWheelScrollView.useDelegate(
                  itemExtent: _row,
                  physics: const FixedExtentScrollPhysics(),
                  controller: _wheel,
                  onSelectedItemChanged: _landed,
                  childDelegate: ListWheelChildBuilderDelegate(
                    childCount: _years.length,
                    builder: (context, i) => Center(
                      child: Text(
                        l.onboardingAgeYear(_years[i]),
                        style: i == _at
                            ? theme.titleLarge?.copyWith(color: p.textPrimary)
                            : theme.titleMedium?.copyWith(color: p.textTertiary),
                      ),
                    ),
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
