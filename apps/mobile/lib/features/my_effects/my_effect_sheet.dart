import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:material_ui/material_ui.dart';

/// 내 효과 하나 손보기의 결과: 새 이름이거나 지우기.
sealed class MyEffectEdit {
  const new();
}

class MyEffectRenamed extends MyEffectEdit {
  const new(this.name);

  final String name;
}

class MyEffectDeleted extends MyEffectEdit {
  const new();
}

/// 조각을 다시 고른다 (만들기 판으로).
class MyEffectRemake extends MyEffectEdit {
  const new();
}

/// 이름 바꾸기와 지우기가 한 판에 있다 (동그라미를 길게 누르거나 이름 칸의 … 버튼).
/// 아무것도 안 바꾸고 닫으면 null.
Future<MyEffectEdit?> showMyEffectSheet(BuildContext context, SavedLook effect) =>
    showModalBottomSheet<MyEffectEdit>(
      // 떠 있는 탭 알약 위로 (ADR 0074).
      useRootNavigator: true,
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => _MyEffectSheet(effect: effect),
    );

class _MyEffectSheet extends StatefulWidget {
  const new({required this.effect});

  final SavedLook effect;

  @override
  State<_MyEffectSheet> createState() => _MyEffectSheetState();
}

class _MyEffectSheetState extends State<_MyEffectSheet> {
  late final _name = TextEditingController(text: widget.effect.name);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _done() {
    final name = _name.text.trim();
    final changed = name.isNotEmpty && name != widget.effect.name;
    Navigator.of(context).pop(changed ? MyEffectRenamed(name) : null);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return SingleChildScrollView(
      key: const ValueKey('myEffect.sheet'),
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
          Text(l.myEffectTitle, style: theme.textTheme.titleLarge),
          const SizedBox(height: BcSpace.lg),
          TextField(
            key: const ValueKey('myEffect.name'),
            controller: _name,
            maxLength: 12,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _done(),
            decoration: InputDecoration(labelText: l.presetNameLabel),
          ),
          const SizedBox(height: BcSpace.md),
          FilledButton(
            key: const ValueKey('myEffect.done'),
            onPressed: _done,
            child: Text(l.commonDone),
          ),
          const SizedBox(height: BcSpace.xs),
          if (widget.effect.faceEffect != null)
            TextButton.icon(
              key: const ValueKey('myEffect.remake'),
              onPressed: () => Navigator.of(context).pop(const MyEffectRemake()),
              icon: const Icon(Icons.auto_awesome_outlined),
              label: Text(l.myEffectRemake),
            ),
          TextButton.icon(
            key: const ValueKey('myEffect.delete'),
            onPressed: () => Navigator.of(context).pop(const MyEffectDeleted()),
            icon: const Icon(Icons.delete_outline),
            label: Text(l.projectsDelete),
          ),
        ],
      ),
    );
  }
}
