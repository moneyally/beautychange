import 'dart:async';
import 'dart:ui' as ui;

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/design/page_width.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/l10n/ai_labels.g.dart';
import 'package:beautychange/core/l10n/labels.g.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/widgets/bc_pressable.dart';
import 'package:beautychange/core/widgets/bc_top_bar.dart';
import 'package:beautychange/core/widgets/choice_sheet.dart';
import 'package:beautychange/core/widgets/keep_words.dart';
import 'package:beautychange/core/widgets/photo_pick.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_history.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:beautychange/features/templates/filter_thumbs.dart';
import 'package:beautychange/features/templates/template_shelf.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// 템플릿 탭에서 고른 분류 (null = 모든 분류). `ai:<묶음>` 또는 `f:<필터 분류>`.
/// 홈 묶음 줄의 '모두 보기'가 미리 골라 두고 탭으로 넘어온다.
final aiTemplatesCategoryProvider = NotifierProvider<AiTemplatesCategory, String?>(
  AiTemplatesCategory.new,
);

class AiTemplatesCategory extends Notifier<String?> {
  @override
  String? build() => null;

  // ignore: use_setters_to_change_properties — 다른 Notifier 들과 같은 모양(set)으로 둔다.
  void set(String? category) => state = category;
}

/// 템플릿 탭 칩: 전체 · 인기(서버가 사용 수를 모았을 때, ADR 0029) · 즐겨찾기 · 최근 · 내 작품(AI 서버가 있을 때).
enum TemplateScope { all, popular, favorites, recent, mine }

/// 템플릿 탭의 한 칸: AI 템플릿 또는 필터 하나.
sealed class TemplateItem {
  const new();
  String get key;
  String get category;
}

class AiItem extends TemplateItem {
  const new(this.t);
  final AiTemplateDef t;
  @override
  String get key => aiKey(t.id);
  @override
  String get category => aiKey(t.category);
}

class FilterItem extends TemplateItem {
  const new(this.f);
  final FilterDef f;
  @override
  String get key => filterKey(f.id);
  @override
  String get category => filterKey(f.category);
}

/// 격자 순서: 표지 사진이 있는 AI 템플릿 먼저, 그 뒤로 필터 [every] 장마다 표지 없는 AI 템플릿 한 장
/// (표지 없는 카드가 한곳에 몰려 휑해 보이지 않게).
List<TemplateItem> mixTemplateItems({
  required List<AiTemplateDef> ai,
  required List<FilterDef> filters,
  int every = 3,
}) {
  final plain = [
    for (final t in ai)
      if (t.cover == null) AiItem(t),
  ];
  final out = <TemplateItem>[
    for (final t in ai)
      if (t.cover != null) AiItem(t),
  ];
  var p = 0;
  for (var i = 0; i < filters.length; i++) {
    out.add(FilterItem(filters[i]));
    if ((i + 1) % every == 0 && p < plain.length) out.add(plain[p++]);
  }
  out.addAll(plain.skip(p));
  return out;
}

/// 보일 칸 고르기 (화면과 따로 시험한다). [query] 는 이름·설명·분류 이름에 들어 있는 말 (대소문자 무시).
List<TemplateItem> pickTemplateItems({
  required List<TemplateItem> all,
  required TemplateScope scope,
  required String? category,
  required String query,
  required bool Function(String key) isFavorite,
  required List<String> recent,
  required Set<String> made,
  required String Function(TemplateItem item) words,
  Map<String, int> popular = const {},
}) {
  final q = query.trim().toLowerCase();
  bool keep(TemplateItem i) =>
      (category == null || i.category == category) &&
      (q.isEmpty || words(i).toLowerCase().contains(q));
  final byKey = {for (final i in all) i.key: i};
  return switch (scope) {
    TemplateScope.all => [
      for (final i in all)
        if (keep(i)) i,
    ],
    // 인기는 많이 만든 순서대로. 같은 수면 목록 순서.
    TemplateScope.popular => [
      for (final i in all)
        if (i is AiItem && (popular[i.t.id] ?? 0) > 0 && keep(i)) i,
    ]..sort((a, b) => popular[(b as AiItem).t.id]!.compareTo(popular[(a as AiItem).t.id]!)),
    TemplateScope.favorites => [
      for (final i in all)
        if (isFavorite(i.key) && keep(i)) i,
    ],
    // 최근은 쓴 순서대로 (목록 순서가 아니라).
    TemplateScope.recent => [
      for (final k in recent)
        if (byKey[k] case final i? when keep(i)) i,
    ],
    TemplateScope.mine => [
      for (final i in all)
        if (made.contains(i.key) && keep(i)) i,
    ],
  };
}

/// 템플릿 탭 (TABS_SPEC): 검색칸 · 칩(전체·즐겨찾기·최근·내 작품) · ☰ 분류 시트 · 엇갈린 격자.
/// 카드 아래 ☆ 와 [사용]. AI 템플릿 → AI 만들기 화면, 필터 → 그 필터로 카메라.
/// 필터 카드는 견본 사진에 그 필터를 실제로 입힌 그림이고 ◐ 를 누르는 동안 원본을 보여 준다.
class TemplatesPage extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<TemplatesPage> createState() => _TemplatesPageState();
}

class _TemplatesPageState extends ConsumerState<TemplatesPage> {
  final _search = TextEditingController();
  TemplateScope _scope = TemplateScope.all;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  String _words(AppLocalizations l, TemplateItem i) => switch (i) {
    AiItem(:final t) =>
      '${aiTemplateLabel(l, t.id)} ${aiTemplateDesc(l, t.id)} '
          '${aiCategoryLabel(l, t.category)}',
    FilterItem(:final f) => '${filterLabel(l, f.id)} ${filterCategoryLabel(l, f.category)}',
  };

  String _categoryLabel(AppLocalizations l, String key) => key.startsWith('ai:')
      ? aiCategoryLabel(l, key.substring(3))
      : filterCategoryLabel(l, key.substring(2));

  Future<void> _openCategories(List<TemplateItem> all) async {
    final l = AppLocalizations.of(context);
    final ai = <String>[];
    final filters = <String>[];
    for (final i in all) {
      final list = i is AiItem ? ai : filters;
      if (!list.contains(i.category)) list.add(i.category);
    }
    final picked = await showModalBottomSheet<String>(
      // 떠 있는 탭 알약 위로 (ADR 0074).
      useRootNavigator: true,
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => _CategorySheet(
        ai: ai,
        filters: filters,
        selected: ref.read(aiTemplatesCategoryProvider),
        labelOf: (k) => _categoryLabel(l, k),
      ),
    );
    if (picked == null || !mounted) return;
    ref.read(aiTemplatesCategoryProvider.notifier).set(picked.isEmpty ? null : picked);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final theme = Theme.of(context);
    final ai = ref.watch(aiApiProvider) != null;
    final shelf = ref.watch(templateShelfProvider);
    // 필터 별은 앱 설정에 있으니 그것도 지켜본다.
    ref.watch(appSettingsProvider.select((s) => s.favoriteFilters));
    final category = ref.watch(aiTemplatesCategoryProvider);
    final all = mixTemplateItems(
      ai: ai ? ref.watch(aiTemplatesProvider) : const [],
      filters: FilterShelf.shown,
    );
    final made = ai
        ? {
            for (final e in ref.watch(aiHistoryProvider))
              if (e.status == 'done') aiKey(e.template),
          }
        : const <String>{};
    final notifier = ref.read(templateShelfProvider.notifier);
    final popular = ai
        ? (ref.watch(aiTemplateStatsProvider).value?.popular ?? const <String, int>{})
        : const <String, int>{};
    final items = pickTemplateItems(
      popular: popular,
      all: all,
      scope: _scope,
      category: category,
      query: _search.text,
      isFavorite: notifier.isFavorite,
      recent: shelf.recent,
      made: made,
      words: (i) => _words(l, i),
    );
    final scopes = [
      TemplateScope.all,
      if (popular.isNotEmpty) TemplateScope.popular,
      TemplateScope.favorites,
      TemplateScope.recent,
      if (ai) TemplateScope.mine,
    ];
    String scopeLabel(TemplateScope s) => switch (s) {
      TemplateScope.all => l.templatesScopeAll,
      TemplateScope.popular => l.templatesScopePopular,
      TemplateScope.favorites => l.templatesScopeFavorites,
      TemplateScope.recent => l.templatesScopeRecent,
      TemplateScope.mine => l.templatesScopeMine,
    };
    final empty = switch (_scope) {
      _ when _search.text.trim().isNotEmpty => l.templatesEmptySearch,
      TemplateScope.favorites => l.templatesEmptyFavorites,
      TemplateScope.recent => l.templatesEmptyRecent,
      TemplateScope.mine => l.templatesEmptyMine,
      TemplateScope.all || TemplateScope.popular => l.templatesEmptySearch,
    };
    return Scaffold(
      appBar: BcTopBar(
        title: l.templatesTitle,
        large: true,
        actions: [
          if (ai)
            IconButton(
              tooltip: l.aiHistoryTitle,
              icon: const Icon(Icons.photo_library_outlined),
              onPressed: () => context.push(Routes.aiHistory),
            ),
        ],
      ),
      body: CustomScrollView(
        key: const ValueKey('templates.list'),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(BcSpace.lg, 0, BcSpace.lg, BcSpace.sm),
            sliver: SliverToBoxAdapter(
              child: TextField(
                key: const ValueKey('templates.search'),
                controller: _search,
                onChanged: (_) => setState(() {}),
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: l.templatesSearchHint,
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _search.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: l.templatesSearchClear,
                          icon: const Icon(Icons.close),
                          onPressed: () => setState(_search.clear),
                        ),
                  filled: true,
                  fillColor: p.surface,
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(BcRadius.pill),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.only(left: BcSpace.lg),
                    child: Row(
                      children: [
                        for (final s in scopes)
                          Padding(
                            padding: const EdgeInsets.only(right: BcSpace.sm),
                            child: ChoiceChip(
                              key: ValueKey('templates.scope.${s.name}'),
                              label: Text(scopeLabel(s)),
                              selected: _scope == s,
                              onSelected: (_) => setState(() => _scope = s),
                            ),
                          ),
                        if (category != null)
                          Padding(
                            padding: const EdgeInsets.only(right: BcSpace.sm),
                            child: InputChip(
                              key: const ValueKey('templates.category.chip'),
                              label: Text(_categoryLabel(l, category)),
                              selected: true,
                              deleteIcon: const Icon(Icons.close, size: 18),
                              onPressed: () => unawaited(_openCategories(all)),
                              onDeleted: () =>
                                  ref.read(aiTemplatesCategoryProvider.notifier).set(null),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey('templates.categories'),
                  tooltip: l.templatesCategoryButton,
                  onPressed: () => unawaited(_openCategories(all)),
                  icon: const Icon(Icons.menu),
                ),
                const SizedBox(width: BcSpace.xs),
              ],
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: BcSpace.sm)),
          if (items.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: const EdgeInsets.all(BcSpace.xxl),
                child: Center(
                  child: KeepWordsText(
                    empty,
                    key: const ValueKey('templates.empty'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(color: p.textSecondary),
                  ),
                ),
              ),
            )
          else
            SliverPadding(
              // 떠 있는 탭 알약 밑으로도 끝까지 올려 볼 수 있게 (ADR 0074).
              padding: EdgeInsets.fromLTRB(
                BcSpace.lg,
                0,
                BcSpace.lg,
                BcSpace.xxl + MediaQuery.paddingOf(context).bottom,
              ),
              sliver: SliverLayoutBuilder(
                builder: (context, box) =>
                    _Masonry(items: items, columns: templateColumns(box.crossAxisExtent)),
              ),
            ),
        ],
      ),
    );
  }
}

/// 격자 열 수: 폰 2열, 넓으면 칸이 [BcSize.gridCardMax] 를 넘지 않게 늘린다 (TABS_SPEC 격자).
int templateColumns(double width) =>
    gridColumns(width, maxCell: BcSize.gridCardMax, min: 2, gap: BcSpace.md);

/// 칸 → 열 나누기: 차례대로 지금 가장 낮은 열에 (같으면 왼쪽). [ratio] = 높이 ÷ 너비.
/// 카드 아래 ☆·사용 줄은 모든 카드에 같으니 열 너비의 0.4 로 셈한다.
List<List<T>> splitIntoColumns<T>(List<T> items, int columns, double Function(T item) ratio) {
  final cols = [for (var c = 0; c < columns; c++) <T>[]];
  final height = List<double>.filled(columns, 0);
  for (final i in items) {
    var best = 0;
    for (var c = 1; c < columns; c++) {
      if (height[c] < height[best] - 1e-9) best = c;
    }
    cols[best].add(i);
    height[best] += ratio(i) + 0.4;
  }
  return cols;
}

/// 엇갈린 격자: 열마다 따로 쌓아 높이가 다른 카드(AI 2:3, 필터 1:1)가 빈틈없이 맞물린다.
/// 칸은 차례대로 가장 낮은 열에 넣고, 열마다 [SliverList] 라 보이는 카드만 만든다.
class _Masonry extends StatelessWidget {
  const new({required this.items, required this.columns});

  final List<TemplateItem> items;
  final int columns;

  /// 카드 높이 ÷ 너비 (아래 ☆·사용 줄 제외 — 열마다 같으니 고르기엔 영향 없다).
  static double ratioOf(TemplateItem i) => switch (i) {
    AiItem() => 1 / AiCoverCard.aspect,
    FilterItem() => 1,
  };

  @override
  Widget build(BuildContext context) {
    final cols = splitIntoColumns(items, columns, ratioOf);
    return SliverCrossAxisGroup(
      slivers: [
        for (var c = 0; c < columns; c++) ...[
          if (c > 0)
            const SliverConstrainedCrossAxis(maxExtent: BcSpace.md, sliver: SliverToBoxAdapter()),
          SliverCrossAxisExpanded(
            flex: 1,
            sliver: SliverList.separated(
              itemCount: cols[c].length,
              separatorBuilder: (_, _) => const SizedBox(height: BcSpace.md),
              itemBuilder: (_, i) => _TemplateCard(item: cols[c][i]),
            ),
          ),
        ],
      ],
    );
  }
}

/// 필터를 눌렀을 때 시트에서 고른 것. none = 아무것도 안 골라진 시작 값(✓ 없음).
enum _FilterUse { none, camera, photo }

/// 카드 하나: 그림(AI 표지 / 필터 견본) + 오른쪽 위 ☆. 카드를 누르면 쓴다 (밑에 따로 있던 [사용] 줄은 없앴다).
class _TemplateCard extends ConsumerWidget {
  const new({required this.item});

  final TemplateItem item;

  void _use(BuildContext context, WidgetRef ref) {
    switch (item) {
      case AiItem(:final t):
        ref.read(templateShelfProvider.notifier).used(item.key);
        unawaited(context.push(Routes.aiTemplateWith(t.id)));
      case FilterItem(:final f):
        unawaited(_useFilter(context, ref, f));
    }
  }

  /// 필터는 찍을 때도, 이미 있는 사진에도 쓴다 → 고르게 한다 (고른 뒤에 '최근'에 남긴다).
  Future<void> _useFilter(BuildContext context, WidgetRef ref, FilterDef f) async {
    final l = AppLocalizations.of(context);
    final how = await showChoiceSheet<_FilterUse>(
      context,
      title: filterLabel(l, f.id),
      current: _FilterUse.none,
      keyPrefix: 'templates.how',
      options: [(_FilterUse.camera, l.templatesUseCamera), (_FilterUse.photo, l.templatesUsePhoto)],
    );
    if (how == null || how == _FilterUse.none || !context.mounted) return;
    // '최근'은 실제로 쓴 것만: 찍기는 고른 순간, 내 사진은 사진까지 고른 뒤 (고르다 그만두면 안 남김).
    final shelf = ref.read(templateShelfProvider.notifier);
    switch (how) {
      case _FilterUse.camera:
        shelf.used(item.key);
        unawaited(context.push(Routes.cameraWith(filterId: f.id)));
      case _FilterUse.photo:
        final paths = await pickPhotos(context, ref);
        if (paths.isEmpty || !context.mounted) return;
        shelf.used(item.key);
        unawaited(
          context.push(
            Routes.editorWith(source: paths.first, category: ToolCategory.filter, filterId: f.id),
          ),
        );
      case _FilterUse.none:
        break;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    // 별 상태: AI 는 선반, 필터는 앱 설정(카메라 ☆ 와 같은 것)을 지켜본다.
    ref
      ..watch(templateShelfProvider)
      ..watch(appSettingsProvider.select((s) => s.favoriteFilters));
    final fav = ref.read(templateShelfProvider.notifier).isFavorite(item.key);
    return Stack(
      key: ValueKey('templates.card.${item.key}'),
      children: [
        // 카드 전체가 [쓰기] 단추다.
        KeyedSubtree(
          key: ValueKey('templates.use.${item.key}'),
          child: switch (item) {
            AiItem(:final t) => LayoutBuilder(
              builder: (context, box) => SizedBox(
                height: box.maxWidth / AiCoverCard.aspect + AiCoverCard.captionHeight(context),
                child: AiCoverCard(template: t, onTap: () => _use(context, ref)),
              ),
            ),
            FilterItem(:final f) => AspectRatio(
              aspectRatio: 1,
              child: _FilterCard(filter: f, onTap: () => _use(context, ref)),
            ),
          },
        ),
        Positioned(
          top: 0,
          right: 0,
          child: IconButton(
            key: ValueKey('templates.fav.${item.key}'),
            tooltip: fav ? l.templatesFavoriteRemove : l.templatesFavoriteAdd,
            isSelected: fav,
            style: IconButton.styleFrom(
              backgroundColor: p.scrim.withValues(alpha: 0.28),
              fixedSize: const Size.square(BcSize.faceChip),
              minimumSize: const Size.square(BcSize.faceChip),
              padding: EdgeInsets.zero,
              iconSize: BcSize.backIcon,
              tapTargetSize: MaterialTapTargetSize.padded,
            ),
            onPressed: () => ref.read(templateShelfProvider.notifier).toggleFavorite(item.key),
            icon: Icon(Icons.star_border_rounded, color: p.onCamera),
            selectedIcon: Icon(Icons.star_rounded, color: p.onCamera),
          ),
        ),
      ],
    );
  }
}

/// 필터 카드: 견본 사진에 그 필터를 입힌 그림 + 이름. 왼쪽 위 ◐ 를 누르는 동안 원본.
class _FilterCard extends ConsumerStatefulWidget {
  const new({required this.filter, required this.onTap});

  final FilterDef filter;
  final VoidCallback onTap;

  @override
  ConsumerState<_FilterCard> createState() => _FilterCardState();
}

class _FilterCardState extends ConsumerState<_FilterCard> {
  bool _original = false;
  ui.Image? _image;
  ui.Image? _sample;

  @override
  void initState() {
    super.initState();
    final thumbs = ref.read(filterThumbsProvider);
    _image = thumbs.cached(widget.filter.id);
    if (_image == null) {
      unawaited(
        thumbs.of(widget.filter, wanted: () => mounted).then((img) {
          if (mounted && img != null) setState(() => _image = img);
        }),
      );
      // 색을 입히는 동안(느린 기기에서는 몇 초) 빈칸 대신 견본 사진을 먼저 보여 준다.
      unawaited(
        thumbs.sample(widget.filter).then((s) {
          if (mounted) setState(() => _sample = s);
        }, onError: (Object _) {}),
      );
    }
  }

  Future<void> _hold(bool down) async {
    if (down && _sample == null) {
      final s = await ref.read(filterThumbsProvider).sample(widget.filter);
      if (!mounted) return;
      _sample = s;
    }
    if (mounted) setState(() => _original = down);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final theme = Theme.of(context);
    final f = widget.filter;
    final label = filterLabel(l, f.id);
    final shown = _original ? _sample : _image ?? _sample;
    return Semantics(
      button: true,
      label: label,
      child: BcPressable(
        child: Material(
          color: p.surface,
          borderRadius: BorderRadius.circular(BcRadius.lg),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.onTap,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (shown != null)
                  RawImage(image: shown, fit: BoxFit.cover)
                else
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [p.surfaceRaised, p.accentSoft],
                      ),
                    ),
                  ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: const [0.5, 1],
                      colors: [p.scrim.withValues(alpha: 0), p.scrim],
                    ),
                  ),
                ),
                Positioned(
                  left: BcSpace.sm,
                  right: BcSpace.sm,
                  bottom: BcSpace.sm,
                  child: Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(color: p.onCamera),
                  ),
                ),
                Positioned(
                  top: 0,
                  left: 0,
                  child: Tooltip(
                    message: l.templatesCompareHold,
                    child: Listener(
                      key: ValueKey('templates.compare.${f.id}'),
                      onPointerDown: (_) => unawaited(_hold(true)),
                      onPointerUp: (_) => unawaited(_hold(false)),
                      onPointerCancel: (_) => unawaited(_hold(false)),
                      child: SizedBox.square(
                        dimension: BcSize.touchTarget,
                        child: Center(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: p.scrim.withValues(alpha: 0.45),
                              shape: BoxShape.circle,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(BcSpace.xxs),
                              child: Icon(Icons.contrast, size: 18, color: p.onCamera),
                            ),
                          ),
                        ),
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
  }
}

/// ☰ 분류 시트: AI 묶음 · 필터 분류. 고른 열쇠를 돌려준다 ('' = 모든 분류).
class _CategorySheet extends StatelessWidget {
  const new({
    required this.ai,
    required this.filters,
    required this.selected,
    required this.labelOf,
  });

  final List<String> ai;
  final List<String> filters;
  final String? selected;
  final String Function(String key) labelOf;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    Widget group(String title, List<String> keys) => Padding(
      padding: const EdgeInsets.only(bottom: BcSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.titleSmall),
          const SizedBox(height: BcSpace.sm),
          Wrap(
            spacing: BcSpace.sm,
            runSpacing: BcSpace.sm,
            children: [
              for (final k in keys)
                ChoiceChip(
                  key: ValueKey('templates.sheet.$k'),
                  label: Text(labelOf(k)),
                  selected: selected == k,
                  onSelected: (_) => Navigator.of(context).pop(k),
                ),
            ],
          ),
        ],
      ),
    );
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(BcSpace.lg, 0, BcSpace.lg, BcSpace.lg),
          children: [
            Text(l.templatesCategorySheetTitle, style: theme.textTheme.titleMedium),
            const SizedBox(height: BcSpace.md),
            Align(
              alignment: Alignment.centerLeft,
              child: ChoiceChip(
                key: const ValueKey('templates.sheet.all'),
                label: Text(l.templatesCategoryAll),
                selected: selected == null,
                onSelected: (_) => Navigator.of(context).pop(''),
              ),
            ),
            const SizedBox(height: BcSpace.lg),
            if (ai.isNotEmpty) group(l.aiTemplatesSectionTitle, ai),
            group(l.templatesCategoryFilters, filters),
          ],
        ),
      ),
    );
  }
}

/// 묶음 한 줄: 이름 + 모두 보기, 그 아래 옆으로 넘기는 표지 카드.
class AiCategoryRow extends StatelessWidget {
  const new({super.key, required this.category, required this.templates, required this.onSeeAll});

  /// 줄 하나에 카드가 몇 장 보이는지 (다음 카드가 조금 보여 옆으로 넘길 수 있음을 알린다).
  /// 폰 2.3장, 넓은 화면 3.3장.
  static double cardsPerRow(double width) => isWideWidth(width) ? 3.3 : 2.3;

  final String category;
  final List<AiTemplateDef> templates;
  final VoidCallback onSeeAll;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: BcSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  aiCategoryLabel(l, category),
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: BcTheme.of(context).textSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              if (templates.length > 1)
                TextButton(onPressed: onSeeAll, child: Text(l.aiTplSeeAllButton)),
            ],
          ),
          const SizedBox(height: BcSpace.xs),
          LayoutBuilder(
            builder: (_, box) {
              final per = AiCategoryRow.cardsPerRow(box.maxWidth);
              final width = (box.maxWidth - BcSpace.md * per.floor()) / per;
              return SizedBox(
                height: width / AiCoverCard.aspect + AiCoverCard.captionHeight(context),
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: templates.length,
                  separatorBuilder: (_, _) => const SizedBox(width: BcSpace.md),
                  itemBuilder: (_, i) => SizedBox(
                    width: width,
                    child: AiCoverCard(template: templates[i]),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// 표지 카드 (ADR 0074): 둥근 표지 사진 + 그 아래 이름 한 줄·크레딧 한 줄. 사진 위에 글자를 얹지 않는다.
/// 표지가 없으면 옅은 회색 칸 안에 이름을 크게 (빈 칸처럼 보이지 않게), 아래엔 크레딧만.
class AiCoverCard extends StatelessWidget {
  const new({super.key, required this.template, this.onTap});

  final AiTemplateDef template;

  /// 누르면 (없으면 그 템플릿 화면을 연다).
  final VoidCallback? onTap;

  /// 표지 사진 비율 (세로 2:3, 템플릿 결과 portrait 와 같음).
  static const double aspect = 2 / 3;

  /// 사진 아래 글자 두 줄 높이 (글씨 크기 반영). 카드를 담는 칸 높이 = 너비 ÷ [aspect] + 이것.
  static double captionHeight(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scaler = MediaQuery.textScalerOf(context);
    double line(TextStyle? s) =>
        scaler.scale((s?.fontSize ?? BcType.body.size) * (s?.height ?? 1.4)).ceilToDouble();
    return BcSpace.sm + line(t.titleSmall) + line(t.labelMedium) + 2;
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final theme = Theme.of(context);
    final t = template;
    final people = t.inputs.length;
    final label = aiTemplateLabel(l, t.id);
    final credits = [
      l.aiCreditBadge(t.credits),
      if (people > 1) l.aiPeopleBadge(people),
    ].join(' · ');
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: BcPressable(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap ?? () => context.push(Routes.aiTemplateWith(t.id)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(BcRadius.lg),
                  child: ColoredBox(
                    color: p.surface,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        AiCoverImage(template: t),
                        if (t.cover == null)
                          Padding(
                            padding: const EdgeInsets.all(BcSpace.md),
                            child: Text(
                              label,
                              maxLines: 4,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleLarge,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: BcSpace.sm),
              if (t.cover != null)
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w500),
                ),
              Text(
                credits,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w400),
              ),
              // 표지가 없으면 이름 줄이 위 칸 안에 있으니, 높이를 맞추려고 한 줄 비운다.
              if (t.cover == null)
                SizedBox(height: AiCoverCard.captionHeight(context) - BcSpace.sm - _line(context)),
            ],
          ),
        ),
      ),
    );
  }

  static double _line(BuildContext context) {
    final s = Theme.of(context).textTheme.labelMedium;
    return MediaQuery.textScalerOf(context)
            .scale((s?.fontSize ?? BcType.label.size) * (s?.height ?? 1.4))
            .ceilToDouble() +
        2;
  }
}

/// 표지 사진만 (카드·템플릿 화면이 같이 쓴다). 표지가 없으면 무늬 없는 바탕.
class AiCoverImage extends StatelessWidget {
  const new({super.key, required this.template});

  final AiTemplateDef template;

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    final cover = template.cover;
    final fallback = ColoredBox(key: ValueKey('aiCover.fallback.${template.id}'), color: p.surface);
    if (cover == null) return fallback;
    return LayoutBuilder(
      builder: (context, box) {
        final dpr = MediaQuery.devicePixelRatioOf(context);
        final w = box.maxWidth.isFinite ? (box.maxWidth * dpr).round() : null;
        return Image.asset(
          cover,
          key: ValueKey('aiCover.${template.id}'),
          fit: BoxFit.cover,
          // 얼굴이 위쪽에 있도록 그렸다 (IMAGE_PROMPTS.md). 잘릴 때 위를 남긴다.
          alignment: const Alignment(0, -0.3),
          cacheWidth: w,
          excludeFromSemantics: true,
          errorBuilder: (_, _, _) => fallback,
        );
      },
    );
  }
}
