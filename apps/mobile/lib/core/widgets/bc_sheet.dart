import 'package:beautychange/core/design/tokens.g.dart';
import 'package:material_ui/material_ui.dart';

/// 제목·본문·주 버튼·보조 버튼으로 된 하단 시트. 권한 안내·확인 창이 모두 이 모양을 쓴다.
Future<bool?> showBcSheet(
  BuildContext context, {
  required String primary,
  String? body,
  String? title,
  String? secondary,
  bool destructive = false,
}) => showModalBottomSheet<bool>(
  context: context,
  useSafeArea: true,
  builder: (context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(BcSpace.xxl, 0, BcSpace.xxl, BcSpace.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null) ...[
            Text(title, style: theme.textTheme.titleLarge),
            const SizedBox(height: BcSpace.sm),
          ],
          if (body != null) Text(body, style: theme.textTheme.bodyMedium),
          const SizedBox(height: BcSpace.xxl),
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
    );
  },
);
