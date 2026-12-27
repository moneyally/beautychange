import 'dart:async';

import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/widgets/bc_sheet.dart';
import 'package:beautychange/core/widgets/bc_top_bar.dart';
import 'package:beautychange/features/ai/ai_memory.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// 기억 켜기 전에 한 번 묻는다: 무엇을·어디에·어떻게 지우는지 (개인정보 처리방침 제3조·제5조).
/// 이미 켜져 있으면 바로 true.
Future<bool> ensureAiMemory(BuildContext context, WidgetRef ref) async {
  if (ref.read(aiMemoryProvider).on) return true;
  final l = AppLocalizations.of(context);
  final ok = await showBcSheet(
    context,
    title: l.aiMemoryConsentTitle,
    body: l.aiMemoryConsentBody,
    primary: l.aiMemoryConsentAccept,
    secondary: l.commonLater,
  );
  if (ok != true) return false;
  await ref.read(aiMemoryProvider.notifier).setOn(on: true);
  return true;
}

/// 나 탭 > 설정 > 소담 기억: 켜기·끄기, 적어 둔 줄 보기·지우기.
class AiMemoryPage extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final c = BcTheme.of(context);
    final text = Theme.of(context).textTheme;
    final memory = ref.watch(aiMemoryProvider);
    final n = ref.read(aiMemoryProvider.notifier);
    return Scaffold(
      appBar: BcTopBar(title: l.aiMemoryTitle),
      body: ListView(
        key: const ValueKey('aiMemory.list'),
        children: [
          SwitchListTile(
            key: const ValueKey('aiMemory.on'),
            title: Text(l.aiMemorySwitch),
            subtitle: Text(l.aiMemorySwitchBody),
            value: memory.on,
            onChanged: (on) async {
              if (on) {
                await ensureAiMemory(context, ref);
                return;
              }
              // 끄면 적어 둔 것도 지운다 — 지울 게 있으면 한 번 묻는다.
              if (memory.notes.isNotEmpty) {
                final sure = await showBcSheet(
                  context,
                  title: l.aiMemoryOffTitle,
                  body: l.aiMemoryOffBody,
                  primary: l.aiMemoryOffConfirm,
                  secondary: l.commonCancel,
                  destructive: true,
                );
                if (sure != true) return;
              }
              await n.setOn(on: false);
            },
          ),
          const Divider(height: 1),
          if (memory.notes.isEmpty)
            Padding(
              key: const ValueKey('aiMemory.empty'),
              padding: const EdgeInsets.all(BcSpace.xl),
              child: Text(
                memory.on ? l.aiMemoryEmpty : l.aiMemoryOffHint,
                style: text.bodyMedium?.copyWith(color: c.textSecondary),
              ),
            ),
          for (final (i, note) in memory.notes.indexed)
            ListTile(
              key: ValueKey('aiMemory.item.$i'),
              title: Text(note.text),
              subtitle: Text(l.aiMemoryNoteDate(note.saved.toLocal())),
              trailing: IconButton(
                key: ValueKey('aiMemory.remove.$i'),
                tooltip: l.aiMemoryRemoveTooltip,
                icon: Icon(
                  Icons.close_rounded,
                  size: BcSize.backIcon - BcSpace.xs,
                  color: c.textSecondary,
                ),
                onPressed: () => unawaited(n.remove(note.text)),
              ),
            ),
          if (memory.notes.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(BcSpace.lg),
              child: TextButton(
                key: const ValueKey('aiMemory.clear'),
                onPressed: () async {
                  final sure = await showBcSheet(
                    context,
                    title: l.aiMemoryClearTitle,
                    primary: l.aiMemoryClearConfirm,
                    secondary: l.commonCancel,
                    destructive: true,
                  );
                  if (sure == true) await n.clear();
                },
                child: Text(l.aiMemoryClearButton),
              ),
            ),
        ],
      ),
    );
  }
}
