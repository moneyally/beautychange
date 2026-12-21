import 'dart:io';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/billing/entitlements_notifier.dart';
import 'package:beautychange/core/design/page_width.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/l10n/labels.g.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/widgets/bc_pressable.dart';
import 'package:beautychange/core/widgets/keep_words.dart';
import 'package:beautychange/core/widgets/photo_pick.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:beautychange/features/projects/project_repository.dart';
import 'package:beautychange/features/templates/template_shelf.dart';
import 'package:beautychange/features/templates/templates_page.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// 홈 (설계서 5.1, 오너 2026-12-21 메이투 배치 참고). 위에서부터:
/// 글자 로고 + PRO · 도구 묶음 4칸 2줄(선 아이콘) · 까만 '편집 시작' + '바로 찍기'(스크롤해도 위에 붙음)
/// · AI 템플릿 배너 · 이어서 편집 · AI 템플릿 묶음 줄 · 필터 묶음.
/// 배너·AI 줄은 서버가 있는 빌드에서만 보인다 (없는 기능을 보여주지 않는다).
class HomePage extends ConsumerWidget {
  const new({super.key});

  /// 홈 배너 사진 (가로 3:2, 얼굴은 오른쪽). 글자는 왼쪽에 앱이 얹는다.
  static const bannerAsset = 'assets/brand/home_hero.webp';

  /// 도구 아이콘. 묶음 id 마다 하나 (선 아이콘 — 메이투처럼 가볍게).
  static IconData toolIcon(ToolCategory c) => switch (c) {
    ToolCategory.beauty => Icons.face_retouching_natural_outlined,
    ToolCategory.reshape => Icons.face_outlined,
    ToolCategory.body => Icons.accessibility_new_outlined,
    ToolCategory.makeup => Icons.brush_outlined,
    ToolCategory.filter => Icons.filter_vintage_outlined,
    ToolCategory.adjust => Icons.tune_outlined,
    ToolCategory.edit => Icons.crop_outlined,
    ToolCategory.ai => Icons.auto_awesome_outlined,
  };

  /// 사진을 골라 편집기로. [category] 를 주면 그 도구 묶음이 펼쳐진 채 열린다.
  static Future<void> _edit(BuildContext context, WidgetRef ref, {ToolCategory? category}) async {
    // 앱 사진 격자(권한 안내 포함)로 고른다 — AI 템플릿·카메라와 같은 길.
    final picked = await pickPhotos(context, ref);
    final path = picked.firstOrNull;
    if (path == null || !context.mounted) return;
    ref.read(analyticsProvider).firstEditStart(source: EvFirstEditStartSource.gallery);
    await context.push(Routes.editorWith(source: path, category: category));
  }

  /// 홈에 보일 도구 묶음: 편집기에서 실제로 열 수 있는 도구가 하나라도 있는 묶음만
  /// (눌러도 빈 묶음이 열리는 칸을 만들지 않는다).
  /// [full] = 네이티브 엔진이 붙은 빌드. 아니면 실시간 렌더러가 그리는 도구가 있는 묶음만 (ADR 0016).
  static List<ToolCategory> shownCategories(ToolRegistry registry, {required bool full}) => [
    for (final c in ToolCategory.values)
      if (registry.byCategory(c).any((t) => editorSupports(t) && (full || liveSupportsTool(t)))) c,
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final theme = Theme.of(context);
    final projects = ref.watch(projectsProvider).value ?? const [];
    final ai = ref.watch(aiApiProvider) != null;
    final templates = ai ? ref.watch(aiTemplatesProvider) : const <AiTemplateDef>[];
    final aiCategories = {for (final t in templates) t.category}.toList();
    final pro = ref.watch(entitlementsProvider).isPro;
    const side = EdgeInsets.symmetric(horizontal: BcSpace.lg);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(BcSpace.lg, BcSpace.lg, BcSpace.sm, BcSpace.sm),
              sliver: SliverToBoxAdapter(
                child: Row(
                  children: [
                    // 글자 대신 앱 아이콘 (오너 2026-12-21). 읽어 주기는 앱 이름.
                    Semantics(
                      header: true,
                      label: l.appName,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(BcRadius.sm),
                        child: Image.asset(
                          'assets/brand/app_mark.png',
                          key: const ValueKey('home.mark'),
                          width: BcSize.homeMark,
                          height: BcSize.homeMark,
                          excludeFromSemantics: true,
                        ),
                      ),
                    ),
                    const Spacer(),
                    if (!pro)
                      _ProPill(onTap: () => context.push(Routes.paywallFor(EvTrigger.home))),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: BcSpace.sm, vertical: BcSpace.sm),
              // 폰 4칸, 넓은 화면(600dp↑) 5칸. 칸 높이는 고정 — 화면이 넓어도 칸이 커지지 않게.
              sliver: SliverLayoutBuilder(
                builder: (context, box) => SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: isWideWidth(box.crossAxisExtent) ? 5 : 4,
                    mainAxisExtent: _ToolCell.extentOf(context),
                  ),
                  delegate: SliverChildListDelegate([
                    for (final c in shownCategories(
                      ref.watch(toolRegistryProvider),
                      full: ref.watch(fullEngineProvider),
                    ))
                      _ToolCell(
                        key: ValueKey('home.tool.${c.name}'),
                        icon: toolIcon(c),
                        label: toolCategoryLabel(l, c),
                        onTap: () => _edit(context, ref, category: c),
                      ),
                    // 도구 칸 뒤에 바로 가는 칸: 카메라 · AI 탭(서버 있을 때) · 나의 작업.
                    _ToolCell(
                      key: const ValueKey('home.go.camera'),
                      icon: Icons.photo_camera_outlined,
                      label: l.tabCamera,
                      onTap: () => context.push(Routes.camera),
                    ),
                    if (ai)
                      _ToolCell(
                        key: const ValueKey('home.go.ai'),
                        icon: Icons.auto_awesome_outlined,
                        label: l.tabAi,
                        onTap: () => context.go(Routes.ai),
                      ),
                    _ToolCell(
                      key: const ValueKey('home.go.projects'),
                      icon: Icons.collections_outlined,
                      label: l.myWorks,
                      onTap: () => context.push(Routes.projects),
                    ),
                  ]),
                ),
              ),
            ),
            SliverPersistentHeader(
              pinned: true,
              delegate: _EntryBar(
                height: _EntryBar.heightOf(context),
                canvas: p.canvas,
                onEdit: () => _edit(context, ref),
                onCamera: () => context.push(Routes.camera),
                editLabel: l.homeStartEditButton,
                cameraLabel: l.homeCameraCta,
              ),
            ),
            if (ai)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(BcSpace.lg, BcSpace.lg, BcSpace.lg, 0),
                sliver: SliverToBoxAdapter(
                  child: _Banner(onTap: () => context.go(Routes.templates)),
                ),
              ),
            if (projects.isNotEmpty) ...[
              SliverToBoxAdapter(child: _SectionTitle(l.homeContinueTitle)),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: BcSize.filterThumbH,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: side,
                    itemCount: projects.length.clamp(0, 10),
                    separatorBuilder: (_, _) => const SizedBox(width: BcSpace.sm),
                    itemBuilder: (context, i) => GestureDetector(
                      onTap: () => context.push(Routes.editorWith(project: projects[i].id)),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(BcRadius.md),
                        child: Image.file(
                          File(projects[i].sourcePath),
                          width: BcSize.filterThumbW,
                          fit: BoxFit.cover,
                          cacheWidth: 288,
                          errorBuilder: (_, _, _) =>
                              Container(width: BcSize.filterThumbW, color: p.surface),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ] else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(BcSpace.lg, BcSpace.xl, BcSpace.lg, 0),
                sliver: SliverToBoxAdapter(
                  child: KeepWordsText(l.homeEmptyProjects, style: theme.textTheme.bodyMedium),
                ),
              ),
            if (aiCategories.isNotEmpty)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(BcSpace.lg, BcSpace.xxl, BcSpace.lg, 0),
                sliver: SliverList.list(
                  children: [
                    for (final c in aiCategories)
                      AiCategoryRow(
                        category: c,
                        templates: [
                          for (final t in templates)
                            if (t.category == c) t,
                        ],
                        onSeeAll: () {
                          ref.read(aiTemplatesCategoryProvider.notifier).set(aiKey(c));
                          context.go(Routes.templates);
                        },
                      ),
                  ],
                ),
              ),
            SliverToBoxAdapter(child: _SectionTitle(l.homeTrending)),
            SliverToBoxAdapter(
              child: SizedBox(
                height: BcSize.touchTarget,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: side,
                  itemCount: builtInFilterCategories.length,
                  separatorBuilder: (_, _) => const SizedBox(width: BcSpace.sm),
                  itemBuilder: (context, i) {
                    final c = builtInFilterCategories[i];
                    final first = builtInFilters.firstWhere((f) => f.category == c.id);
                    return OutlinedButton(
                      onPressed: () => context.push(Routes.cameraWith(filterId: first.id)),
                      child: Text(filterCategoryLabel(l, c.id)),
                    );
                  },
                ),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: BcSpace.xxl)),
          ],
        ),
      ),
    );
  }
}

/// 오른쪽 위 PRO 알약 (아직 PRO 가 아닐 때만). 장미색 그라데이션.
class _ProPill extends StatelessWidget {
  const new({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    return Semantics(
      button: true,
      label: l.homeProTooltip,
      excludeSemantics: true,
      child: Tooltip(
        message: l.homeProTooltip,
        child: BcPressable(
          child: InkWell(
            onTap: onTap,
            customBorder: const StadiumBorder(),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: BcSize.touchTarget),
              child: Center(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(BcRadius.pill),
                    gradient: LinearGradient(colors: [p.accent, p.accentText]),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: BcSpace.lg,
                      vertical: BcSpace.xs,
                    ),
                    child: Text(
                      'PRO',
                      style: Theme.of(context).textTheme.labelLarge
                          ?.copyWith(color: p.onAccent, fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 도구 칸 하나: 선 아이콘 + 아래 글자.
class _ToolCell extends StatelessWidget {
  const new({super.key, required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  /// 칸 높이 / 너비. 글자가 커지면 칸도 키워 두 줄까지 넣는다.
  /// 칸 높이 (글자 배율만큼 늘어난다).
  static double extentOf(BuildContext context) => BcSize.homeToolCell * heightFactor(context);

  static double heightFactor(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(BcType.label.size) / BcType.label.size;
    return 0.9 + 0.35 * (scale - 1).clamp(0, 2);
  }

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    return BcPressable(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(BcRadius.md),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: BcSpace.xxs, vertical: BcSpace.xs),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: BcSize.homeToolIcon, color: p.textPrimary),
              const SizedBox(height: BcSpace.xs),
              Flexible(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelMedium,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 까만 '편집 시작' + 밝은 '바로 찍기'. 스크롤하면 화면 위에 붙어 있다 (메이투처럼).
class _EntryBar extends SliverPersistentHeaderDelegate {
  new({
    required this.height,
    required this.canvas,
    required this.onEdit,
    required this.onCamera,
    required this.editLabel,
    required this.cameraLabel,
  });

  final double height;
  final Color canvas;
  final VoidCallback onEdit;
  final VoidCallback onCamera;
  final String editLabel;
  final String cameraLabel;

  static double heightOf(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(BcType.headline.size) * 2.2 + BcSpace.lg * 2;

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  bool shouldRebuild(_EntryBar old) =>
      old.height != height ||
      old.canvas != canvas ||
      old.editLabel != editLabel ||
      old.cameraLabel != cameraLabel;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    final p = BcTheme.of(context);
    final style = Theme.of(context).textTheme.titleMedium;
    Widget button({
      required String label,
      required IconData icon,
      required Color bg,
      required Color fg,
      required VoidCallback onTap,
    }) => Expanded(
      child: BcPressable(
        child: Material(
          color: bg,
          borderRadius: BorderRadius.circular(BcRadius.xl),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(BcRadius.xl),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: BcSpace.md),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, color: fg),
                      const SizedBox(width: BcSpace.sm),
                      Text(label, style: style?.copyWith(color: fg)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return ColoredBox(
      color: canvas,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg, vertical: BcSpace.sm),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            button(
              label: editLabel,
              icon: Icons.photo_library_outlined,
              bg: p.textPrimary,
              fg: p.canvas,
              onTap: onEdit,
            ),
            const SizedBox(width: BcSpace.md),
            button(
              label: cameraLabel,
              icon: Icons.photo_camera_outlined,
              bg: p.surface,
              fg: p.textPrimary,
              onTap: onCamera,
            ),
          ],
        ),
      ),
    );
  }
}

/// AI 템플릿 소개 배너: 사진 오른쪽 얼굴, 왼쪽 어두운 막 위 흰 글자 + 알약 버튼.
class _Banner extends StatelessWidget {
  const new({required this.onTap});

  final VoidCallback onTap;

  /// 배너 비율 (가로 / 세로).
  static double aspectFor(double width) => HomeBannerRatio.of(width);

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        final dpr = MediaQuery.devicePixelRatioOf(context);
        return BcPressable(
          child: Material(
            color: p.surface,
            borderRadius: BorderRadius.circular(BcRadius.xl),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              // 높이는 글자가 정한다 (최소는 배너 비율). 글자를 키워도 잘리지 않는다.
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: box.maxWidth / aspectFor(box.maxWidth)),
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: Image.asset(
                        HomePage.bannerAsset,
                        key: const ValueKey('home.banner'),
                        fit: BoxFit.cover,
                        alignment: const Alignment(0.6, -0.4),
                        cacheWidth: (box.maxWidth * dpr).round(),
                        excludeFromSemantics: true,
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      ),
                    ),
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            stops: const [0, 0.65],
                            colors: [p.scrim, p.scrim.withValues(alpha: 0)],
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(BcSpace.lg),
                      child: FractionallySizedBox(
                        widthFactor: 0.62,
                        alignment: Alignment.centerLeft,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: box.maxWidth / aspectFor(box.maxWidth) - BcSpace.lg * 2,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              KeepWordsText(
                                l.homeBannerTitle,
                                style: theme.textTheme.titleLarge?.copyWith(
                                  color: p.onCamera,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: BcSpace.xs),
                              KeepWordsText(
                                l.homeBannerBody,
                                style: theme.textTheme.bodyMedium?.copyWith(color: p.onCameraMuted),
                              ),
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
                                  child: Text(
                                    l.homeBannerButton,
                                    style: theme.textTheme.labelMedium?.copyWith(color: p.camera),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const new(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(BcSpace.lg, BcSpace.xxl, BcSpace.lg, BcSpace.md),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );
}

/// 홈 배너 비율 (가로/세로). 넓은 화면(600dp↑)에서는 더 납작하게 — 배너가 화면을 다 차지하지 않게.
abstract final class HomeBannerRatio {
  static const double phone = 16 / 10;
  static const double wide = 21 / 9;

  static double of(double width) => isWideWidth(width) ? wide : phone;
}
