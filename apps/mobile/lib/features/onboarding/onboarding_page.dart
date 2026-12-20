import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/widgets/photo_source.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

enum _Step { value, goal, age, guardian, pick }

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

  void _go(_Step next) {
    setState(() => _step = next);
    ref.read(analyticsProvider).onboardingStepView(step: next.index);
  }

  void _confirmAge() {
    ref.read(appSettingsProvider.notifier).update((s) => s.copyWith(birthYear: _year));
    final band = ref.read(appSettingsProvider).ageBand(DateTime.now());
    _go(band == AgeBand.under14 ? _Step.guardian : _Step.pick);
  }

  Future<void> _pick() async {
    final path = await pickPhotoFromSystem();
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
    return Scaffold(
      body: SafeArea(
        child: AnimatedSwitcher(
          duration: BcMotion.baseValue,
          child: KeyedSubtree(
            key: ValueKey(_step),
            child: switch (_step) {
              _Step.value => _ValueStep(onStart: () => _go(_Step.goal)),
              _Step.goal => _GoalStep(
                onPicked: (goal) {
                  if (goal != null) {
                    ref.read(appSettingsProvider.notifier).update((s) => s.copyWith(goal: goal));
                  }
                  _go(_Step.age);
                },
              ),
              _Step.age => _AgeStep(
                year: _year,
                onChanged: (y) => _year = y,
                onConfirm: _confirmAge,
              ),
              _Step.guardian => _StepScaffold(
                title: l.guardianTitle,
                body: l.guardianBody,
                primary: l.commonContinue,
                onPrimary: () => _go(_Step.pick),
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
          padding: const EdgeInsets.fromLTRB(BcSpace.xxl, BcSpace.huge, BcSpace.xxl, BcSpace.lg),
          sliver: SliverFillRemaining(
            hasScrollBody: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(title, style: theme.textTheme.headlineMedium),
                if (body != null) ...[
                  const SizedBox(height: BcSpace.md),
                  Text(body!, style: theme.textTheme.bodyMedium),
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
