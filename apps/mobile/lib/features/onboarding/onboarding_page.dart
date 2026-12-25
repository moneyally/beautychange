import 'dart:ui' show ImageFilter;

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/widgets/keep_words.dart';
import 'package:beautychange/core/widgets/photo_pick.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

enum _Step { value, goal, age, tooYoung, pick }

/// 첫 실행 온보딩 (설계서 3장). 권한은 묻지 않는다: 사진은 시스템 선택기, 카메라는 카메라 탭에서.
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

  /// 한 단계 뒤로. 나이 안내·사진 고르기에서는 나이로, 나이에서는 목표로.
  void _back() => _go(switch (_step) {
    _Step.value || _Step.goal => _Step.value,
    _Step.age => _Step.goal,
    _Step.tooYoung || _Step.pick => _Step.age,
  });

  void _go(_Step next) {
    setState(() => _step = next);
    ref.read(analyticsProvider).onboardingStepView(step: next.index);
  }

  void _confirmAge() {
    final settings = AppSettings(birthYear: _year);
    // 올해 15살이 안 되면 시작하지 않는다 (ADR 0044). 고른 해도 저장하지 않는다 — 잘못 골랐으면 다시 고른다.
    if (settings.ageBand(DateTime.now()) == AgeBand.under14) return _go(_Step.tooYoung);
    ref.read(appSettingsProvider.notifier).update((s) => s.copyWith(birthYear: _year));
    _go(_Step.pick);
  }

  Future<void> _pick() async {
    // 앱 사진 격자(권한 안내 포함)로 — 홈·카메라·AI 와 같은 길. 권한이 없으면 시스템 선택기.
    final path = (await pickPhotos(context, ref)).firstOrNull;
    if (path == null || !mounted) return;
    ref.read(analyticsProvider)
      ..onboardingComplete()
      ..firstEditStart(source: EvFirstEditStartSource.gallery);
    ref.read(appSettingsProvider.notifier).completeOnboarding();
    context.go(Routes.editorWith(source: path));
  }

  void _finishWithoutPhoto() {
    ref.read(analyticsProvider).onboardingComplete();
    ref.read(appSettingsProvider.notifier).completeOnboarding();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    // 처음 화면은 어두운 판 + 위쪽 장미빛 번짐 (메이투 배치 참고, 오너 2026-12-21). 사진 없이 토큰 색으로 그린다.
    // 시스템 뒤로 = 앞 단계 (첫 단계에서만 앱을 닫는다, 설계서 1장).
    return PopScope(
      canPop: _step == _Step.value,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Theme(
        data: buildTheme(Brightness.dark),
        child: Builder(
          builder: (context) => AnnotatedRegion<SystemUiOverlayStyle>(
            value: statusBarOn(Brightness.dark),
            child: Scaffold(
              body: Stack(
                children: [
                  const Positioned.fill(child: OnboardingGlow()),
                  SafeArea(
                    child: AnimatedSwitcher(
                      duration: BcMotion.baseValue,
                      child: KeyedSubtree(
                        key: ValueKey(_step),
                        child: switch (_step) {
                          _Step.value => _ValueStep(onStart: () => _go(_Step.goal)),
                          _Step.goal => _GoalStep(
                            onPicked: (goal) {
                              if (goal != null) {
                                ref
                                    .read(appSettingsProvider.notifier)
                                    .update((s) => s.copyWith(goal: goal));
                              }
                              _go(_Step.age);
                            },
                          ),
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
                          _Step.pick => _StepScaffold(
                            title: l.onboardingPickTitle,
                            primary: l.onboardingPickButton,
                            onPrimary: _pick,
                            secondary: l.onboardingSkip,
                            onSecondary: _finishWithoutPhoto,
                          ),
                        },
                      ),
                    ),
                  ),
                ],
              ),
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
    required this.primary,
    required this.onPrimary,
    this.body,
    this.secondary,
    this.onSecondary,
    this.child,
  });

  final String title;
  final String? body;
  final String primary;
  final VoidCallback onPrimary;
  final String? secondary;
  final VoidCallback? onSecondary;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // 글자를 크게 키운 기기에서도 넘치지 않게: 화면에 맞으면 버튼이 아래에 붙고, 넘치면 통째로 스크롤.
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            BcSpace.xxl,
            OnboardingGlow.titleTop(context),
            BcSpace.xxl,
            0,
          ),
          sliver: SliverFillRemaining(
            hasScrollBody: false,
            // 아래 여백은 안쪽에 둔다. 바깥(SliverPadding)에 두면 남은 높이에 안 쳐서 버튼이 화면 끝에 붙는다.
            child: Padding(
              padding: const EdgeInsets.only(bottom: BcSpace.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  KeepWordsText(
                    title,
                    style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  if (body != null) ...[
                    const SizedBox(height: BcSpace.md),
                    KeepWordsText(body!, style: theme.textTheme.bodyMedium),
                  ],
                  const SizedBox(height: BcSpace.xxl),
                  Expanded(child: child ?? const SizedBox.shrink()),
                  FilledButton(onPressed: onPrimary, child: Text(primary)),
                  if (secondary != null) ...[
                    const SizedBox(height: BcSpace.xs),
                    TextButton(onPressed: onSecondary, child: Text(secondary!)),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ValueStep extends StatelessWidget {
  const new({required this.onStart});

  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final cards = [
      (Icons.face_retouching_natural, l.onboardingCardSkin),
      (Icons.straighten, l.onboardingCardShape),
      (Icons.swipe, l.onboardingCardFilter),
    ];
    return _StepScaffold(
      title: l.onboardingValueTitle,
      body: l.onboardingValueBody,
      primary: l.onboardingStartButton,
      onPrimary: onStart,
      child: Column(
        children: [
          for (final (icon, text) in cards)
            Container(
              margin: const EdgeInsets.only(bottom: BcSpace.md),
              padding: const EdgeInsets.all(BcSpace.lg),
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(BcRadius.lg),
              ),
              child: Row(
                children: [
                  Icon(icon, color: p.accentText),
                  const SizedBox(width: BcSpace.md),
                  Expanded(child: Text(text, style: Theme.of(context).textTheme.bodyLarge)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _GoalStep extends StatelessWidget {
  const new({required this.onPicked});

  final ValueChanged<String?> onPicked;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final goals = [
      ('selfie', l.onboardingGoalSelfie),
      ('profile', l.onboardingGoalProfile),
      ('sns', l.onboardingGoalSns),
      ('selling', l.onboardingGoalSelling),
    ];
    return _StepScaffold(
      title: l.onboardingGoalTitle,
      primary: l.onboardingSkip,
      onPrimary: () => onPicked(null),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (id, label) in goals)
            Padding(
              padding: const EdgeInsets.only(bottom: BcSpace.sm),
              child: OutlinedButton(onPressed: () => onPicked(id), child: Text(label)),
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

/// 처음 화면 위쪽 장미빛 번짐: 흐린 색 덩어리 셋을 겹쳐 그리고 아래로 바탕색에 녹인다.
class OnboardingGlow extends StatelessWidget {
  const new({super.key});

  /// 번짐이 차지하는 화면 높이 몫.
  static const share = 0.42;

  /// 번짐 흐림 세기.
  static const blur = 60.0;

  /// 제목이 시작하는 높이: 번짐 아랫단에 걸치게. 짧은 화면에선 줄인다.
  static double titleTop(BuildContext context) {
    final h = MediaQuery.sizeOf(context).height;
    return (h * share * 0.55).clamp(BcSpace.huge, BcSpace.huge * 4);
  }

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    return LayoutBuilder(
      builder: (_, box) {
        final w = box.maxWidth;
        final h = box.maxHeight * share;
        Widget blob(double left, double top, double bw, double bh, Color c) => Positioned(
          left: left,
          top: top,
          width: bw,
          height: bh,
          child: DecoratedBox(
            decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(bh)),
          ),
        );
        return IgnorePointer(
          child: Stack(
            children: [
              SizedBox(
                width: w,
                height: h,
                child: ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      blob(-w * 0.2, -h * 0.35, w * 1.4, h * 0.7, p.onAccentSoft),
                      blob(-w * 0.1, h * 0.05, w * 1.2, h * 0.55, p.accent),
                      blob(w * 0.35, h * 0.3, w * 0.9, h * 0.4, p.accentText),
                    ],
                  ),
                ),
              ),
              SizedBox(
                width: w,
                height: h,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: const [0.35, 1],
                      colors: [p.canvas.withValues(alpha: 0), p.canvas],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
