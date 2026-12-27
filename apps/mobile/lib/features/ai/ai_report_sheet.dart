import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// 신고 이유 이름 (ARB aiReportReason*). 순서는 [aiReportReasons].
String aiReportReasonLabel(AppLocalizations l, String reason) => switch (reason) {
  'sexual' => l.aiReportReasonSexual,
  'violent' => l.aiReportReasonViolent,
  'hateful' => l.aiReportReasonHateful,
  'minor' => l.aiReportReasonMinor,
  'likeness' => l.aiReportReasonLikeness,
  _ => l.aiReportReasonOther,
};

/// AI 결과 신고 시트 (ADR 0022): 이유 하나 + 더 적을 말(선택). 고르면 (이유, 메모), 닫으면 null.
Future<(String, String?)?> showAiReportSheet(BuildContext context) =>
    showModalBottomSheet<(String, String?)>(
      // 떠 있는 탭 알약 위로 (ADR 0074).
      useRootNavigator: true,
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => const _ReportSheet(),
    );

class _ReportSheet extends StatefulWidget {
  const new();

  @override
  State<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<_ReportSheet> {
  String? _reason;
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Padding(
      // 키보드가 메모 칸을 가리지 않게.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(BcSpace.xxl, 0, BcSpace.xxl, BcSpace.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l.aiReportTitle, style: theme.textTheme.titleLarge),
              const SizedBox(height: BcSpace.sm),
              Text(l.aiReportBody, style: theme.textTheme.bodyMedium),
              const SizedBox(height: BcSpace.md),
              RadioGroup<String>(
                groupValue: _reason,
                onChanged: (v) => setState(() => _reason = v),
                child: Column(
                  children: [
                    for (final r in aiReportReasons)
                      RadioListTile<String>(
                        key: ValueKey('ai.report.$r'),
                        value: r,
                        contentPadding: EdgeInsets.zero,
                        title: Text(aiReportReasonLabel(l, r)),
                      ),
                  ],
                ),
              ),
              TextField(
                key: const ValueKey('ai.report.note'),
                controller: _note,
                maxLength: 500,
                maxLines: 3,
                minLines: 1,
                decoration: InputDecoration(hintText: l.aiReportNoteHint),
              ),
              const SizedBox(height: BcSpace.md),
              FilledButton(
                key: const ValueKey('ai.report.send'),
                onPressed: _reason == null
                    ? null
                    : () {
                        final note = _note.text.trim();
                        Navigator.of(context).pop((_reason!, note.isEmpty ? null : note));
                      },
                child: Text(l.aiReportSendButton),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
