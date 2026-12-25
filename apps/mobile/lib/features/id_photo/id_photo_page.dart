import 'dart:async';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/l10n/id_photo_labels.g.dart';
import 'package:beautychange/core/widgets/bc_pressable.dart';
import 'package:beautychange/core/widgets/bc_top_bar.dart';
import 'package:beautychange/core/widgets/keep_words.dart';
import 'package:beautychange/core/widgets/photo_pick.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// AI 증명사진 템플릿 (이력서·프로필만 — 제출용은 AI 사진을 받지 않는다).
const idPhotoAiTemplate = 'id_photo_studio';

/// AI 결과를 맞출 규격 (자유 용도여야 한다).
const idPhotoAiSpec = 'resume_3x4';

/// AI 로 증명사진을 만들 수 있나: 서버가 있고, 이 나이에 보이는 템플릿일 때만.
final idPhotoAiProvider = Provider<bool>(
  (ref) =>
      ref.watch(aiApiProvider) != null &&
      ref.watch(aiTemplatesProvider).any((t) => t.id == idPhotoAiTemplate),
);

/// '3.5 × 4.5 cm' 처럼. 소수점은 필요할 때만.
String idPhotoSizeText(IdPhotoSpec s) {
  String cm(double mm) {
    final v = mm / 10;
    return v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
  }

  return '${cm(s.widthMm)} × ${cm(s.heightMm)} cm';
}

/// 증명사진 1단계: 어디에 쓸 사진인지 고른다 (설계 docs/design/ID_PHOTO_PLAN.md).
class IdPhotoPage extends ConsumerWidget {
  const new({super.key});

  Future<void> _start(BuildContext context, WidgetRef ref, IdPhotoSpec spec) async {
    final path = (await pickPhotos(context, ref)).firstOrNull;
    if (path == null || !context.mounted) return;
    await context.push(Routes.idPhotoWith(spec: spec.id, source: path));
  }

  /// AI 카드: 사진을 고르면 말이 미리 적힌 만들기 화면이 바로 열린다.
  Future<void> _startAi(BuildContext context, WidgetRef ref) async {
    final path = (await pickPhotos(context, ref)).firstOrNull;
    if (path == null || !context.mounted) return;
    await context.push(
      Routes.aiTemplateWith(idPhotoAiTemplate, photo: path, idSpec: idPhotoAiSpec),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final p = BcTheme.of(context);
    final ai = ref.watch(idPhotoAiProvider);
    Widget section(String title, String body, String id, {Widget? extra}) => SliverPadding(
      padding: const EdgeInsets.fromLTRB(BcSpace.lg, BcSpace.lg, BcSpace.lg, 0),
      sliver: SliverMainAxisGroup(
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleMedium),
                const SizedBox(height: BcSpace.xs),
                KeepWordsText(
                  body,
                  style: theme.textTheme.bodyMedium?.copyWith(color: p.textSecondary),
                ),
                const SizedBox(height: BcSpace.md),
              ],
            ),
          ),
          SliverGrid(
            gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: BcSize.gridCardMax,
              mainAxisExtent: _SpecCard.heightOf(context),
              crossAxisSpacing: BcSpace.md,
              mainAxisSpacing: BcSpace.md,
            ),
            delegate: SliverChildListDelegate([
              for (final s in builtInIdPhotos)
                if (s.section == id)
                  _SpecCard(
                    key: ValueKey('idPhoto.spec.${s.id}'),
                    title: idPhotoLabel(l, s.id),
                    detail: idPhotoSizeText(s),
                    aspect: s.aspect,
                    onTap: () => unawaited(_start(context, ref, s)),
                  ),
              ?extra,
            ]),
          ),
        ],
      ),
    );
    return Scaffold(
      appBar: BcTopBar(title: l.idPhotoTitle),
      body: CustomScrollView(
        slivers: [
          section(
            l.idPhotoFreeTitle,
            l.idPhotoFreeBody,
            'free',
            extra: ai
                ? _SpecCard(
                    key: const ValueKey('idPhoto.ai'),
                    title: l.idPhotoAiCard,
                    detail: l.aiCreditBadge(
                      builtInAiTemplates.firstWhere((t) => t.id == idPhotoAiTemplate).credits,
                    ),
                    aspect: 3 / 4,
                    icon: Icons.photo_camera_front_outlined,
                    onTap: () => unawaited(_startAi(context, ref)),
                  )
                : null,
          ),
          section(l.idPhotoOfficialTitle, l.idPhotoOfficialBody, 'official'),
          const SliverToBoxAdapter(child: SizedBox(height: BcSpace.xxl)),
        ],
      ),
    );
  }
}

/// 규격 카드: 비율 그대로인 작은 틀 + 이름 + 크기.
class _SpecCard extends StatelessWidget {
  const new({
    super.key,
    required this.title,
    required this.detail,
    required this.aspect,
    required this.onTap,
    this.icon = Icons.person_outline,
  });

  final String title;
  final String detail;
  final double aspect;
  final IconData icon;
  final VoidCallback onTap;

  static const _frame = 64.0;

  static double heightOf(BuildContext context) =>
      _frame + BcSpace.lg * 2 + BcSpace.sm + MediaQuery.textScalerOf(context).scale(44);

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    final t = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      child: BcPressable(
        child: Material(
          color: p.surface,
          borderRadius: BorderRadius.circular(BcRadius.lg),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(BcSpace.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    height: _frame,
                    child: AspectRatio(
                      aspectRatio: aspect,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: p.canvas,
                          border: Border.all(color: p.border),
                          borderRadius: BorderRadius.circular(BcRadius.sm),
                        ),
                        child: Icon(icon, color: p.textSecondary),
                      ),
                    ),
                  ),
                  const SizedBox(height: BcSpace.sm),
                  Flexible(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.titleSmall,
                    ),
                  ),
                  Flexible(
                    child: Text(
                      detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.bodySmall?.copyWith(color: p.textSecondary),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
