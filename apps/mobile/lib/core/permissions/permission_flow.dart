import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/permissions/permission_copy.g.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/widgets/bc_sheet.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// 권한이 필요한 순간에 부른다 (설계서 16.1).
///
/// 1. 이미 쓸 수 있으면 바로 돌려준다.
/// 2. 물어볼 수 있으면 사전 안내 시트('나중에' 포함) → 시스템 창.
/// 3. 영구 거부면 설정 이동 안내. 방금 시스템 창에서 거부한 직후에는 띄우지 않는다.
Future<PermissionState> ensurePermission(
  BuildContext context,
  WidgetRef ref,
  PermissionKind kind,
) async {
  final gateway = ref.read(permissionGatewayProvider);
  final analytics = ref.read(analyticsProvider);
  final evKind = EvKind.values.byName(kind.name);
  final l = AppLocalizations.of(context);

  final before = await gateway.status(kind);
  if (before.usable) return before;

  if (before == PermissionState.denied) {
    final copy = permissionRationale(l, kind);
    if (copy != null) {
      if (!context.mounted) return before;
      final go = await showBcSheet(
        context,
        title: copy.title,
        body: copy.body,
        primary: copy.allow,
        secondary: l.commonLater,
      );
      if (go != true) {
        analytics.permissionPrompt(kind: evKind, result: EvResult.later);
        return before;
      }
    }
    final after = await gateway.request(kind);
    analytics.permissionPrompt(kind: evKind, result: _result(after));
    return after;
  }

  final body = permissionDeniedBody(l, kind);
  if (body != null && context.mounted) {
    final open = await showBcSheet(
      context,
      body: body,
      primary: l.commonOpenSettings,
      secondary: l.commonLater,
    );
    if (open ?? false) {
      analytics.settingsRedirect(kind: evKind);
      await gateway.openAppSettings();
    }
  }
  return before;
}

EvResult _result(PermissionState s) => switch (s) {
  PermissionState.granted || PermissionState.notRequired => EvResult.granted,
  PermissionState.limited => EvResult.limited,
  PermissionState.denied => EvResult.denied,
  PermissionState.permanentlyDenied || PermissionState.restricted => EvResult.permanentlyDenied,
};
