import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/l10n/camera_labels.g.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/state/providers.dart';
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
    if (settings.ageBand(DateTime.now()) == AgeBand.under14) return _go(_Step.tooYoung);
    ref.read(appSettingsProvider.notifier).update((s) => s.copyWith(birthYear: _year));
    ref.read(analyticsProvider).onboardingComplete();
    // 끝났다고 적으면 라우터가 홈으로 보낸다.
    ref.read(appSettingsProvider.notifier).completeOnboarding();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    // 시스템 뒤로 = 앞 단계 (첫 단계에서만 앱을 닫는다, 설계서 1장).
    return PopScope(
      canPop: _step == _Step.value,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        // 첫 단계는 사진의 밝은 하늘이 시계 뒤에 온다 → 화면이 어두워도 검은 시계.
        value: statusBarOn(_step == _Step.value ? Brightness.light : Theme.of(context).brightness),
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
  Future<void> _queue = Future.syncValue(null);

  @override
  void initState() {
    super.initState();
    _bake(0);
  }

  @override
  void dispose() {
    _photo?.dispose();
    for (final image in _done.values) {
      image.dispose();
    }
    super.dispose();
  }

  /// 한 번에 하나씩 입힌다 (빨리 넘겨도 폰이 버벅이지 않게). 넘기는 사이 필요 없어진 것은 건너뛴다.
  void _bake(int i) {
    _queue = _queue.then((_) async {
      if (!mounted || i != _index || _done.containsKey(i)) return;
      final luts = ref.read(lutCacheProvider);
      try {
        final photo = _photo ??= await _load();
        if (!mounted) return;
        final c = builtInCameras[i];
        final f = builtInFilters.firstWhere((f) => f.id == c.filterId);
        final image = await bakeLook(photo, FilterLayer.camera(c, f, CameraLens.rear), luts);
        if (!mounted) return image.dispose();
        setState(() => _done[i] = image);
      } on Object {
        // 못 입히면 사진 그대로 보인다. 시작하기는 그대로 된다.
      }
    });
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
    setState(() => _index = i);
    _bake(i);
    if (_names[i].currentContext case final c?) {
      Scrollable.ensureVisible(c, alignment: 0.5, duration: BcMotion.baseValue);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final theme = Theme.of(context).textTheme;
    final image = _original ? null : _done[_index];
    // 종이 테두리가 있는 카메라는 테두리까지 다 보이게.
    final framed = builtInCameras[_index].ops.containsKey('overlay.frame');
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
                      child: SizedBox.expand(
                        key: ValueKey(image),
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

class _AgeStep extends StatelessWidget {
  const new({required this.year, required this.onChanged, required this.onConfirm});

  final int year;
  final ValueChanged<int> onChanged;
  final VoidCallback onConfirm;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final now = DateTime.now().year;
    final years = [for (var y = now - 4; y >= now - 90; y--) y];
    return _StepScaffold(
      title: l.onboardingAgeTitle,
      body: l.onboardingAgeBody,
      primary: l.onboardingAgeContinue,
      onPrimary: onConfirm,
      // 바퀴는 높이가 정해져야 한다 (밖이 스크롤일 때 크기를 못 정함).
      child: SizedBox(
        height: BcSize.touchTarget * 5,
        child: ListWheelScrollView.useDelegate(
          itemExtent: BcSize.touchTarget,
          physics: const FixedExtentScrollPhysics(),
          controller: FixedExtentScrollController(
            initialItem: years.indexOf(year).clamp(0, years.length - 1),
          ),
          onSelectedItemChanged: (i) => onChanged(years[i]),
          childDelegate: ListWheelChildBuilderDelegate(
            childCount: years.length,
            builder: (context, i) => Center(
              child: Text(
                l.onboardingAgeYear(years[i]),
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
