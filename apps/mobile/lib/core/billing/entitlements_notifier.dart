import 'dart:async';

import 'package:beautychange/core/billing/billing_service.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final billingServiceProvider = Provider<BillingService>((ref) => const UnavailableBillingService());

/// 지금 사용자의 이용 권한. 불러오기 전에는 무료로 본다 (PRO 기능이 잠깐 열리는 일이 없게).
class EntitlementsNotifier extends Notifier<Entitlements> {
  @override
  Entitlements build() {
    _changed = false;
    unawaited(
      ref.watch(billingServiceProvider).current().then((e) {
        // 처음 불러오는 사이에 구매·복원이 끝났으면 그 결과가 더 새롭다.
        if (!_changed) state = e;
      }, onError: (_) {}),
    );
    return Entitlements.free;
  }

  bool _changed = false;

  Entitlements get entitlements => state;

  /// 구매·복원 직후 스토어가 준 권한으로 바꾼다.
  set entitlements(Entitlements e) {
    _changed = true;
    state = e;
  }
}

final entitlementsProvider = NotifierProvider<EntitlementsNotifier, Entitlements>(
  EntitlementsNotifier.new,
);

final storeOffersProvider = FutureProvider<List<StoreOffer>>(
  (ref) => ref.watch(billingServiceProvider).offers(),
);
