import 'dart:async';
import 'dart:io';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// 사진 격자에서 고른 결과.
sealed class GalleryPick {
  const new();
}

/// 격자에서 사진 한 장을 골랐다.
class PickedAsset extends GalleryPick {
  const new(this.asset);
  final PhotoAsset asset;
}

/// '앨범에서 고르기'를 눌렀다 → 시스템 사진 선택기.
class PickFromAlbum extends GalleryPick {
  const new();
}

/// 카메라 아래에서 올라오는 최근 사진 격자 (설계서 4.2).
///
/// 절반 높이로 올라오고, 위로 끌면 전체 화면이 된다. 카메라 화면이라 늘 검은 바탕이다.
/// [limited] 면 '선택한 사진만' 권한이라 허용한 사진만 보인다는 안내를 맨 위에 둔다.
Future<GalleryPick?> showPhotoGridSheet(BuildContext context, {required bool limited}) =>
    showModalBottomSheet<GalleryPick>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: BcTheme.of(context).camera,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(BcRadius.xl)),
      ),
      clipBehavior: Clip.antiAlias,
      sheetAnimationStyle: const AnimationStyle(duration: BcMotion.sheet),
      builder: (_) => _PhotoGrid(limited: limited),
    );

/// 한 번에 불러오는 장 수. 4열 기준 15줄.
const _page = 60;

/// 썸네일 요청 크기(px). 4열 격자 한 칸을 3배 화면에서 그려도 선명한 크기.
const _thumbPx = 320;

class _PhotoGrid extends ConsumerStatefulWidget {
  const new({required this.limited});

  final bool limited;

  @override
  ConsumerState<_PhotoGrid> createState() => _PhotoGridState();
}

class _PhotoGridState extends ConsumerState<_PhotoGrid> {
  final List<PhotoAsset> _items = [];
  bool _loading = false;
  bool _done = false;
  bool _failed = false;

  PhotoGallery get _gallery => ref.read(photoGalleryProvider);

  @override
  void initState() {
    super.initState();
    unawaited(_more());
  }

  Future<void> _more() async {
    if (_loading || _done) return;
    setState(() => _loading = true);
    try {
      final next = await _gallery.recent(offset: _items.length, limit: _page);
      if (!mounted) return;
      setState(() {
        _items.addAll(next);
        _done = next.length < _page;
        _loading = false;
      });
    } on EngineException {
      if (!mounted) return;
      setState(() {
        _failed = _items.isEmpty;
        _done = true;
        _loading = false;
      });
    }
  }

  bool _onScroll(ScrollNotification n) {
    if (n.metrics.extentAfter < 800) unawaited(_more());
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final theme = Theme.of(context);
    final dateFormat = DateFormat.yMMMd(Localizations.localeOf(context).toLanguageTag());
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.55,
      minChildSize: 0.3,
      snap: true,
      snapSizes: const [0.55],
      builder: (context, scroll) => NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: CustomScrollView(
          controller: scroll,
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: BcSpace.sm),
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: p.onCameraMuted.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(BcRadius.pill),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      BcSpace.lg,
                      BcSpace.sm,
                      BcSpace.sm,
                      BcSpace.sm,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            l.galleryTitle,
                            style: theme.textTheme.titleMedium?.copyWith(color: p.onCamera),
                          ),
                        ),
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: p.onCamera,
                            minimumSize: const Size(BcSize.touchTarget, BcSize.touchTarget),
                          ),
                          onPressed: () => Navigator.of(context).pop(const PickFromAlbum()),
                          child: Text(l.galleryAlbumButton),
                        ),
                      ],
                    ),
                  ),
                  if (widget.limited)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(BcSpace.lg, 0, BcSpace.lg, BcSpace.sm),
                      child: Text(
                        l.galleryLimitedNote,
                        style: theme.textTheme.bodySmall?.copyWith(color: p.onCameraMuted),
                      ),
                    ),
                ],
              ),
            ),
            if (_failed || (_done && _items.isEmpty))
              SliverFillRemaining(
                hasScrollBody: false,
                child: Padding(
                  padding: const EdgeInsets.all(BcSpace.xxl),
                  child: Center(
                    child: Text(
                      _failed ? l.galleryLoadFailed : l.galleryEmpty,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(color: p.onCameraMuted),
                    ),
                  ),
                ),
              )
            else
              SliverGrid.builder(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 4,
                  mainAxisSpacing: 2,
                  crossAxisSpacing: 2,
                ),
                itemCount: _items.length,
                itemBuilder: (context, i) => _Tile(
                  asset: _items[i],
                  label: l.galleryPhotoLabel(dateFormat.format(_items[i].takenAt.toLocal())),
                  onTap: () => Navigator.of(context).pop(PickedAsset(_items[i])),
                ),
              ),
            SliverPadding(padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom)),
          ],
        ),
      ),
    );
  }
}

class _Tile extends ConsumerStatefulWidget {
  const new({required this.asset, required this.label, required this.onTap});

  final PhotoAsset asset;
  final String label;
  final VoidCallback onTap;

  @override
  ConsumerState<_Tile> createState() => _TileState();
}

class _TileState extends ConsumerState<_Tile> {
  String? _path;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final path = await ref.read(photoGalleryProvider).thumbnail(widget.asset.id, size: _thumbPx);
      if (mounted) setState(() => _path = path);
    } on EngineException {
      // 썸네일만 못 만든 경우: 빈 칸으로 두고 눌러서 고르는 건 그대로 된다.
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    final path = _path;
    return Semantics(
      button: true,
      label: widget.label,
      child: GestureDetector(
        onTap: widget.onTap,
        child: ColoredBox(
          color: p.onCamera.withValues(alpha: 0.08),
          child: path == null
              ? const SizedBox.expand()
              : Image.file(
                  File(path),
                  fit: BoxFit.cover,
                  cacheWidth: _thumbPx,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => const SizedBox.expand(),
                  frameBuilder: (_, child, frame, sync) => sync
                      ? child
                      : AnimatedOpacity(
                          opacity: frame == null ? 0 : 1,
                          duration: BcMotion.fast,
                          child: child,
                        ),
                ),
        ),
      ),
    );
  }
}
