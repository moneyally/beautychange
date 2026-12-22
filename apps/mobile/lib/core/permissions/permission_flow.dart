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
/// 3. 영구 거부로 보이면 먼저 한 번 요청해 본다 — 설정에서 '매번 묻기'로 바꿨거나 판정이 낡았으면 시스템 창이 뜬다.
///    정말 막혔으면 창 없이 바로 영구 거부가 돌아오고, 그때 설정 이동 안내.
/// 4. 시스템이 창 없이 거절하면(새 폰에 복원된 '다시 묻지 않음' 등) 사전 안내 뒤라도 설정 이동 안내.
///    방금 사용자가 창에서 거부했으면(결과 denied) 설정 안내를 또 띄우지 않는다.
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
    if (after != PermissionState.permanentlyDenied || !context.mounted) return after;
    // 시스템이 창 없이 거절했다 — 사용자는 아무 창도 못 봤으니 설정 안내가 다음 할 일이다.
    return await _settings(context, ref, kind, after);
  }

  if (before == PermissionState.permanentlyDenied) {
    final after = await gateway.request(kind);
    if (after != PermissionState.permanentlyDenied) {
      // 창이 떴다 (설정에서 '매번 묻기' 등). 사용자가 고른 대로.
      analytics.permissionPrompt(kind: evKind, result: _result(after));
      return after;
    }
  }
  if (!context.mounted) return before;
  return await _settings(context, ref, kind, before);
}

/// 설정 이동 안내. 문구가 없는 권한은 안내 없이 그대로 돌려준다.
Future<PermissionState> _settings(
  BuildContext context,
  WidgetRef ref,
  PermissionKind kind,
  PermissionState state,
) async {
  final l = AppLocalizations.of(context);
  final body = permissionDeniedBody(l, kind);
  if (body != null) {
    final open = await showBcSheet(
      context,
      body: body,
      primary: l.commonOpenSettings,
      secondary: l.commonLater,
    );
    if (open ?? false) {
      ref.read(analyticsProvider).settingsRedirect(kind: EvKind.values.byName(kind.name));
      await ref.read(permissionGatewayProvider).openAppSettings();
    }
  }
  return state;
}

EvResult _result(PermissionState s) => switch (s) {
  PermissionState.granted || PermissionState.notRequired => EvResult.granted,
  PermissionState.limited => EvResult.limited,
  PermissionState.denied => EvResult.denied,
  PermissionState.permanentlyDenied || PermissionState.restricted => EvResult.permanentlyDenied,
};
