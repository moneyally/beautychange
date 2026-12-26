import 'dart:async';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/storage/library_saver.dart';
import 'package:beautychange/core/widgets/bc_sheet.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// 사진을 다 만들고 저장한 뒤 뜨는 판: 공유 · 홈으로 · 계속 편집. 편집기와 콜라주가 같이 쓴다.
///
/// 저장하면 끝난 것이라 큰 버튼은 홈으로다 (오너 갤럭시, 2026-12-26 — 저장하고 갈 데가 없었다).
/// 판 밖을 누르면 그 화면에 그대로 있다. [path] 가 없으면(사본을 지웠으면) 공유 버튼을 빼고 보여 준다.
Future<void> showSavedSheet(
  BuildContext context,
  WidgetRef ref, {
  required String title,
  required String? path,
}) async {
  final l = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final sharer = ref.read(sharerProvider);
  final home = await showBcSheet(
    context,
    title: title,
    body: ref.read(librarySaverProvider).takeSkippedOriginal() ? l.saveOriginalSkipped : null,
    primary: l.exportGoHome,
    secondary: l.exportContinue,
    extra: path == null
        ? null
        : (
            label: l.aiShareButton,
            icon: Icons.ios_share,
            onTap: () => unawaited(
              sharer
                  .share(path, mime: 'image/jpeg')
                  .then(
                    (_) {},
                    onError: (Object _) {
                      messenger.showSnackBar(SnackBar(content: Text(l.aiShareFailedToast)));
                    },
                  ),
            ),
          ),
  );
  if (home == true && context.mounted) context.go(Routes.home);
}
