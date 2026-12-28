import 'dart:async';

import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/face_picker.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/per_face.dart';
import 'package:beautychange/features/presets/preset_store.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// 내 보정 줄 (ADR 0040): 저장해 둔 보정을 누르면 입고, 다시 누르면 벗는다. 저장할 보정이 있으면 [내 보정 저장].
/// 저장한 것도 저장할 것도 없으면 자리를 차지하지 않는다.
class PresetBar extends ConsumerWidget {
  const new({super.key, required this.controller, required this.stack, this.leading = const []});

  final EditorController controller;

  /// 맨 앞에 붙일 알약 (사진 보고 제안).
  final List<Widget> leading;

  /// 편집 기록이 바뀌면 다시 그린다 (입은 표시·저장 버튼).
  final EditStack stack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final presets = ref.watch(presetsProvider).value ?? const [];
    final canSave = controller.canSavePreset;
    if (presets.isEmpty && !canSave && leading.isEmpty) return const SizedBox.shrink();
    final worn = controller.wornPreset;
    return SizedBox(
      height: BcSize.touchTarget + BcSpace.xs,
      child: ListView(
        key: const ValueKey('preset.bar'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg),
        children: [
          ...leading,
          // 저장할 게 없을 땐 흐리게 자리만 지킨다 — 사라지면 옆 칩이 밀려 와서, 벗으려고 또 누른 자리에 다른 칩이 온다.
          BarChip(
            key: const ValueKey('preset.save'),
            label: l.presetSaveButton,
            icon: Icons.add,
            onTap: canSave ? () => unawaited(_save(context, ref, presets)) : null,
          ),
          for (final p in presets)
            BarChip(
              key: ValueKey('preset.${p.id}'),
              label: p.name,
              selected: p.id == worn,
              onTap: () => unawaited(_toggle(context, p, worn: p.id == worn)),
              onLongPress: () => unawaited(_manage(context, ref)),
            ),
          if (presets.isNotEmpty)
            IconButton(
              key: const ValueKey('preset.manage'),
              tooltip: l.presetManageTooltip,
              onPressed: () => unawaited(_manage(context, ref)),
              icon: const Icon(Icons.more_horiz),
            ),
        ],
      ),
    );
  }

  Future<void> _toggle(BuildContext context, BeautyPreset p, {required bool worn}) async {
    unawaited(HapticFeedback.selectionClick());
    if (worn) {
      await controller.undo();
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final noFace = AppLocalizations.of(context).editorNoFaceToast;
    FaceGeometry? face;
    // 여러 명 사진: 옆 사람에게 걸리지 않게 먼저 묻는다 (메이투 후기 불만, ADR 0038).
    if (controller.asksWho && p.hasFaceTools()) {
      final who = await _askWho(context, controller);
      if (who == null) return;
      face = who.face;
    }
    final done = await controller.wearPreset(p, face: face);
    if (!done && messenger.mounted) {
      messenger.showSnackBar(SnackBar(content: Text(noFace)));
    }
  }

  Future<void> _save(BuildContext context, WidgetRef ref, List<BeautyPreset> presets) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final names = {for (final p in presets) p.name};
    var n = 1;
    while (names.contains(l.presetDefaultName(n))) {
      n++;
    }
    final made = await showModalBottomSheet<BeautyPreset>(
      // 떠 있는 탭 알약 위로 (ADR 0074).
      useRootNavigator: true,
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => _SaveSheet(controller: controller, name: l.presetDefaultName(n)),
    );
    if (made == null || !context.mounted) return;
    ref
        .read(analyticsProvider)
        .presetSave(tools: made.values.length, withColor: made.hasImageTools());
    await ref.read(presetsProvider.notifier).add(made);
    if (messenger.mounted) messenger.showSnackBar(SnackBar(content: Text(l.presetSavedToast)));
  }

  Future<void> _manage(BuildContext context, WidgetRef ref) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final notifier = ref.read(presetsProvider.notifier);
    final id = await showModalBottomSheet<String>(
      // 떠 있는 탭 알약 위로 (ADR 0074).
      useRootNavigator: true,
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => const _ManageSheet(),
    );
    if (id == null) return;
    final bringBack = await notifier.delete(id);
    if (!messenger.mounted) return;
    messenger.showSnackBar(
      SnackBar(
        persist: false, // 버튼이 있으면 기본값이 "안 사라짐"이다
        content: Text(l.presetDeletedToast),
        action: SnackBarAction(label: l.editorUndo, onPressed: () => unawaited(bringBack())),
      ),
    );
  }
}

/// 편집기 아이콘 줄 위 알약 하나 (내 보정·사진 보고 제안이 같이 쓴다).
class BarChip extends StatelessWidget {
  const new({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.selected = false,
    this.onLongPress,
  });

  final String label;
  final IconData? icon;
  final bool selected;

  /// null 이면 지금은 누를 수 없다 (흐리게).
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    final color = selected
        ? p.onAccentSoft
        : onTap == null
        ? p.textSecondary.withValues(alpha: 0.5)
        : p.textPrimary;
    return Padding(
      padding: const EdgeInsets.only(right: BcSpace.sm),
      child: Semantics(
        button: true,
        enabled: onTap != null,
        selected: selected,
        label: label,
        excludeSemantics: true,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          borderRadius: BorderRadius.circular(BcRadius.pill),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: BcSize.touchTarget),
            child: Center(
              child: AnimatedContainer(
                duration: BcMotion.fast,
                padding: const EdgeInsets.symmetric(horizontal: BcSpace.md, vertical: BcSpace.sm),
                decoration: BoxDecoration(
                  color: selected ? p.accentSoft : p.surface,
                  borderRadius: BorderRadius.circular(BcRadius.pill),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (icon != null) ...[
                      Icon(icon, size: BcSpace.lg, color: color),
                      const SizedBox(width: BcSpace.xs),
                    ],
                    Text(
                      label,
                      maxLines: 1,
                      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.4),
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(color: color),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 누구에게 입힐까요 (null = 닫음, face null = 모두).
Future<({FaceGeometry? face})?> _askWho(BuildContext context, EditorController c) =>
    showModalBottomSheet<({FaceGeometry? face})>(
      // 떠 있는 탭 알약 위로 (ADR 0074).
      useRootNavigator: true,
      context: context,
      useSafeArea: true,
      builder: (context) => Padding(
        padding: const EdgeInsets.only(bottom: BcSpace.xxl),
        child: Column(
          key: const ValueKey('preset.who'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(BcSpace.xxl, 0, BcSpace.xxl, BcSpace.md),
              child: Text(
                AppLocalizations.of(context).presetWhoApply,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            FacePicker(
              sourcePath: c.sourcePath!,
              faces: c.people,
              selected: null,
              onPick: (f) => Navigator.of(context).pop((face: f)),
            ),
          ],
        ),
      ),
    );

class _SaveSheet extends StatefulWidget {
  const new({required this.controller, required this.name});

  final EditorController controller;
  final String name;

  @override
  State<_SaveSheet> createState() => _SaveSheetState();
}

class _SaveSheetState extends State<_SaveSheet> {
  late final _name = TextEditingController(text: widget.name);
  late final List<FaceGeometry> _own = widget.controller.ownFaces;

  /// 한 사람만 따로 고쳤으면 그 사람부터.
  late FaceGeometry? _face = _own.firstOrNull;
  bool _withImage = true;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  BeautyPreset _made({bool? withImage}) {
    final name = _name.text.trim();
    return widget.controller.presetNow(
      name: name.isEmpty ? widget.name : name,
      face: _face,
      withImage: withImage ?? _withImage,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final all = _made(withImage: true);
    // 얼굴 보정과 필터·색이 다 있을 때만 고르게 한다 (한쪽뿐이면 물을 게 없다).
    final both = all.hasFaceTools() && all.hasImageTools();
    final made = both ? _made() : all;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        BcSpace.xxl,
        0,
        BcSpace.xxl,
        BcSpace.lg + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l.presetSaveTitle, style: theme.textTheme.titleLarge),
          const SizedBox(height: BcSpace.sm),
          Text(l.presetSaveBody, style: theme.textTheme.bodyMedium),
          const SizedBox(height: BcSpace.lg),
          if (_own.isNotEmpty) ...[
            Text(l.presetWhoSave, style: theme.textTheme.labelLarge),
            FacePicker(
              sourcePath: widget.controller.sourcePath!,
              faces: widget.controller.people,
              selected: _face == null ? null : faceIdOf(_face!),
              onPick: (f) => setState(() => _face = f),
            ),
            const SizedBox(height: BcSpace.sm),
          ],
          TextField(
            key: const ValueKey('preset.name'),
            controller: _name,
            maxLength: 12,
            decoration: InputDecoration(labelText: l.presetNameLabel),
          ),
          if (both)
            SwitchListTile(
              key: const ValueKey('preset.withColor'),
              contentPadding: EdgeInsets.zero,
              title: Text(l.presetWithColor),
              value: _withImage,
              onChanged: (v) => setState(() => _withImage = v),
            ),
          const SizedBox(height: BcSpace.md),
          FilledButton(
            key: const ValueKey('preset.save.done'),
            onPressed: made.isEmpty ? null : () => Navigator.of(context).pop(_made()),
            child: Text(l.commonSave),
          ),
        ],
      ),
    );
  }
}

/// 내 보정 목록: 이름 바꾸기 · 지우기. 지울 것을 고르면 그 id 로 닫힌다 (되돌리기 안내는 편집기에서).
class _ManageSheet extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final presets = ref.watch(presetsProvider).value ?? const [];
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: BcSpace.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(BcSpace.xxl, 0, BcSpace.xxl, BcSpace.sm),
            child: Text(l.presetManageTitle, style: Theme.of(context).textTheme.titleLarge),
          ),
          for (final p in presets)
            ListTile(
              contentPadding: const EdgeInsets.only(left: BcSpace.xxl, right: BcSpace.md),
              title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(l.presetToolCount(p.values.length)),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    key: ValueKey('preset.rename.${p.id}'),
                    tooltip: l.projectsRename,
                    onPressed: () => unawaited(_rename(context, ref, p)),
                    icon: const Icon(Icons.edit_outlined),
                  ),
                  IconButton(
                    key: ValueKey('preset.delete.${p.id}'),
                    tooltip: l.projectsDelete,
                    onPressed: () => Navigator.of(context).pop(p.id),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _rename(BuildContext context, WidgetRef ref, BeautyPreset p) async {
    final notifier = ref.read(presetsProvider.notifier);
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _RenameDialog(initial: p.name),
    );
    final next = name?.trim() ?? '';
    if (next.isNotEmpty && next != p.name) await notifier.rename(p.id, next);
  }
}

class _RenameDialog extends StatefulWidget {
  const new({required this.initial});

  final String initial;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final _name = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l.projectsRename),
      content: TextField(
        key: const ValueKey('preset.rename.field'),
        controller: _name,
        autofocus: true,
        maxLength: 12,
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l.commonCancel)),
        FilledButton(
          onPressed: () => Navigator.pop(context, _name.text),
          child: Text(l.commonDone),
        ),
      ],
    );
  }
}
