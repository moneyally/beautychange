import 'dart:async';

import 'package:beautychange/core/billing/entitlements_notifier.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// PRO 인데 결제 사용자가 우리 서버 사용자로 안 묶여 있으면 묶는다 (ADR 0025·0030).
///
/// 살 때 서버에 못 닿았으면 익명으로 결제된다. 그대로 두면 서버는 누가 샀는지 몰라 구독 크레딧을 못 준다.
/// PRO 가 된 순간(켤 때 포함)과 앱에 돌아올 때 본다. 못 묶으면 다음에 다시.
final proLinkProvider = Provider<void>((ref) {
  final api = ref.watch(aiApiProvider);
  if (api == null) return;
  var busy = false;
  Future<void> link() async {
    if (busy || !ref.mounted || !ref.read(entitlementsProvider).isPro) return;
    busy = true;
    try {
      final billing = ref.read(billingServiceProvider);
      if (await billing.isIdentified()) return;
      await api.ensureDevice(birthYear: ref.read(appSettingsProvider).birthYear);
      await billing.identify(await api.userId());
    } on Object {
      // 오프라인 등.
    } finally {
      busy = false;
    }
  }

  final life = AppLifecycleListener(onShow: () => unawaited(link()));
  ref
    ..onDispose(life.dispose)
    ..listen(entitlementsProvider.select((e) => e.isPro), (_, pro) {
      if (pro) unawaited(link());
    }, fireImmediately: true);
});
