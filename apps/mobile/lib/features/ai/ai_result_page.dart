import 'dart:async';
import 'dart:io';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/l10n/ai_labels.g.dart';
import 'package:beautychange/core/permissions/permission_flow.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/widgets/bc_top_bar.dart';
import 'package:beautychange/core/widgets/swipe_dismiss.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_history.dart';
import 'package:beautychange/features/ai/ai_report_sheet.dart';
import 'package:beautychange/features/id_photo/id_photo_page.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// 공유 바로가기 앱 이름 (ARB share* 키 — 상표 예외).
String shareTargetLabel(AppLocalizations l, ShareTarget t) => switch (t) {
  ShareTarget.kakaotalk => l.shareKakaoTalk,
  ShareTarget.telegram => l.shareTelegram,
  ShareTarget.sms => l.shareSms,
  ShareTarget.whatsapp => l.shareWhatsApp,
  ShareTarget.messenger => l.shareMessenger,
  ShareTarget.instagram => l.shareInstagramDm,
};

EvTarget shareTargetEvent(ShareTarget t) => switch (t) {
  ShareTarget.kakaotalk => EvTarget.kakaotalk,
  ShareTarget.telegram => EvTarget.telegram,
  ShareTarget.sms => EvTarget.sms,
  ShareTarget.whatsapp => EvTarget.whatsapp,
  ShareTarget.messenger => EvTarget.messenger,
  ShareTarget.instagram => EvTarget.instagramDm,
};

/// 결과 한 장을 앨범에 저장 (결과 화면·AI 대화가 같이 쓴다).
Future<void> saveAiResult(BuildContext context, WidgetRef ref, String path) async {
  final l = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  try {
    final access = await ensurePermission(context, ref, PermissionKind.photosAdd);
    if (!access.usable) return;
    await ref.read(mediaLibraryProvider).save(path, album: 'Beautychange');
    messenger.showSnackBar(SnackBar(content: Text(l.aiSavedToast)));
  } on EngineException {
    messenger.showSnackBar(SnackBar(content: Text(l.aiSaveFailedToast)));
  }
}

/// 결과 여러 장을 한 번에 앨범에 (알림은 한 번). 한 장이면 [saveAiResult] 와 같다.
Future<void> saveAiResults(BuildContext context, WidgetRef ref, List<String> paths) async {
  if (paths.length == 1) return await saveAiResult(context, ref, paths.single);
  final l = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  try {
    final access = await ensurePermission(context, ref, PermissionKind.photosAdd);
    if (!access.usable) return;
    final library = ref.read(mediaLibraryProvider);
    for (final path in paths) {
      await library.save(path, album: 'Beautychange');
    }
    messenger.showSnackBar(SnackBar(content: Text(l.aiSavedAllToast(paths.length))));
  } on EngineException {
    messenger.showSnackBar(SnackBar(content: Text(l.aiSaveFailedToast)));
  }
}

Future<void> shareAiResult(
  BuildContext context,
  WidgetRef ref,
  String path, {
  ShareTarget? target,
}) async {
  final l = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  ref
      .read(analyticsProvider)
      .shareTap(target: target == null ? EvTarget.system : shareTargetEvent(target));
  try {
    await ref.read(sharerProvider).share(path, target: target);
  } on EngineException {
    messenger.showSnackBar(SnackBar(content: Text(l.aiShareFailedToast)));
  }
}

final FutureProvider<List<ShareTarget>> _installedTargetsProvider =
    FutureProvider.autoDispose<List<ShareTarget>>((ref) async {
      try {
        return await ref.watch(sharerProvider).installedTargets();
      } on EngineException {
        return const [];
      }
    });

/// 결과 보기: 여러 장이면 넘겨 보며 고르고, 고른 장을 사진첩에 저장하거나 바로 공유한다.
class AiResultPage extends ConsumerStatefulWidget {
  const new({super.key, required this.jobId, this.idSpec, this.start = 0});

  final String jobId;

  /// 처음 보일 장 (대화 격자에서 누른 장).
  final int start;

  /// 맞출 증명사진 규격. 보관함에서 열었으면 없다 → 가장 흔한 이력서 크기.
  final String? idSpec;

  @override
  ConsumerState<AiResultPage> createState() => _AiResultPageState();
}

class _AiResultPageState extends ConsumerState<AiResultPage> {
  late final _pages = PageController(initialPage: widget.start);
  late int _index = widget.start;
  bool _saving = false;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _save(String path) async {
    setState(() => _saving = true);
    await saveAiResult(context, ref, path);
    if (mounted) setState(() => _saving = false);
  }

  Future<void> _share(String path, ShareTarget? target) =>
      shareAiResult(context, ref, path, target: target);

  /// 지금 장 신고 (ADR 0022, 앱을 나가지 않고): 이유 고르기 → 서버에 보냄 → 이 장은 숨긴다.
  Future<void> _report(String path) async {
    final api = ref.read(aiApiProvider);
    final n = aiResultIndexOf(path);
    if (api == null || n == null) return;
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final picked = await showAiReportSheet(context);
    if (picked == null || !mounted) return;
    try {
      await api.report(widget.jobId, n, reason: picked.$1, note: picked.$2);
    } on AiApiException {
      messenger.showSnackBar(SnackBar(content: Text(l.aiReportFailedToast)));
      return;
    }
    await ref.read(aiHistoryProvider.notifier).hideResult(widget.jobId, path);
    messenger.showSnackBar(SnackBar(content: Text(l.aiReportDoneToast)));
    if (!mounted) return;
    final left = ref.read(aiHistoryProvider).where((e) => e.jobId == widget.jobId).firstOrNull;
    if (left == null || left.paths.isEmpty) {
      context.popOrHome();
    } else {
      setState(() => _index = _index.clamp(0, left.paths.length - 1));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final theme = Theme.of(context);
    final entry = ref.watch(
      aiHistoryProvider.select((h) => h.where((e) => e.jobId == widget.jobId).firstOrNull),
    );
    final paths = entry?.paths ?? const <String>[];
    final idPhoto = entry?.template == idPhotoAiTemplate;
    final targets = ref.watch(_installedTargetsProvider).value ?? const [];
    final current = paths.isEmpty ? null : paths[_index.clamp(0, paths.length - 1)];

    return Scaffold(
      appBar: BcTopBar(
        title: entry == null ? null : aiTemplateLabel(l, entry.template),
        actions: [
          // 서버에 닿을 때만 (신고는 서버로 간다). 스토어 정책: AI 결과는 앱 안에서 신고할 수 있어야 한다.
          if (current != null && ref.watch(aiApiProvider) != null)
            IconButton(
              key: const ValueKey('ai.report'),
              tooltip: l.aiReportTooltip,
              icon: const Icon(Icons.outlined_flag),
              onPressed: () => unawaited(_report(current)),
            ),
        ],
      ),
      body: Column(
        children: [
          if (paths.length > 1)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg),
              child: Text(l.aiPickResult, style: theme.textTheme.bodyMedium),
            ),
          Expanded(
            // 옆으로 넘기고, 아래로 밀면 닫힌다 (오너 '슬라이드 다 되게').
            child: SwipeDismiss(
              onDismiss: () => context.popOrHome(),
              child: PageView.builder(
                controller: _pages,
                itemCount: paths.length,
                onPageChanged: (i) => setState(() => _index = i),
                itemBuilder: (_, i) => Padding(
                  padding: const EdgeInsets.all(BcSpace.lg),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(BcRadius.xl),
                    child: Image.file(
                      File(paths[i]),
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => ColoredBox(color: p.surface),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (paths.length > 1)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < paths.length; i++)
                  AnimatedContainer(
                    duration: BcMotion.fast,
                    margin: const EdgeInsets.all(BcSpace.xxs),
                    width: i == _index ? 18 : 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: i == _index ? p.accent : p.border,
                      borderRadius: BorderRadius.circular(BcRadius.pill),
                    ),
                  ),
              ],
            ),
        ],
      ),
      bottomNavigationBar: current == null
          ? null
          : SafeArea(
              // 글씨가 아주 커도 사진 자리는 남긴다 (단추 줄만 넘겨 본다).
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.5),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(
                    BcSpace.lg,
                    BcSpace.sm,
                    BcSpace.lg,
                    BcSpace.lg,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (targets.isNotEmpty) ...[
                        SizedBox(
                          height: _ShareTargetButton.heightOf(context),
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            children: [
                              for (final t in targets)
                                _ShareTargetButton(
                                  label: shareTargetLabel(l, t),
                                  onTap: () => unawaited(_share(current, t)),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: BcSpace.sm),
                      ],
                      // 증명사진은 크기를 맞춰야 쓸 수 있다 → 저장·공유보다 앞.
                      if (idPhoto) ...[
                        FilledButton.icon(
                          key: const ValueKey('ai.toIdPhoto'),
                          onPressed: () => context.push(
                            Routes.idPhotoWith(
                              spec: widget.idSpec ?? idPhotoAiSpec,
                              source: current,
                              fromAi: true,
                            ),
                          ),
                          icon: const Icon(Icons.badge_outlined),
                          label: Text(l.idPhotoFromAi),
                        ),
                        const SizedBox(height: BcSpace.sm),
                      ],
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _saving ? null : () => unawaited(_save(current)),
                              icon: const Icon(Icons.download_outlined),
                              label: Text(l.aiSaveButton),
                            ),
                          ),
                          const SizedBox(width: BcSpace.md),
                          Expanded(
                            child: idPhoto
                                ? OutlinedButton.icon(
                                    onPressed: () => unawaited(_share(current, null)),
                                    icon: const Icon(Icons.ios_share),
                                    label: Text(l.aiShareButton),
                                  )
                                : FilledButton.icon(
                                    onPressed: () => unawaited(_share(current, null)),
                                    icon: const Icon(Icons.ios_share),
                                    label: Text(l.aiShareButton),
                                  ),
                          ),
                        ],
                      ),
                      TextButton(onPressed: () => context.popOrHome(), child: Text(l.aiRegenerate)),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}

class _ShareTargetButton extends StatelessWidget {
  const new({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  /// 동그라미 + 간격 + 이름 한 줄 (기기 글자 배율 반영).
  static double heightOf(BuildContext context) {
    final s = Theme.of(context).textTheme.labelSmall;
    final line = MediaQuery.textScalerOf(context).scale(s?.fontSize ?? 11) * (s?.height ?? 1.45);
    return 48 + BcSpace.xs + line + 2;
  }

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(right: BcSpace.md),
      child: Semantics(
        button: true,
        label: label,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(BcRadius.md),
          child: SizedBox(
            width: 64,
            child: Column(
              children: [
                CircleAvatar(
                  radius: 24,
                  backgroundColor: p.accentSoft,
                  child: Text(
                    label.characters.first,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(color: p.onAccentSoft),
                  ),
                ),
                const SizedBox(height: BcSpace.xs),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
