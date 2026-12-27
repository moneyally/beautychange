import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/billing/entitlements_notifier.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/l10n/labels.g.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/widgets/bc_pressable.dart';
import 'package:beautychange/core/widgets/bc_wordmark.dart';
import 'package:beautychange/core/widgets/keep_words.dart';
import 'package:beautychange/core/widgets/photo_pick.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:beautychange/features/batch/batch_look.dart';
import 'package:beautychange/features/home/home_banner.dart';
import 'package:beautychange/features/home/home_cameras.dart';
import 'package:beautychange/features/home/home_film.dart';
import 'package:beautychange/features/home/launch_film.dart';
import 'package:beautychange/features/projects/project_repository.dart';
import 'package:beautychange/features/templates/template_shelf.dart';
import 'package:beautychange/features/templates/templates_page.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// 홈 (설계서 5.1, docs/design/CAMERA_REMODEL_PLAN.md ⑤ — 오너 2026-12-25). 위에서부터:
/// 제목(뭘로 찍을까요) + PRO · 카메라 카드 줄 · 큰 여섯(사진 보정·꾸미기·영상 보정·증명사진·콜라주·AI) · 내 필름
/// · 넘어가는 배너(HomeBanner) · AI 템플릿 묶음 줄 · 필터 묶음. 찍기는 아래 탭 가운데 셔터로도.
/// AI 배너 장·AI 줄은 서버가 있는 빌드에서만 보인다 (없는 기능을 보여주지 않는다).
class HomePage extends ConsumerWidget {
  const new({super.key});

  /// 콜라주: 사진을 여러 장 고르면 바로 한 장으로 놓인 화면.
  static Future<void> _collage(BuildContext context, WidgetRef ref) async {
    final picked = await pickPhotos(context, ref, max: collageMaxPhotos);
    if (picked.isEmpty || !context.mounted) return;
    await context.push(Routes.collageWith(picked));
  }

  /// 사진을 골라 편집기로. [category] 를 주면 그 도구 묶음이 펼쳐진 채 열린다.
  static Future<void> _edit(BuildContext context, WidgetRef ref, {ToolCategory? category}) async {
    // 앱 사진 격자(권한 안내 포함)로 고른다 — AI 템플릿·카메라와 같은 길.
    // [사진 보정]은 한 장을 누르면 바로 편집기, '여러 장'을 켜고 고르면 한 번에 보정하는 화면.
    final picked = await pickPhotos(
      context,
      ref,
      max: category == null ? batchMaxPhotos : 1,
      oneFirst: true,
    );
    final path = picked.firstOrNull;
    if (path == null || !context.mounted) return;
    ref.read(analyticsProvider).firstEditStart(source: EvFirstEditStartSource.gallery);
    if (picked.length > 1) {
      await context.push(Routes.batchWith(picked));
      return;
    }
    await context.push(Routes.editorWith(source: path, category: category));
  }

  /// 배너 한 장을 눌렀을 때: 보여 준 그 기능으로 바로 간다.
  static Future<void> _openSlide(BuildContext context, WidgetRef ref, HomeSlide b) async {
    ref.read(analyticsProvider).homeBannerTap(banner: b.event);
    switch (b) {
      case HomeSlide.scene:
        context.go(Routes.templates);
      case HomeSlide.effects:
        await context.push(Routes.cameraWith(faceEffects: true));
      case HomeSlide.makeup:
        await _edit(context, ref, category: ToolCategory.makeup);
      case HomeSlide.film:
        ref.read(aiTemplatesCategoryProvider.notifier).set(filterKey('film'));
        context.go(Routes.templates);
      case HomeSlide.beauty:
        await _edit(context, ref, category: ToolCategory.beauty);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final projects = ref.watch(projectsProvider).value ?? const [];
    final ai = ref.watch(aiApiProvider) != null;
    final templates = ai ? ref.watch(aiTemplatesProvider) : const <AiTemplateDef>[];
    final aiCategories = {for (final t in templates) t.category}.toList();
    final pro = ref.watch(entitlementsProvider).isPro;
    const side = EdgeInsets.symmetric(horizontal: BcSpace.xl);
    return LaunchFilmGate(
      projects: projects,
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(BcSpace.xl, BcSpace.md, BcSpace.lg, 0),
                sliver: SliverToBoxAdapter(
                  child: Row(
                    children: [
                      // 로고 글자 (ADR 0074). 읽어 주기는 앱 이름.
                      // 좁은 폰·아주 큰 글씨에선 PRO 에 자리를 내주고 줄어든다.
                      const Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: AlignmentDirectional.centerStart,
                          child: BcWordmark(key: ValueKey('home.mark')),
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
                padding: const EdgeInsets.fromLTRB(BcSpace.xl, BcSpace.lg, BcSpace.xl, 0),
                sliver: SliverToBoxAdapter(
                  child: Semantics(
                    header: true,
                    child: KeepWordsText(l.homeCamerasTitle, style: theme.textTheme.headlineMedium),
                  ),
                ),
              ),
              SliverToBoxAdapter(child: _SectionTitle(l.homeCameraRowTitle)),
              SliverToBoxAdapter(
                child: HomeCameras(
                  projects: projects,
                  onTap: (c) =>
                      context.push(Routes.cameraWith(filterId: FilterSlot.cameraSlotId(c.id))),
                ),
              ),
              SliverToBoxAdapter(child: _SectionTitle(l.homeMakeTitle)),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: BcSpace.xl),
                sliver: SliverToBoxAdapter(
                  // 큰 여섯. 나머지 도구는 편집기 안 탭에 다 있다.
                  child: _ToolGrid(
                    cells: [
                      _ToolCell(
                        key: const ValueKey('home.go.edit'),
                        icon: Icons.tune,
                        label: l.homeStartEditButton,
                        onTap: () => _edit(context, ref),
                      ),
                      _ToolCell(
                        key: const ValueKey('home.go.decor'),
                        icon: Icons.draw_outlined,
                        label: toolCategoryLabel(l, ToolCategory.decor),
                        onTap: () => _edit(context, ref, category: ToolCategory.decor),
                      ),
                      _ToolCell(
                        key: const ValueKey('home.go.video'),
                        icon: Icons.movie_filter_outlined,
                        label: l.videoEditTitle,
                        onTap: () => context.push(Routes.video),
                      ),
                      _ToolCell(
                        key: const ValueKey('home.go.idPhoto'),
                        icon: Icons.badge_outlined,
                        label: l.idPhotoTitle,
                        onTap: () => context.push(Routes.idPhoto),
                      ),
                      _ToolCell(
                        key: const ValueKey('home.go.collage'),
                        icon: Icons.dashboard_outlined,
                        label: l.collageTitle,
                        onTap: () => _collage(context, ref),
                      ),
                      if (ai)
                        _ToolCell(
                          key: const ValueKey('home.go.ai'),
                          icon: Icons.add_photo_alternate_outlined,
                          label: l.homeAiMake,
                          onTap: () => context.go(Routes.ai),
                        )
                      else
                        _ToolCell(
                          key: const ValueKey('home.go.templates'),
                          icon: Icons.grid_view_outlined,
                          label: l.tabTemplates,
                          onTap: () => context.go(Routes.templates),
                        ),
                    ],
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: _SectionTitle(
                  l.homeFilmTitle,
                  action: projects.isEmpty
                      ? null
                      : TextButton(
                          key: const ValueKey('home.go.projects'),
                          onPressed: () => context.push(Routes.projects),
                          child: Text(l.homeSeeAll),
                        ),
                ),
              ),
              SliverToBoxAdapter(
                child: HomeFilm(
                  projects: projects,
                  onOpen: (x) => context.push(Routes.editorWith(project: x.id)),
                  onStart: () => _edit(context, ref),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(BcSpace.xl, BcSpace.xxl, BcSpace.xl, 0),
                sliver: SliverToBoxAdapter(
                  child: HomeBanner(
                    slides: [
                      for (final b in HomeSlide.values)
                        if (b.shown(ai: ai)) b,
                    ],
                    onTap: (b) => _openSlide(context, ref, b),
                  ),
                ),
              ),
              if (aiCategories.isNotEmpty)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(BcSpace.xl, BcSpace.xxl, BcSpace.xl, 0),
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
                      final first = FilterShelf.shown.firstWhere((f) => f.category == c.id);
                      return OutlinedButton(
                        onPressed: () => context.push(Routes.cameraWith(filterId: first.id)),
                        child: Text(filterCategoryLabel(l, c.id)),
                      );
                    },
                  ),
                ),
              ),
              // 떠 있는 탭 알약 밑으로 내용이 지나가도 끝은 알약 위에서 멈춘다 (ADR 0074).
              SliverToBoxAdapter(
                child: SizedBox(height: BcSpace.xxl + MediaQuery.paddingOf(context).bottom),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 오른쪽 위 PRO 알약 (아직 PRO 가 아닐 때만): 떠 있는 둥근 단추와 같은 모양 — 바탕색 + 얇은 선 (ADR 0074).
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
          child: Material(
            color: p.canvas,
            elevation: 2,
            shadowColor: p.shadow,
            shape: StadiumBorder(side: BorderSide(color: p.glassEdge)),
            child: InkWell(
              onTap: onTap,
              customBorder: const StadiumBorder(),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: BcSize.roundButton,
                  minWidth: BcSize.touchTarget + BcSpace.lg,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg),
                  child: Center(
                    widthFactor: 1,
                    child: Text(
                      'PRO',
                      style: Theme.of(context).textTheme.labelLarge
                          ?.copyWith(fontWeight: FontWeight.w700),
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

/// 만들기 여섯 (ADR 0074): 상자 없이 아이콘 + 이름 한 줄, 두 칸씩, 줄 아래 얇은 선.
/// 넓은 화면은 세 칸, 글씨를 아주 크게 쓰면 한 칸 (이름이 잘리지 않게).
class _ToolGrid extends StatelessWidget {
  const new({required this.cells});

  final List<_ToolCell> cells;

  /// 한 칸이 가져야 할 가장 좁은 폭 (글자 크기에 따라 같이 커진다).
  static const double minCell = 80;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final need = MediaQuery.textScalerOf(context).scale(minCell);
      bool fits(int n) => n * need + (n - 1) * BcSpace.md <= box.maxWidth;
      // 넓으면 한 줄에 다, 폰은 셋씩 두 줄, 글자가 아주 크면 둘씩. 칸은 넓어져도 위아래로 커지지 않는다.
      final each = fits(cells.length)
          ? cells.length
          : fits(3)
          ? 3
          : 2;
      return Column(
        mainAxisSize: MainAxisSize.min,
        spacing: BcSpace.sm,
        children: [
          for (var from = 0; from < cells.length; from += each)
            Row(
              spacing: BcSpace.md,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = from; i < from + each; i++)
                  Expanded(child: i < cells.length ? cells[i] : const SizedBox.shrink()),
              ],
            ),
        ],
      );
    },
  );
}

class _ToolCell extends StatelessWidget {
  const new({super.key, required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(BcRadius.lg),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: BcSpace.sm),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 바탕색 동그라미 + 얇은 선: 위쪽 둥근 단추와 같은 말투 (ADR 0074).
              DecoratedBox(
                decoration: ShapeDecoration(
                  color: p.surface,
                  shape: CircleBorder(side: BorderSide(color: p.border)),
                ),
                child: SizedBox.square(
                  dimension: BcSize.touchTarget + BcSpace.sm,
                  child: Icon(icon, size: BcSize.toolIcon, color: p.textPrimary),
                ),
              ),
              const SizedBox(height: BcSpace.sm),
              KeepWordsText(
                label,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(color: p.textPrimary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const new(this.text, {this.action});

  final String text;

  /// 오른쪽 단추 (모두 보기).
  final Widget? action;

  /// 묶음 이름 = 작은 회색 글자 (ADR 0074). 큰 제목은 화면 맨 위 하나뿐.
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(BcSpace.xl, BcSpace.xxl, BcSpace.sm, BcSpace.xs),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: BcSize.touchTarget),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                text,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: BcTheme.of(context).textSecondary,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
          ?action,
        ],
      ),
    ),
  );
}
