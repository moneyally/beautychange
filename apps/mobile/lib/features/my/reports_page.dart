import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/l10n/ai_labels.g.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/widgets/bc_top_bar.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_report_sheet.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// 내 신고 내역 (서버 GET /v1/ai/reports). AI 서버가 없는 빌드는 나 탭에서 줄 자체를 숨긴다.
final FutureProvider<List<AiReportEntry>> aiMyReportsProvider =
    FutureProvider.autoDispose<List<AiReportEntry>>((ref) async {
      final api = ref.watch(aiApiProvider);
      if (api == null) return const [];
      await api.ensureDevice(birthYear: ref.read(appSettingsProvider).birthYear);
      return await api.myReports();
    });

/// 처리 상태 이름. 기각(dismissed)도 사용자에게는 '살펴봤어요'로 보인다 — 신고자를 탓하는 말을 쓰지 않는다.
String aiReportStatusLabel(AppLocalizations l, String status) => switch (status) {
  'actioned' => l.reportsStatusActioned,
  'reviewed' || 'dismissed' => l.reportsStatusReviewed,
  _ => l.reportsStatusOpen,
};

class AiReportsPage extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final c = BcTheme.of(context);
    final text = Theme.of(context).textTheme;
    final reports = ref.watch(aiMyReportsProvider);
    return Scaffold(
      appBar: BcTopBar(title: l.reportsTitle),
      body: switch (reports) {
        AsyncData(:final value) when value.isEmpty => _Message(
          key: const ValueKey('reports.empty'),
          text: l.reportsEmpty,
        ),
        AsyncData(:final value) => ListView.separated(
          key: const ValueKey('reports.list'),
          itemCount: value.length,
          separatorBuilder: (_, _) => const Divider(height: 1, indent: BcSpace.lg),
          itemBuilder: (context, i) {
            final r = value[i];
            final done = r.status != 'open';
            // 상태는 오른쪽 끝이 아니라 아래 줄에 둔다 (큰 글씨에서 줄 폭을 다 먹지 않게).
            return ListTile(
              key: ValueKey('reports.item.${r.id}'),
              title: Text(aiTemplateLabel(l, r.template)),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    aiReportStatusLabel(l, r.status),
                    key: ValueKey('reports.status.${r.id}'),
                    style: text.labelMedium?.copyWith(
                      color: done ? c.textPrimary : c.textSecondary,
                    ),
                  ),
                  Text(
                    '${aiReportReasonLabel(l, r.reason)} · ${l.reportsDate(r.createdAt.toLocal())}',
                  ),
                ],
              ),
            );
          },
        ),
        AsyncError() => _Message(
          key: const ValueKey('reports.error'),
          text: l.reportsLoadFailed,
          action: (label: l.commonRetry, onTap: () => ref.invalidate(aiMyReportsProvider)),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}

class _Message extends StatelessWidget {
  const new({super.key, required this.text, this.action});

  final String text;
  final ({String label, VoidCallback onTap})? action;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(BcSpace.xxl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            text,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyLarge
                ?.copyWith(color: BcTheme.of(context).textSecondary),
          ),
          if (action case final a?) ...[
            const SizedBox(height: BcSpace.lg),
            OutlinedButton(
              key: const ValueKey('reports.retry'),
              onPressed: a.onTap,
              child: Text(a.label),
            ),
          ],
        ],
      ),
    ),
  );
}
