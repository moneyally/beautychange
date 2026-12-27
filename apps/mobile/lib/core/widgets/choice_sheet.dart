import 'package:beautychange/core/design/tokens.g.dart';
import 'package:material_ui/material_ui.dart';

/// 하나만 고르는 하단 시트 (언어·화면 밝기). 지금 값에 ✓, 누르면 그 값으로 닫힌다.
/// 큰 글씨·작은 화면에서도 넘치지 않게 목록을 스크롤로 감싼다.
Future<T?> showChoiceSheet<T>(
  BuildContext context, {
  required String title,
  required List<(T, String)> options,
  required T current,
  String keyPrefix = 'choice',
}) => showModalBottomSheet<T>(
  // 떠 있는 탭 알약 위로 (ADR 0074).
  useRootNavigator: true,
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  builder: (context) {
    final theme = Theme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: BcSpace.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(BcSpace.xxl, 0, BcSpace.xxl, BcSpace.sm),
            child: Text(title, style: theme.textTheme.titleLarge),
          ),
          for (final (value, label) in options)
            ListTile(
              key: ValueKey('$keyPrefix.$value'),
              contentPadding: const EdgeInsets.symmetric(horizontal: BcSpace.xxl),
              title: Text(label),
              selected: value == current,
              trailing: value == current ? const Icon(Icons.check) : null,
              onTap: () => Navigator.of(context).pop(value),
            ),
        ],
      ),
    );
  },
);
