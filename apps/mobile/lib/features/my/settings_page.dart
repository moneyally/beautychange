import 'dart:async';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/permissions/permission_copy.g.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/widgets/bc_top_bar.dart';
import 'package:beautychange/core/widgets/choice_sheet.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_memory.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// 설정 화면 (설계서 14장). 모든 값은 AppSettings 하나에 저장한다.
class SettingsPage extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final s = ref.watch(appSettingsProvider);
    final n = ref.read(appSettingsProvider.notifier);
    return Scaffold(
      appBar: BcTopBar(title: l.mySettings),
      body: ListView(
        children: [
          _Section(l.settingsSectionDisplay),
          ListTile(
            key: const ValueKey('settings.theme'),
            title: Text(l.settingsTheme),
            subtitle: Text(themeModeLabel(l, s.themeMode)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => unawaited(_pickTheme(context, ref, s.themeMode)),
          ),
          _Section(l.settingsSectionCamera),
          SwitchListTile(
            key: const ValueKey('settings.quiet'),
            title: Text(l.settingsQuietCapture),
            subtitle: Text(s.quietCapture ? l.settingsQuietCaptureBody : l.cameraHighQualityHint),
            value: s.quietCapture,
            onChanged: (v) => n.update((x) => x.copyWith(quietCapture: v)),
          ),
          SwitchListTile(
            title: Text(l.settingsMirrorFront),
            subtitle: Text(l.settingsMirrorFrontBody),
            value: s.mirrorFront,
            onChanged: (v) => n.update((x) => x.copyWith(mirrorFront: v)),
          ),
          _Section(l.settingsSectionSave),
          SwitchListTile(
            title: Text(l.settingsSaveOriginal),
            subtitle: Text(l.settingsSaveOriginalBody),
            value: s.saveOriginal,
            onChanged: (v) => n.update((x) => x.copyWith(saveOriginal: v)),
          ),
          SwitchListTile(
            title: Text(l.settingsRetouchedLabel),
            subtitle: Text(l.settingsRetouchedLabelBody),
            value: s.retouchedLabel,
            onChanged: (v) => n.update((x) => x.copyWith(retouchedLabel: v)),
          ),
          SwitchListTile(
            title: Text(l.settingsKeepLocation),
            subtitle: Text(l.settingsKeepLocationBody),
            value: s.keepLocation,
            onChanged: (v) => n.update((x) => x.copyWith(keepLocation: v)),
          ),
          _Section(l.settingsSectionPrivacy),
          ListTile(
            title: Text(l.privacyPermissions),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => unawaited(_showPermissions(context, ref)),
          ),
          // 동의한 뒤에만 보인다. 켜는 것은 AI 기능을 처음 쓸 때 설명과 함께 묻는다 (AI 정책 제1조).
          if (ref.watch(aiApiProvider) != null &&
              (ref.watch(aiConsentProvider) || ref.watch(aiWordsConsentProvider)))
            SwitchListTile(
              key: const ValueKey('settings.aiConsent'),
              title: Text(l.settingsAiConsent),
              subtitle: Text(l.settingsAiConsentBody),
              value: true,
              // 사진이든 적은 말이든 한 번에 거둔다.
              onChanged: (_) {
                for (final p in [aiConsentProvider, aiWordsConsentProvider]) {
                  unawaited(ref.read(p.notifier).set(on: false));
                }
              },
            ),
          if (ref.watch(aiApiProvider) != null)
            ListTile(
              key: const ValueKey('settings.aiMemory'),
              title: Text(l.settingsAiMemory),
              subtitle: Text(
                ref.watch(aiMemoryProvider).on ? l.settingsAiMemoryOn : l.settingsAiMemoryOff,
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => unawaited(context.push(Routes.aiMemory)),
            ),
          _Section(l.settingsSectionAbout),
          const _VersionTile(),
          ListTile(
            title: Text(l.settingsLicenses),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showLicensePage(context: context, applicationName: l.appName),
          ),
        ],
      ),
    );
  }

  Future<void> _pickTheme(BuildContext context, WidgetRef ref, AppThemeMode current) async {
    final l = AppLocalizations.of(context);
    final picked = await showChoiceSheet<AppThemeMode>(
      context,
      title: l.settingsTheme,
      current: current,
      keyPrefix: 'theme',
      options: [for (final m in AppThemeMode.values) (m, themeModeLabel(l, m))],
    );
    if (picked == null || picked == current) return;
    ref.read(appSettingsProvider.notifier).update((s) => s.copyWith(themeMode: picked));
  }

  /// 앱이 쓰는 권한과 지금 상태. 누르면 시스템 설정을 연다 (여기서 다시 묻지 않는다).
  Future<void> _showPermissions(BuildContext context, WidgetRef ref) async {
    final gateway = ref.read(permissionGatewayProvider);
    final kinds = [
      for (final k in PermissionKind.values)
        if (k.enabled) k,
    ];
    final states = {for (final k in kinds) k: await gateway.status(k)};
    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      // 떠 있는 탭 알약 위로 (ADR 0074).
      useRootNavigator: true,
      context: context,
      useSafeArea: true,
      builder: (context) {
        final l = AppLocalizations.of(context);
        return ListView(
          shrinkWrap: true,
          children: [
            for (final k in kinds)
              if (states[k] != PermissionState.notRequired)
                ListTile(
                  title: Text(permissionKindLabel(l, k)),
                  trailing: Text(_stateLabel(l, states[k]!)),
                ),
            Padding(
              padding: const EdgeInsets.all(BcSpace.lg),
              child: FilledButton(
                onPressed: () => unawaited(gateway.openAppSettings()),
                child: Text(l.commonOpenSettings),
              ),
            ),
          ],
        );
      },
    );
  }

  static String _stateLabel(AppLocalizations l, PermissionState s) => switch (s) {
    PermissionState.granted => l.permStateGranted,
    PermissionState.limited => l.permStateLimited,
    PermissionState.denied || PermissionState.permanentlyDenied => l.permStateDenied,
    PermissionState.restricted => l.permStateRestricted,
    PermissionState.notRequired => l.permStateNotRequired,
  };
}

class _Section extends StatelessWidget {
  const new(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(BcSpace.xl, BcSpace.xxl, BcSpace.xl, BcSpace.xs),
    child: Text(title, style: Theme.of(context).textTheme.labelMedium),
  );
}

class _VersionTile extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return FutureBuilder<PackageInfo>(
      future: PackageInfo.fromPlatform(),
      builder: (context, snap) {
        final info = snap.data;
        return ListTile(
          title: Text(
            l.settingsVersion(info == null ? '' : '${info.version} (${info.buildNumber})'),
          ),
        );
      },
    );
  }
}

/// 화면 밝기 이름.
String themeModeLabel(AppLocalizations l, AppThemeMode m) => switch (m) {
  AppThemeMode.system => l.commonFollowDevice,
  AppThemeMode.light => l.themeLight,
  AppThemeMode.dark => l.themeDark,
};
