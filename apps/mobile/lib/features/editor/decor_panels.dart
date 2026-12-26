import 'dart:async';
import 'dart:io';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/l10n/decor_labels.g.dart';
import 'package:beautychange/core/l10n/labels.g.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/widgets/bc_sheet.dart';
import 'package:beautychange/core/widgets/photo_pick.dart';
import 'package:beautychange/core/widgets/side_fade.dart';
import 'package:beautychange/features/editor/decor_desk.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/editor_tabs.dart';
import 'package:beautychange/features/editor/live/live_decor.dart';
import 'package:beautychange/features/editor/live/live_mosaic.dart';
import 'package:beautychange/features/editor/param_deck.dart';
import 'package:beautychange/features/editor/photo_choices.dart';
import 'package:beautychange/features/editor/swatch_row.dart';
import 'package:beautychange/features/sticker/my_stickers.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// 꾸미기 조절판: 글자·스티커·모자이크·프레임 (ADR 0042).

/// 더 넣을 자리가 있으면 [add] 를 하고, 없으면 왜 안 되는지 알려 준다.
void addDecor(BuildContext context, DecorDesk c, VoidCallback add) {
  if (c.canAddLayer) {
    add();
    return;
  }
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(AppLocalizations.of(context).decorFullToast)));
}

/// 글자 쓰는 화면을 연다. [again] 이면 고른 글자를 고쳐 쓰고, 아니면 새로 넣는다.
Future<void> writeText(BuildContext context, DecorDesk c, {bool again = false}) async {
  final layer = c.pickedLayer;
  if (again && layer == null) return;
  final wrote = await showGeneralDialog<_Written>(
    context: context,
    barrierColor: const Color(0x00000000),
    transitionDuration: BcMotion.fast,
    pageBuilder: (_, _, _) =>
        _TextInput(like: layer ?? c.layers.lastOrNull, again: again, sourcePath: c.sourcePath),
    transitionBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
  );
  if (wrote == null) return;
  again ? c.rewriteText(wrote.text, look: wrote.look) : c.addText(wrote.text, look: wrote.look);
}

/// 쓴 글과 새로 고른 느낌 (안 바꿨으면 null).
typedef _Written = ({String text, TextLook? look});

/// 사진을 어둡게 깔고 그 위에 바로 쓴다. 글꼴·맞춤·바탕은 사진에 놓일 모습 그대로, 아래 줄에서 느낌을 바꾼다.
class _TextInput extends StatefulWidget {
  const new({required this.like, required this.again, required this.sourcePath});

  final DecorLayer? like;
  final bool again;
  final String? sourcePath;

  @override
  State<_TextInput> createState() => _TextInputState();
}

class _TextInputState extends State<_TextInput> {
  late final _text = TextEditingController(text: widget.again ? widget.like?.text : null);

  /// 이번에 고른 느낌. 처음 쓰는 글자는 첫 느낌으로.
  late TextLook? _look = widget.like == null ? builtInTextLooks.first : null;

  /// 지금 모습 (글은 빼고).
  DecorLayer get _shown {
    final base = widget.like ?? const DecorLayer(n: 0, x: 0.5, y: 0.5, size: 0.1, text: ' ');
    return _look?.dress(base) ?? base;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _done() => Navigator.of(context).pop<_Written>((text: _text.text, look: _look));

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final layer = _shown;
    final font = DecorFont.byId(layer.font);
    const white = Color(0xFFFFFFFF);
    final paper = switch (layer.style) {
      DecorStyle.box => BcRadius.sm,
      DecorStyle.strip => 0.0,
      DecorStyle.bubble => BcRadius.xl,
      _ => null,
    };
    final color = paper == null ? hexColor(layer.color) : inkOn(hexColor(layer.color));
    final style = TextStyle(
      fontFamily: font.family,
      fontFamilyFallback: const [BcFont.family],
      fontVariations: [FontVariation.weight(font.weight.toDouble())],
      fontSize: 30 * font.scale,
      height: 1.3 / font.scale,
      // 어두운 바탕에서 안 보이는 색이면 쓰는 동안만 흰색.
      color: paper == null && color.computeLuminance() < 0.12 ? white : color,
    );
    // 사진 위에 덮는 화면이라 밝은 화면에서도 어두운 바탕에 흰 글자.
    return Material(
      color: const Color(0xC4000000),
      // 자판이 올라와도 느낌 고르는 줄이 그 위에 보이게.
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: DecoratedBox(
          // 아래 화면의 버튼·탭 글자가 비쳐 겹쳐 보이지 않게 위아래만 더 어둡게.
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color(0xF5000000),
                Color(0xF5000000),
                Color(0x00000000),
                Color(0x00000000),
                Color(0xF5000000),
                Color(0xF5000000),
              ],
              stops: [0, 0.1, 0.2, 0.74, 0.86, 1],
            ),
          ),
          child: SafeArea(
            minimum: const EdgeInsets.only(top: BcSpace.sm),
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      key: const ValueKey('decor.input.cancel'),
                      tooltip: l.commonCancel,
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close, color: white),
                    ),
                    const Spacer(),
                    FilledButton(
                      key: const ValueKey('decor.input.done'),
                      onPressed: _done,
                      style: FilledButton.styleFrom(
                        backgroundColor: white,
                        foregroundColor: const Color(0xFF000000),
                        minimumSize: const Size(0, BcSize.touchTarget),
                        padding: const EdgeInsets.symmetric(horizontal: BcSpace.xl),
                      ),
                      child: Text(l.commonDone),
                    ),
                    const SizedBox(width: BcSpace.md),
                  ],
                ),
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _done,
                    child: Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(BcSpace.xl),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: paper == null ? null : hexColor(layer.color),
                            borderRadius: BorderRadius.circular(paper ?? 0),
                          ),
                          child: IntrinsicWidth(
                            child: TextField(
                              key: const ValueKey('decor.input'),
                              controller: _text,
                              autofocus: true,
                              maxLines: null,
                              keyboardType: TextInputType.multiline,
                              textCapitalization: TextCapitalization.sentences,
                              inputFormatters: [
                                LengthLimitingTextInputFormatter(DecorLayer.maxText),
                              ],
                              textAlign: switch (layer.align) {
                                DecorAlign.left => TextAlign.left,
                                DecorAlign.right => TextAlign.right,
                                _ => TextAlign.center,
                              },
                              cursorColor: style.color,
                              style: style,
                              decoration: InputDecoration(
                                filled: false,
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                hintText: l.decorTextInputHint,
                                hintMaxLines: 2,
                                hintStyle: style.copyWith(
                                  color: style.color!.withValues(alpha: 0.6),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: BcSpace.sm),
                  child: TextLookRow(
                    keyPrefix: 'decor.input.look',
                    sourcePath: widget.sourcePath,
                    selected: _look ?? TextLook.of(widget.like),
                    onSelect: (look) => setState(() => _look = look),
                    padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg),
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

/// 글자 느낌 고르기: 내 사진 위에 그 느낌으로 이름을 적은 칸들.
class TextLookRow extends StatelessWidget {
  const new({
    super.key,
    required this.keyPrefix,
    required this.sourcePath,
    required this.selected,
    required this.onSelect,
    this.padding = EdgeInsets.zero,
  });

  final String keyPrefix;
  final String? sourcePath;
  final TextLook? selected;
  final ValueChanged<TextLook> onSelect;
  final EdgeInsets padding;

  static const double _width = 88;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final path = sourcePath;
    return SizedBox(
      height: BcSize.touchTarget,
      child: SideFade(
        child: ListView.separated(
          key: ValueKey('$keyPrefix.list'),
          scrollDirection: Axis.horizontal,
          padding: padding,
          itemCount: builtInTextLooks.length,
          separatorBuilder: (_, _) => const SizedBox(width: BcSpace.sm),
          itemBuilder: (context, i) {
            final look = builtInTextLooks[i];
            final on = look.id == selected?.id;
            return Semantics(
              button: true,
              selected: on,
              label: textLookLabel(l, look.id),
              excludeSemantics: true,
              child: GestureDetector(
                key: ValueKey('$keyPrefix.${look.id}'),
                onTap: () => onSelect(look),
                child: SizedBox(
                  width: _width,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(BcRadius.sm),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        ColoredBox(color: p.scrim),
                        if (path != null)
                          Image.file(
                            File(path),
                            cacheWidth: 200,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => const SizedBox.shrink(),
                          ),
                        // 밝은 사진에서도 흰 글자가 읽히게.
                        ColoredBox(color: p.scrim.withValues(alpha: 0.35)),
                        CustomPaint(painter: _LookArt(look, textLookLabel(l, look.id))),
                        if (on)
                          DecoratedBox(
                            decoration: BoxDecoration(
                              border: Border.all(color: p.accent, width: 2),
                              borderRadius: BorderRadius.circular(BcRadius.sm),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _LookArt extends CustomPainter {
  const new(this.look, this.text);

  final TextLook look;
  final String text;

  @override
  void paint(Canvas canvas, Size size) => paintTextIn(
    canvas,
    (Offset.zero & size).deflate(BcSpace.sm),
    look.dress(DecorLayer(n: 0, x: 0, y: 0, size: 0.1, text: text)),
  );

  @override
  bool shouldRepaint(_LookArt old) => old.look != look || old.text != text;
}

/// 고른 것의 진하기 막대 (다른 도구와 같은 막대).
class _Opacity extends StatelessWidget {
  const new(this.c, this.layer);

  final DecorDesk c;
  final DecorLayer layer;

  @override
  Widget build(BuildContext context) => ParamDeck(
    params: const [
      ParamDef(name: 'opacity', type: ParamType.int, min: 5, max: 100, defaultValue: 100),
    ],
    values: {'opacity': layer.opacity},
    onChanged: (_, v) => c.changeLayer(layer.copyWith(opacity: (v! as num).round())),
  );
}

/// 글자: 넣기 단추 + 고른 글자의 글꼴·색·모양·진하기.
class TextPanel extends StatefulWidget {
  const new({super.key, required this.c});

  final DecorDesk c;

  @override
  State<TextPanel> createState() => _TextPanelState();
}

class _TextPanelState extends State<TextPanel> {
  String _tab = 'look';

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = widget.c;
    final theme = Theme.of(context).textTheme;
    final picked = c.pickedLayer;
    void write() => addDecor(context, c, () => unawaited(writeText(context, c)));
    // 고른 글자가 없을 때도 판 높이는 그대로 — 고를 때마다 사진이 커졌다 작아졌다 하지 않게.
    final layer = picked ?? const DecorLayer(n: 0, x: 0.5, y: 0.5, size: 0.1, text: ' ');
    final align = switch (layer.align) {
      DecorAlign.left => (Icons.format_align_left, l.decorAlignLeft),
      DecorAlign.center => (Icons.format_align_center, l.decorAlignCenter),
      DecorAlign.right => (Icons.format_align_right, l.decorAlignRight),
    };
    final controls = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Flexible(
              child: TextButton.icon(
                key: const ValueKey('decor.text.more'),
                onPressed: write,
                icon: const Icon(Icons.add),
                label: Text(l.decorAddTextButton),
              ),
            ),
            const Spacer(),
            IconButton(
              key: const ValueKey('decor.align'),
              tooltip: align.$2,
              onPressed: () => c.changeLayer(
                layer.copyWith(
                  align: DecorAlign.values[(layer.align.index + 1) % DecorAlign.values.length],
                ),
              ),
              icon: Icon(align.$1),
            ),
            IconButton(
              key: const ValueKey('decor.front'),
              tooltip: l.decorFront,
              onPressed: c.bringToFront,
              icon: const Icon(Icons.flip_to_front),
            ),
          ],
        ),
        EditorTabs(
          keyPrefix: 'decor.tab',
          small: true,
          labels: [
            ('look', l.decorTabLook),
            ('font', l.decorTabFont),
            ('color', l.decorTabColor),
            ('style', l.decorTabStyle),
            ('opacity', l.decorTabOpacity),
          ],
          selected: _tab,
          onSelect: (id) => setState(() => _tab = id),
        ),
        switch (_tab) {
          'look' => TextLookRow(
            keyPrefix: 'decor.look',
            sourcePath: c.sourcePath,
            selected: TextLook.of(layer),
            onSelect: c.dressText,
          ),
          'color' => SwatchRow(
            colors: decorColors,
            selected: layer.color,
            onSelect: (hex) => c.changeLayer(layer.copyWith(color: hex)),
          ),
          'style' => _Chips(
            keyPrefix: 'decor.style',
            items: [
              for (final s in DecorStyle.values)
                (
                  s.name,
                  switch (s) {
                    DecorStyle.plain => l.decorStylePlain,
                    DecorStyle.shadow => l.decorStyleShadow,
                    DecorStyle.outline => l.decorStyleOutline,
                    DecorStyle.box => l.decorStyleBox,
                    DecorStyle.glow => l.decorStyleGlow,
                    DecorStyle.strip => l.decorStyleStrip,
                    DecorStyle.bubble => l.decorStyleBubble,
                  },
                  null,
                ),
            ],
            selected: layer.style.name,
            onSelect: (id) => c.changeLayer(layer.copyWith(style: DecorStyle.values.byName(id))),
          ),
          'opacity' => _Opacity(c, layer),
          _ => _Chips(
            keyPrefix: 'decor.font',
            items: [
              for (final f in builtInDecorFonts)
                (
                  f.id,
                  decorFontLabel(l, f.id),
                  // 글꼴 이름을 그 글꼴로 적는다.
                  TextStyle(
                    fontFamily: f.family,
                    fontFamilyFallback: const [BcFont.family],
                    fontVariations: [FontVariation.weight(f.weight.toDouble())],
                    fontSize: 15 * f.scale,
                    height: 1.3 / f.scale,
                  ),
                ),
            ],
            selected: DecorFont.byId(layer.font).id,
            onSelect: (id) => c.changeLayer(layer.copyWith(font: id)),
          ),
        },
        const SizedBox(height: BcSpace.sm),
      ],
    );
    return Stack(
      alignment: Alignment.center,
      children: [
        Visibility(
          visible: picked != null,
          maintainSize: true,
          maintainAnimation: true,
          maintainState: true,
          child: controls,
        ),
        if (picked == null)
          Column(
            mainAxisSize: MainAxisSize.min,
            spacing: BcSpace.md,
            children: [
              Text(
                c.layers.isEmpty ? l.decorTextIntro : l.decorTextPickHint,
                key: const ValueKey('decor.text.hint'),
                textAlign: TextAlign.center,
                style: theme.bodySmall,
              ),
              FilledButton.icon(
                key: const ValueKey('decor.text.add'),
                onPressed: write,
                icon: const Icon(Icons.add),
                label: Text(l.decorAddTextButton),
              ),
            ],
          ),
      ],
    );
  }
}

/// 옆으로 넘기는 고르기 단추 한 줄.
class _Chips extends StatelessWidget {
  const new({
    required this.keyPrefix,
    required this.items,
    required this.selected,
    required this.onSelect,
  });

  final String keyPrefix;
  final List<(String id, String label, TextStyle? style)> items;
  final String selected;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: BcSize.touchTarget,
    child: SideFade(
      child: SingleChildScrollView(
        key: ValueKey('$keyPrefix.list'),
        scrollDirection: Axis.horizontal,
        child: Row(
          spacing: BcSpace.sm,
          children: [
            for (final (id, label, style) in items)
              ChoiceChip(
                key: ValueKey('$keyPrefix.$id'),
                label: Text(
                  label,
                  style: style,
                  textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
                ),
                selected: id == selected,
                showCheckmark: false,
                onSelected: (_) => onSelect(id),
              ),
          ],
        ),
      ),
    ),
  );
}

/// 스티커: 묶음 탭 + 그림 두 줄. 고른 스티커가 있으면 위에 색·진하기.
class StickerPanel extends ConsumerStatefulWidget {
  const new({super.key, required this.c, this.cell = 60});

  final DecorDesk c;

  /// 스티커 한 칸의 높이.
  final double cell;

  @override
  ConsumerState<StickerPanel> createState() => _StickerPanelState();
}

class _StickerPanelState extends ConsumerState<StickerPanel> {
  /// 내 사진에서 오려 낸 것들의 묶음.
  static const _mine = 'mine';

  late String _group = ref.read(appSettingsProvider).myStickers.isEmpty
      ? builtInStickerGroups.first.id
      : _mine;
  bool _fade = false;

  /// 사진을 골라 스티커를 만들고, 만들면 바로 붙인다.
  Future<void> _make() async {
    final c = widget.c;
    final path = (await pickPhotos(context, ref)).firstOrNull;
    if (path == null || !mounted) return;
    final id = await context.push<String>(Routes.stickerWith(path));
    if (id == null || !mounted) return;
    addDecor(context, c, () => c.addSticker(id));
  }

  Future<void> _remove(String id) async {
    final l = AppLocalizations.of(context);
    final ok = await showBcSheet(
      context,
      title: l.stickerMineRemoveTitle,
      body: l.stickerMineRemoveBody,
      primary: l.stickerMineRemoveButton,
      secondary: l.commonCancel,
    );
    if (ok ?? false) ref.read(myStickersProvider).remove(id);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final t = BcTheme.of(context);
    final theme = Theme.of(context).textTheme;
    final c = widget.c;
    final layer = c.pickedLayer;
    final tint = StickerDef.byId(layer?.sticker)?.tint ?? false;
    final group = builtInStickerGroups.where((g) => g.id == _group).firstOrNull;
    final mine = ref.watch(appSettingsProvider.select((s) => s.myStickers));
    final all = [
      for (final s in builtInStickers)
        if (s.group == _group) s,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 고르든 말든 한 줄 높이 — 만지는 도중에 사진 크기가 바뀌지 않게.
        SizedBox(
          height: BcSize.touchTarget,
          child: layer == null
              ? Center(
                  child: Text(
                    _group == _mine
                        ? (mine.isEmpty ? l.stickerMineEmpty : l.stickerMineHint)
                        : c.layers.isEmpty
                        ? l.decorMoveHint
                        : l.decorPickHint,
                    key: const ValueKey('decor.sticker.hint'),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    style: theme.bodySmall,
                  ),
                )
              : Row(
                  children: [
                    if (tint)
                      IconButton(
                        key: const ValueKey('decor.fade'),
                        tooltip: _fade ? l.decorTabColor : l.decorTabOpacity,
                        onPressed: () => setState(() => _fade = !_fade),
                        icon: Icon(_fade ? Icons.palette_outlined : Icons.opacity),
                      )
                    else
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: BcSpace.md),
                        child: Icon(Icons.opacity, color: t.textSecondary),
                      ),
                    Expanded(
                      child: tint && !_fade
                          ? SwatchRow(
                              colors: decorColors,
                              selected: layer.color,
                              onSelect: (hex) => c.changeLayer(layer.copyWith(color: hex)),
                            )
                          : Slider(
                              key: const ValueKey('decor.opacity'),
                              value: layer.opacity.toDouble(),
                              min: 5,
                              max: 100,
                              semanticFormatterCallback: (v) => '${l.decorTabOpacity} ${v.round()}',
                              onChanged: (v) => c.changeLayer(layer.copyWith(opacity: v.round())),
                            ),
                    ),
                    IconButton(
                      key: const ValueKey('decor.front'),
                      tooltip: l.decorFront,
                      onPressed: c.bringToFront,
                      icon: const Icon(Icons.flip_to_front),
                    ),
                  ],
                ),
        ),
        EditorTabs(
          keyPrefix: 'decor.group',
          small: true,
          labels: [
            (_mine, l.stickerMine),
            for (final g in builtInStickerGroups) (g.id, stickerGroupLabel(l, g.id)),
          ],
          selected: _group,
          onSelect: (id) => setState(() => _group = id),
        ),
        SizedBox(
          height: widget.cell * 2 + BcSpace.xs,
          child: SideFade(
            child: GridView.builder(
              // 묶음을 바꾸면 처음부터.
              key: ValueKey('decor.stickers.$_group'),
              scrollDirection: Axis.horizontal,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: BcSpace.xs,
                crossAxisSpacing: BcSpace.xs,
              ),
              itemCount: _group == _mine ? mine.length + 1 : all.length,
              itemBuilder: (context, i) => _group == _mine
                  ? _MineCell(
                      id: i == 0 ? null : mine[i - 1],
                      label: i == 0 ? l.stickerTitle : l.stickerMineItem(i),
                      onTap: i == 0
                          ? () => unawaited(_make())
                          : () => addDecor(context, c, () => c.addSticker(mine[i - 1])),
                      onLongPress: i == 0 ? null : () => unawaited(_remove(mine[i - 1])),
                    )
                  : Semantics(
                      button: true,
                      label: l.stickerItem(stickerGroupLabel(l, _group), i + 1),
                      excludeSemantics: true,
                      child: Material(
                        color: t.surface,
                        borderRadius: BorderRadius.circular(BcRadius.md),
                        child: InkWell(
                          key: ValueKey('decor.sticker.${all[i].id}'),
                          onTap: () => addDecor(context, c, () => c.addSticker(all[i].id)),
                          borderRadius: BorderRadius.circular(BcRadius.md),
                          child: Padding(
                            padding: const EdgeInsets.all(BcSpace.sm),
                            child: Image.asset(
                              all[i].asset,
                              cacheWidth: 160,
                              // 흰 낙서는 화면 글자색으로 보여 준다 (밝은 화면에서 안 보이지 않게).
                              color: (group?.tint ?? false) ? t.textPrimary : null,
                              fit: BoxFit.contain,
                            ),
                          ),
                        ),
                      ),
                    ),
            ),
          ),
        ),
        const SizedBox(height: BcSpace.sm),
      ],
    );
  }
}

/// 내 스티커 한 칸 ([id] 가 없으면 만들기).
class _MineCell extends ConsumerWidget {
  const new({required this.id, required this.label, required this.onTap, this.onLongPress});

  final String? id;
  final String label;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = BcTheme.of(context);
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      onLongPress: onLongPress,
      child: Material(
        color: t.surface,
        borderRadius: BorderRadius.circular(BcRadius.md),
        child: InkWell(
          key: ValueKey('decor.mine.${id ?? 'new'}'),
          onTap: onTap,
          onLongPress: onLongPress,
          borderRadius: BorderRadius.circular(BcRadius.md),
          child: switch (id) {
            null => Icon(Icons.add_photo_alternate_outlined, color: t.accentText),
            final id => Padding(
              padding: const EdgeInsets.all(BcSpace.xs),
              child: FutureBuilder(
                future: ref.read(myStickersProvider).file(id),
                builder: (context, f) => f.hasData
                    ? Image.file(
                        f.data!,
                        cacheWidth: 160,
                        fit: BoxFit.contain,
                        errorBuilder: (_, _, _) =>
                            Icon(Icons.broken_image_outlined, color: t.textTertiary),
                      )
                    : const SizedBox.shrink(),
              ),
            ),
          },
        ),
      ),
    );
  }
}

/// 모자이크: 안내 한 줄 + 얼굴 모두 가리기 + 한 획 되돌리기.
class MosaicBar extends StatelessWidget {
  const new({super.key, required this.c, required this.draft});

  final EditorController c;
  final ToolDraft draft;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final strokes = draft.params['strokes'];
    final erase = MosaicMode.of(draft.params['style']) == MosaicMode.erase;
    return LayoutBuilder(
      builder: (context, box) => Row(
        children: [
          Expanded(
            child: Text(
              erase ? l.mosaicEraseHint : l.mosaicHint,
              key: const ValueKey('mosaic.hint'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          if (c.hasFace && !erase)
            // 큰 글씨에서도 안내와 되돌리기가 밀려나지 않게.
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: box.maxWidth * 0.55),
              child: TextButton.icon(
                key: const ValueKey('mosaic.faces'),
                onPressed: c.hideFaces,
                icon: const Icon(Icons.face_outlined),
                label: Text(l.mosaicFacesButton, maxLines: 2),
              ),
            ),
          IconButton(
            key: const ValueKey('mosaic.undo'),
            tooltip: l.pushUndoStroke,
            onPressed: strokes is List && strokes.isNotEmpty ? c.undoStroke : null,
            icon: const Icon(Icons.undo),
          ),
        ],
      ),
    );
  }
}

/// 프레임 고르기: 내 사진에 두른 작은 그림으로.
class FrameChoices extends StatelessWidget {
  const new({
    super.key,
    required this.sourcePath,
    required this.kinds,
    required this.selected,
    required this.color,
    required this.onSelect,
  });

  final String sourcePath;
  final List<String> kinds;
  final String? selected;
  final Object? color;
  final ValueChanged<String> onSelect;

  static const double _w = 66;
  static const double _h = 82;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final t = BcTheme.of(context);
    final style = Theme.of(context).textTheme.labelSmall;
    final line = MediaQuery.textScalerOf(context).scale(style?.fontSize ?? 11) * 1.6;
    final photo = Image.file(
      File(sourcePath),
      cacheWidth: 160,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => ColoredBox(color: t.border),
    );
    return SizedBox(
      height: _h + line + BcSpace.md,
      child: SideFade(
        child: ListView.separated(
          key: const ValueKey('decor.frames'),
          scrollDirection: Axis.horizontal,
          itemCount: kinds.length,
          separatorBuilder: (_, _) => const SizedBox(width: BcSpace.sm),
          itemBuilder: (context, i) {
            final kind = kinds[i];
            final f = kind == 'none' ? null : (kind: kind, color: hexColor(color), size: 0.6);
            // 어느 프레임이든 같은 칸에 꽉 차게 — 안쪽 사진 비율은 조금 달라도 된다.
            final inner = photoIn(f, const Size(3, 3.8), framedSize(f, const Size(3, 3.8)) * 20);
            final outer = framedSize(f, const Size(3, 3.8)) * 20;
            return ChoiceCard(
              key: ValueKey('decor.frame.$kind'),
              label: paramValueLabel(l, kind),
              selected: kind == selected,
              width: _w,
              height: _h,
              onTap: () => onSelect(kind),
              child: Padding(
                padding: const EdgeInsets.all(BcSpace.xs),
                child: FittedBox(
                  child: SizedBox.fromSize(
                    size: outer,
                    child: CustomPaint(
                      painter: f == null ? null : _FrameArt(f, inner, front: false),
                      foregroundPainter: f == null ? null : _FrameArt(f, inner, front: true),
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          inner.left,
                          inner.top,
                          outer.width - inner.right,
                          outer.height - inner.bottom,
                        ),
                        child: SizedBox.fromSize(size: inner.size, child: photo),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _FrameArt extends CustomPainter {
  const new(this.frame, this.inner, {required this.front});

  final Frame frame;
  final Rect inner;
  final bool front;

  @override
  void paint(Canvas canvas, Size size) => front
      ? paintFrameFront(canvas, size, inner, frame)
      : paintFrameBack(canvas, size, inner, frame);

  @override
  bool shouldRepaint(_FrameArt old) => old.frame != frame || old.inner != inner;
}
