import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/widgets/keep_words.dart';
import 'package:material_ui/material_ui.dart';

/// 제목·본문·주 버튼·보조 버튼으로 된 하단 시트. 권한 안내·확인 창이 모두 이 모양을 쓴다.
///
/// 기본 시트는 화면 높이의 9/16 까지만 커진다. 본문이 길면(AI 동의 안내 등) 작은 화면에서
/// 버튼이 잘리므로, 높이 제한을 풀고(isScrollControlled) 내용을 스크롤로 감싼다.
Future<bool?> showBcSheet(
  BuildContext context, {
  required String primary,
  String? body,
  String? title,
  String? secondary,
  bool destructive = false,

  /// 시트를 닫지 않는 덧 버튼 (저장 뒤 '공유' 등). 아이콘과 같이 주 버튼 위에 놓는다.
  ({String label, IconData icon, VoidCallback onTap})? extra,
}) => showModalBottomSheet<bool>(
  // 떠 있는 탭 알약 위로 (ADR 0074).
  useRootNavigator: true,
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  builder: (context) {
    final theme = Theme.of(context);
    return SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(BcSpace.xxl, 0, BcSpace.xxl, BcSpace.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null) ...[
              KeepWordsText(title, style: theme.textTheme.titleLarge),
              const SizedBox(height: BcSpace.sm),
            ],
            if (body != null) KeepWordsText(body, style: theme.textTheme.bodyMedium),
            const SizedBox(height: BcSpace.xxl),
            if (extra != null) ...[
              OutlinedButton.icon(
                onPressed: extra.onTap,
                icon: Icon(extra.icon),
                label: Text(extra.label),
              ),
              const SizedBox(height: BcSpace.sm),
            ],
            FilledButton(
              style: destructive
                  ? FilledButton.styleFrom(backgroundColor: theme.colorScheme.error)
                  : null,
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(primary),
            ),
            if (secondary != null) ...[
              const SizedBox(height: BcSpace.xs),
              TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(secondary)),
            ],
          ],
        ),
      ),
    );
  },
);
