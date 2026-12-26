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
    final billing = ref.watch(billingServiceProvider);
    unawaited(
      billing.current().then((e) {
        // 처음 불러오는 사이에 구매·복원이 끝났으면 그 결과가 더 새롭다.
        if (!_changed) state = e;
      }, onError: (_) {}),
    );
    // 기다리던 결제가 승인되거나 갱신·만료되면 앱을 다시 켜지 않아도 바뀐다.
    final sub = billing.changes.listen((e) => entitlements = e);
    ref.onDispose(sub.cancel);
    return Entitlements.free;
  }

  bool _changed = false;

  Entitlements get entitlements => state;

  /// 구매·복원 직후 스토어가 준 권한으로 바꾼다.
  set entitlements(Entitlements e) {
    _changed = true;
    state = e;
  }

  /// 로그인·로그아웃으로 결제 사용자가 바뀐 뒤 다시 읽는다. 못 읽으면 앞 사람 권한을 남기지 않는다.
  Future<void> reload() async {
    Entitlements e;
    try {
      e = await ref.read(billingServiceProvider).current();
    } on Object {
      e = Entitlements.free;
    }
    if (ref.mounted) entitlements = e;
  }
}

final entitlementsProvider = NotifierProvider<EntitlementsNotifier, Entitlements>(
  EntitlementsNotifier.new,
);

final storeOffersProvider = FutureProvider<List<StoreOffer>>(
  (ref) => ref.watch(billingServiceProvider).offers(),
);
