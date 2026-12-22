import 'dart:async';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/account/account_service.dart';
import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/billing/billing_service.dart';
import 'package:beautychange/core/billing/entitlements_notifier.dart';
import 'package:beautychange/core/config/app_links.g.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/storage/temp_files.dart';
import 'package:beautychange/core/widgets/bc_sheet.dart';
import 'package:beautychange/core/widgets/choice_sheet.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:beautychange/features/my/login_sheet.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// 나 탭 (docs/design/TABS_SPEC.html '나'): 이용권 카드 → 작업·설정 → 도움말·임시 파일·언어·신고 내역·약관.
///
/// 맨 위는 계정 줄 (ADR 0026): 로그인 전 = [로그인] 시트, 로그인 뒤 = 계정 화면. 서버가 없거나 이 기기에서 쓸 로그인 방식이
/// 없으면 줄째 숨긴다. 아직 없는 것도 줄째 숨긴다: 친구에게 알리기(스토어 주소·글 공유 뒤),
/// 주소가 비어 있는 도움말·약관, AI 서버가 없는 빌드의 신고 내역.
class MyPage extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final e = ref.watch(entitlementsProvider);
    final ai = ref.watch(aiApiProvider) != null;
    final language = ref.watch(appSettingsProvider.select((s) => s.language));
    final temp = ref.watch(tempFilesSizeProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l.myTitle)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: BcSpace.xxl),
        children: [
          const _RemeasureOnReturn(),
          const _AccountRow(),
          const _PassCard(),
          // 산 게 있을 때만. 해지·환불은 스토어가 하지만 찾아가는 길은 앱이 바로 열어 준다.
          if (e.isPro)
            ListTile(
              key: const ValueKey('my.refund'),
              leading: const Icon(Icons.receipt_long_outlined),
              title: Text(l.myRefund),
              onTap: () => unawaited(_refund(context, ref)),
            ),
          ListTile(
            key: const ValueKey('my.works'),
            leading: const Icon(Icons.photo_library_outlined),
            title: Text(l.myWorks),
            subtitle: ai ? Text(l.myWorksSubtitle) : null,
            onTap: () => context.push(Routes.projects),
          ),
          ListTile(
            key: const ValueKey('my.settings'),
            leading: const Icon(Icons.tune),
            title: Text(l.mySettings),
            subtitle: Text(l.mySettingsSubtitle),
            onTap: () => context.push(Routes.settings),
          ),
          const _Gap(),
          if (AppLinks.support.isNotEmpty)
            ListTile(
              key: const ValueKey('my.help'),
              leading: const Icon(Icons.help_outline),
              title: Text(l.myHelp),
              onTap: () => unawaited(_open(AppLinks.support)),
            ),
          ListTile(
            key: const ValueKey('my.temp'),
            leading: const Icon(Icons.cleaning_services_outlined),
            title: Text(l.myTempFiles),
            subtitle: switch (temp) {
              AsyncData(:final value) => Text(
                value == 0 ? l.myTempFilesNone : l.myTempFilesSize(formatBytes(value)),
              ),
              _ => null,
            },
            // 지울 게 없으면 눌러도 할 일이 없다 → 흐리게 (빈 탭 금지).
            enabled: (temp.value ?? 0) > 0,
            onTap: () => unawaited(_clearTemp(context, ref)),
          ),
          ListTile(
            key: const ValueKey('my.language'),
            leading: const Icon(Icons.language),
            title: Text(l.myLanguage),
            subtitle: Text(languageLabel(l, language)),
            onTap: () => unawaited(_pickLanguage(context, ref, language)),
          ),
          if (ai)
            ListTile(
              key: const ValueKey('my.reports'),
              leading: const Icon(Icons.flag_outlined),
              title: Text(l.myReports),
              onTap: () => context.push(Routes.aiReports),
            ),
          if (AppLinks.terms.isNotEmpty)
            ListTile(
              key: const ValueKey('my.terms'),
              leading: const Icon(Icons.description_outlined),
              title: Text(l.paywallTerms),
              onTap: () => unawaited(_open(AppLinks.terms)),
            ),
          if (AppLinks.privacy.isNotEmpty)
            ListTile(
              key: const ValueKey('my.privacy'),
              leading: const Icon(Icons.privacy_tip_outlined),
              title: Text(l.paywallPrivacy),
              onTap: () => unawaited(_open(AppLinks.privacy)),
            ),
        ],
      ),
    );
  }

  static Future<void> _open(String url) =>
      launchUrl(Uri.parse(url), mode: LaunchMode.inAppBrowserView);

  Future<void> _clearTemp(BuildContext context, WidgetRef ref) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showBcSheet(
      context,
      title: l.tempFilesSheetTitle,
      body: l.tempFilesSheetBody,
      primary: l.tempFilesClearButton,
      secondary: l.commonCancel,
      destructive: true,
    );
    if (ok != true) return;
    await ref.read(tempFilesProvider).clear();
    ref.invalidate(tempFilesSizeProvider);
    messenger.showSnackBar(SnackBar(content: Text(l.tempFilesClearedToast)));
  }

  Future<void> _pickLanguage(BuildContext context, WidgetRef ref, String current) async {
    final l = AppLocalizations.of(context);
    final picked = await showChoiceSheet<String>(
      context,
      title: l.myLanguage,
      current: current,
      keyPrefix: 'language',
      options: [for (final code in appLanguages) (code, languageLabel(l, code))],
    );
    if (picked == null || picked == current) return;
    ref.read(appSettingsProvider.notifier).update((s) => s.copyWith(language: picked));
  }

  Future<void> _refund(BuildContext context, WidgetRef ref) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showBcSheet(
      context,
      title: l.refundSheetTitle,
      body: Theme.of(context).platform == TargetPlatform.iOS
          ? l.refundBodyIos
          : l.refundBodyAndroid,
      primary: l.refundRequestButton,
      secondary: l.commonClose,
    );
    if (ok != true) return;
    final out = await ref.read(billingServiceProvider).requestRefund();
    final msg = switch (out) {
      RefundOutcome.requested => l.refundSentToast,
      RefundOutcome.failed => l.refundFailedToast,
      RefundOutcome.cancelled || RefundOutcome.openedStore => null,
    };
    if (msg != null) messenger.showSnackBar(SnackBar(content: Text(msg)));
  }
}

/// 고를 수 있는 앱 언어. 빈 값 = 기기 설정. ARB 가 있는 언어만 넣는다.
const appLanguages = ['', 'ko', 'en'];

/// 언어 이름은 그 언어로 쓴다 (어느 언어로 바꿔도 자기 언어를 찾을 수 있게).
String languageLabel(AppLocalizations l, String code) => switch (code) {
  'ko' => l.languageNameKo,
  'en' => l.languageNameEn,
  _ => l.commonFollowDevice,
};

/// 파일 크기 글자 (1024 단위). 1KB 미만도 1KB 로 올려 '0' 은 '지울 것 없음'에만 보이게 한다.
String formatBytes(int bytes) {
  const kb = 1024;
  const mb = kb * 1024;
  const gb = mb * 1024;
  if (bytes <= 0) return '0KB';
  if (bytes < mb) return '${(bytes / kb).ceil()}KB';
  if (bytes < gb) return '${(bytes / mb).toStringAsFixed(1)}MB';
  return '${(bytes / gb).toStringAsFixed(1)}GB';
}

/// 이용권 카드. 무료 = PRO 소개 + [둘러보기], PRO = 이용 중 + [구독 관리], 평생 = 이용 중만.
/// AI 서버가 있는 빌드는 남은 크레딧도 보인다. 다음 결제일은 스토어가 알려 줄 때 넣는다(지금은 모름 → 안 보임).
class _PassCard extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final c = BcTheme.of(context);
    final text = Theme.of(context).textTheme;
    final e = ref.watch(entitlementsProvider);
    final credits = ref.watch(aiApiProvider) == null ? null : ref.watch(aiCreditsProvider).value;
    final body = e.lifetime
        ? l.myPassLifetime
        : e.isPro
        ? l.myPassActive
        : l.myPassFreeBody;
    final action = e.lifetime
        ? null
        : e.isPro
        ? () => unawaited(ref.read(billingServiceProvider).manageSubscriptions())
        : () => unawaited(context.push(Routes.paywallFor(EvTrigger.settings)));
    final onCard = c.onAccent;
    return Padding(
      padding: const EdgeInsets.fromLTRB(BcSpace.lg, BcSpace.sm, BcSpace.lg, BcSpace.lg),
      child: Material(
        key: const ValueKey('my.pass'),
        borderRadius: BorderRadius.circular(BcRadius.lg),
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              // 장미빛 하나에서 밝은 쪽으로 (토큰 색만 섞는다).
              colors: [c.accent, Color.lerp(c.accent, c.onAccent, 0.3)!],
            ),
          ),
          child: InkWell(
            onTap: action,
            child: Padding(
              padding: const EdgeInsets.all(BcSpace.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 한 줄에 들어가면 제목 왼쪽·버튼 오른쪽, 큰 글씨라 안 들어가면 버튼이 다음 줄로 (넘침 없음).
                  SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: BcSpace.sm,
                      runSpacing: BcSpace.xs,
                      children: [
                        Text(l.myPassTitle, style: text.titleMedium?.copyWith(color: onCard)),
                        if (action != null)
                          FilledButton(
                            key: const ValueKey('my.pass.button'),
                            style: FilledButton.styleFrom(
                              backgroundColor: c.textPrimary,
                              foregroundColor: c.canvas,
                            ),
                            onPressed: action,
                            child: Text(e.isPro ? l.myPassManageButton : l.myPassBrowseButton),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: BcSpace.xs),
                  Text(body, style: text.bodyMedium?.copyWith(color: onCard)),
                  if (credits != null) ...[
                    const SizedBox(height: BcSpace.xs),
                    Text(
                      l.myPassCredits(credits),
                      key: const ValueKey('my.pass.credits'),
                      style: text.labelMedium?.copyWith(color: onCard),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 계정 줄. 둥근 얼굴 칸 + 로그인 상태 (참고 앱 '프로필 머리', 이름·사진은 받지 않아 기본 얼굴만).
/// 로그인 전 = '로그인' → 시트, 로그인 뒤 = '카카오/Apple/Google/이메일 계정' → 계정 화면. 바뀔 때 겹쳐 바뀐다.
/// 서버가 있으면 늘 보인다 (회사 로그인이 하나도 없어도 이메일로 가입할 수 있다, ADR 0027).
class _AccountRow extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    if (ref.watch(aiApiProvider) == null) return const SizedBox.shrink();
    final account = ref.watch(accountProvider);
    final c = BcTheme.of(context);
    final row = ListTile(
      key: ValueKey(account.signedIn ? 'my.account' : 'my.login'),
      contentPadding: const EdgeInsets.symmetric(horizontal: BcSpace.lg, vertical: BcSpace.xs),
      leading: CircleAvatar(
        backgroundColor: c.surface,
        foregroundColor: c.textSecondary,
        child: const Icon(Icons.person_outline),
      ),
      title: Text(switch (account.provider) {
        LoginProvider.apple => l.myAccountApple,
        LoginProvider.google => l.myAccountGoogle,
        LoginProvider.kakao => l.myAccountKakao,
        LoginProvider.email => l.myAccountEmail,
        null => l.myLoginTitle,
      }),
      subtitle: Text(account.signedIn ? l.myAccountSignedIn : l.myLoginBody),
      trailing: const Icon(Icons.chevron_right),
      onTap: account.busy
          ? null
          : account.signedIn
          ? () => context.push(Routes.account)
          : () => unawaited(showLoginSheet(context)),
    );
    // 로그인·로그아웃하면 줄이 툭 바뀌지 않고 겹쳐 바뀐다 (높이도 같이 맞춤).
    return AnimatedSwitcher(
      duration: BcMotion.baseValue,
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, anim) => FadeTransition(
        opacity: anim,
        child: SizeTransition(sizeFactor: anim, alignment: Alignment.topCenter, child: child),
      ),
      child: row,
    );
  }
}

class _Gap extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(vertical: BcSpace.sm),
    child: Divider(height: 1, indent: BcSpace.lg, endIndent: BcSpace.lg),
  );
}

/// 탭은 한 번 열리면 살아 있어서, 다른 탭에서 사진을 만든 뒤 돌아오면 임시 파일 크기가 옛 숫자로 남는다.
/// 이 탭이 다시 보이는 순간(TickerMode 가 켜짐) 크기를 다시 잰다. 화면에는 아무것도 그리지 않는다.
class _RemeasureOnReturn extends ConsumerStatefulWidget {
  const new();

  @override
  ConsumerState<_RemeasureOnReturn> createState() => _RemeasureOnReturnState();
}

class _RemeasureOnReturnState extends ConsumerState<_RemeasureOnReturn> {
  bool? _shown;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final shown = TickerMode.valuesOf(context).enabled;
    if (_shown == false && shown) {
      // 빌드 중에 상태를 바꾸지 않게 다음 프레임에.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.invalidate(tempFilesSizeProvider);
      });
    }
    _shown = shown;
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
