import 'dart:async';
import 'dart:io';

import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/storage/app_dirs.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pasteboard/pasteboard.dart';

/// 클립보드의 사진 바이트 (없으면 null). 시험은 가짜로 바꾼다 (플러그인이 없다).
final clipboardImageProvider = Provider<Future<Uint8List?> Function()>(
  (_) => () async {
    try {
      final b = await Pasteboard.image;
      return b == null || b.isEmpty ? null : b;
    } on Object {
      return null;
    }
  },
);

/// 붙여넣은 사진을 앱 폴더에 파일로 둔다 → 고른 사진과 같은 길(경로)로 보낸다. 형식을 모르면 null.
final pastedPhotoStoreProvider = Provider<Future<String?> Function(Uint8List)>(
  (ref) => (bytes) async {
    final ext = photoExtOf(bytes);
    if (ext == null) return null;
    final dirs = await ref.read(appDirsProvider.future);
    final dir = await Directory('${dirs.root.path}/pasted').create(recursive: true);
    final file = File('${dir.path}/${DateTime.now().microsecondsSinceEpoch}.$ext');
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  },
);

/// 바이트 머리로 사진 형식 (png·jpg·webp — 서버가 받는 셋). 그 밖은 null.
String? photoExtOf(Uint8List b) {
  bool at(int i, List<int> want) =>
      b.length >= i + want.length && [for (var k = 0; k < want.length; k++) b[i + k]].equals(want);
  if (at(0, [0x89, 0x50, 0x4E, 0x47])) return 'png';
  if (at(0, [0xFF, 0xD8, 0xFF])) return 'jpg';
  if (at(0, [0x52, 0x49, 0x46, 0x46]) && at(8, [0x57, 0x45, 0x42, 0x50])) return 'webp';
  return null;
}

extension on List<int> {
  bool equals(List<int> o) {
    if (length != o.length) return false;
    for (var i = 0; i < length; i++) {
      if (this[i] != o[i]) return false;
    }
    return true;
  }
}

/// 붙여넣기 단추. 말 칸이 비어 있을 때만 보인다 (적던 말을 덮지 않게 — 중간에 넣기는 길게 누르는 기본 메뉴로).
/// [onImage] 를 주면 복사해 둔 사진을 먼저 본다: 사진이면 사진으로 붙이고, 아니면 글을 넣는다.
///
/// 누르기 전에는 클립보드를 읽지 않는다: 아이폰은 앱이 읽으면 '붙여넣기 허용' 창을, 안드로이드는 알림을 띄운다
/// (docs/research/ai_prompt_ux_2026-12-24.md 2장).
class PromptPasteButton extends ConsumerWidget {
  const new({super.key, required this.controller, required this.onPasted, this.onImage});

  final TextEditingController controller;
  final VoidCallback onPasted;
  final Future<void> Function(Uint8List bytes)? onImage;

  Future<void> _paste(BuildContext context, WidgetRef ref) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final image = onImage;
    if (image != null) {
      final bytes = await ref.read(clipboardImageProvider)();
      if (!context.mounted) return;
      if (bytes != null) {
        await image(bytes);
        return;
      }
    }
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!context.mounted) return;
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      messenger.showSnackBar(
        SnackBar(content: Text(image == null ? l.aiPasteEmptyToast : l.aiPasteNothingToast)),
      );
      return;
    }
    // 글자 단위로 자른다 (이모지가 반으로 쪼개지지 않게).
    final fit = text.characters.take(aiPromptMaxChars).toString();
    controller.value = TextEditingValue(
      text: fit,
      selection: TextSelection.collapsed(offset: fit.length),
    );
    onPasted();
    if (fit.length < text.length) {
      messenger.showSnackBar(SnackBar(content: Text(l.aiPasteCutToast(aiPromptMaxChars))));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => ValueListenableBuilder(
    valueListenable: controller,
    builder: (context, value, _) => value.text.isNotEmpty
        ? const SizedBox.shrink()
        : IconButton(
            key: const ValueKey('ai.paste'),
            tooltip: AppLocalizations.of(context).aiPasteButton,
            iconSize: BcSize.backIcon,
            color: BcTheme.of(context).textSecondary,
            onPressed: () => unawaited(_paste(context, ref)),
            icon: const Icon(Icons.content_paste_rounded),
          ),
  );
}
