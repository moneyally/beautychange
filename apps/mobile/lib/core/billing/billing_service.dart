import 'dart:io' show Platform;

import 'package:beautychange/core/billing/products.g.dart';
import 'package:beautychange/core/billing/store_links.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

/// 스토어에서 받은 상품 하나. 가격은 스토어의 현지화 문자열만 쓴다 (설계서 11.4).
@immutable
class StoreOffer {
  const new({
    required this.product,
    required this.priceString,
    this.perMonthString,
    this.trial,
    this.handle,
  });

  final ProductDef product;
  final String priceString;

  /// 스토어가 계산한 월 환산 가격 (연간 상품에서 '월 ○○꼴'). 없으면 null.
  final String? perMonthString;

  /// 이 사용자가 실제로 받는 무료 체험 기간 (ISO 8601, P3D). 체험이 없거나 이미 써서 자격이
  /// 없으면 null. 상품 정의(product.trial)가 아니라 스토어가 이 사용자에게 준 값이다.
  final String? trial;

  /// 구현별 구매 핸들 (RevenueCat Package).
  final Object? handle;
}

sealed class PurchaseOutcome {
  const new();
}

class Purchased extends PurchaseOutcome {
  const new(this.entitlements);
  final Entitlements entitlements;
}

/// 사용자가 스토어 창을 닫았다. 오류 문구를 띄우지 않는다.
class PurchaseCancelled extends PurchaseOutcome {
  const new();
}

class PurchaseFailed extends PurchaseOutcome {
  const new();
}

/// 아직 결제되지 않았고 승인을 기다린다 (가족의 구입 요청, 늦게 끝나는 결제 수단). 실패가 아니다 —
/// 승인되면 [BillingService.changes] 로 온다. 다시 사라고 하면 두 번 산다.
class PurchasePending extends PurchaseOutcome {
  const new();
}

/// 환불 요청 결과.
enum RefundOutcome {
  /// 앱 안 환불 창에서 요청을 보냈다 (iOS). 결과는 스토어가 따로 알려준다.
  requested,

  /// 사용자가 환불 창을 닫았다.
  cancelled,

  /// 스토어 환불 페이지(주문 내역)를 열었다.
  openedStore,

  /// 아무것도 열지 못했다.
  failed,
}

abstract interface class BillingService {
  Future<Entitlements> current();

  /// 스토어가 알려 준 새 권한 (기다리던 결제가 승인됨·갱신·만료·다른 기기에서 삼).
  Stream<Entitlements> get changes;

  Future<List<StoreOffer>> offers();
  Future<PurchaseOutcome> purchase(StoreOffer offer);

  /// 복원한 뒤의 권한. PRO 가 없으면 [Entitlements.free].
  Future<Entitlements> restore();

  /// 스토어의 이 앱 구독 관리 화면을 연다 (해지·결제 수단 변경은 스토어에서만 된다).
  Future<bool> manageSubscriptions();

  /// 환불을 요청한다. iOS 는 앱 안 환불 창, Android 는 스토어 주문 내역.
  Future<RefundOutcome> requestRefund();

  /// 결제 사용자를 우리 서버 사용자 id 로 묶는다 (ADR 0025 — 서버 웹훅이 이 id 로 크레딧을 넣는다).
  /// 못 묶으면 false: 그때는 크레딧을 팔지 않는다 (돈은 나가고 크레딧은 줄 곳을 모르게 되니까).
  Future<bool> identify(String userId);

  /// 결제 사용자가 우리 서버 사용자로 묶여 있는지 (아니면 웹훅이 누가 샀는지 모른다).
  Future<bool> isIdentified();

  /// 로그아웃·계정 삭제 뒤: 결제 사용자 묶음을 푼다 (다음 사람이 이 기기에서 앞 계정으로 사지 않게).
  Future<void> reset();
}

/// 키가 없는 빌드(개발·테스트). 상품이 없고 구매는 실패한다.
class UnavailableBillingService implements BillingService {
  const new();

  @override
  Future<Entitlements> current() async => Entitlements.free;

  @override
  Stream<Entitlements> get changes => const Stream.empty();

  @override
  Future<List<StoreOffer>> offers() async => const [];

  @override
  Future<PurchaseOutcome> purchase(StoreOffer offer) async => const PurchaseFailed();

  @override
  Future<Entitlements> restore() async => Entitlements.free;

  @override
  Future<bool> manageSubscriptions() async => await openStoreSubscriptions();

  @override
  Future<RefundOutcome> requestRefund() async =>
      await openStoreRefund() ? RefundOutcome.openedStore : RefundOutcome.failed;

  @override
  Future<bool> identify(String userId) async => false;

  /// 묶을 것이 없다.
  @override
  Future<bool> isIdentified() async => true;

  @override
  Future<void> reset() async {}
}

/// RevenueCat 연결. API 키는 빌드 때 --dart-define 으로만 넣고 저장소에 두지 않는다.
class RevenueCatBillingService implements BillingService {
  new _();

  static Future<BillingService> create() async {
    const iosKey = String.fromEnvironment('REVENUECAT_IOS_KEY');
    const androidKey = String.fromEnvironment('REVENUECAT_ANDROID_KEY');
    final key = Platform.isIOS ? iosKey : androidKey;
    if (key.isEmpty) return const UnavailableBillingService();
    await Purchases.configure(PurchasesConfiguration(key));
    return RevenueCatBillingService._();
  }

  @override
  Future<Entitlements> current() async => _map(await Purchases.getCustomerInfo());

  @override
  Stream<Entitlements> get changes => Stream.multi((out) {
    void add(CustomerInfo info) => out.add(_map(info));
    Purchases.addCustomerInfoUpdateListener(add);
    out.onCancel = () => Purchases.removeCustomerInfoUpdateListener(add);
  });

  @override
  Future<List<StoreOffer>> offers() async {
    final offering = (await Purchases.getOfferings()).current;
    if (offering == null) return const [];
    final byStoreId = {for (final p in builtInProducts) p.storeId(ios: Platform.isIOS): p};
    final pkgs = [
      for (final pkg in offering.availablePackages)
        if (byStoreId[pkg.storeProduct.identifier] case final def?) (def, pkg),
    ];
    final eligible = Platform.isIOS ? await _iosTrialEligible(pkgs) : const <String>{};
    return [
      for (final (def, pkg) in pkgs)
        StoreOffer(
          product: def,
          priceString: pkg.storeProduct.priceString,
          perMonthString: pkg.storeProduct.pricePerMonthString,
          trial: Platform.isIOS
              ? (eligible.contains(pkg.storeProduct.identifier)
                    ? _iosFreeTrial(pkg.storeProduct)
                    : null)
              : pkg.storeProduct.defaultOption?.freePhase?.billingPeriod?.iso8601,
          handle: pkg,
        ),
    ];
  }

  /// iOS 는 체험 자격을 따로 물어야 한다. 모르면(unknown) 체험을 약속하지 않는다.
  /// Android 는 Google Play 가 자격 있는 사람에게만 무료 기간이 든 옵션을 준다
  /// (RevenueCat 문서: checkTrialOrIntroductoryPriceEligibility 는 iOS 전용).
  static Future<Set<String>> _iosTrialEligible(List<(ProductDef, Package)> pkgs) async {
    final ids = [
      for (final (_, pkg) in pkgs)
        if (_iosFreeTrial(pkg.storeProduct) != null) pkg.storeProduct.identifier,
    ];
    if (ids.isEmpty) return const {};
    try {
      final r = await Purchases.checkTrialOrIntroductoryPriceEligibility(ids);
      return {
        for (final MapEntry(:key, :value) in r.entries)
          if (value.status == IntroEligibilityStatus.introEligibilityStatusEligible) key,
      };
    } on PlatformException {
      return const {};
    }
  }

  /// iOS 첫 가격이 0원이면 무료 체험. 일·주 단위만 기간으로 옮긴다 (페이월이 종료일을 계산한다).
  static String? _iosFreeTrial(StoreProduct p) {
    final intro = p.introductoryPrice;
    if (intro == null || intro.price != 0) return null;
    final n = intro.periodNumberOfUnits * intro.cycles;
    return switch (intro.periodUnit) {
      PeriodUnit.day => 'P${n}D',
      PeriodUnit.week => 'P${n}W',
      _ => null,
    };
  }

  @override
  Future<PurchaseOutcome> purchase(StoreOffer offer) async {
    final pkg = offer.handle;
    if (pkg is! Package) return const PurchaseFailed();
    try {
      final r = await Purchases.purchase(PurchaseParams.package(pkg));
      return Purchased(_map(r.customerInfo));
    } on PlatformException catch (e) {
      return purchaseError(e);
    }
  }

  /// 결제 창 오류 → 결과. 승인 대기([PurchasesErrorCode.paymentPendingError])는 실패가 아니다.
  @visibleForTesting
  static PurchaseOutcome purchaseError(PlatformException e) =>
      switch (PurchasesErrorHelper.getErrorCode(e)) {
        PurchasesErrorCode.purchaseCancelledError => const PurchaseCancelled(),
        PurchasesErrorCode.paymentPendingError => const PurchasePending(),
        _ => const PurchaseFailed(),
      };

  @override
  Future<Entitlements> restore() async => _map(await Purchases.restorePurchases());

  /// RevenueCat 이 주는 managementURL 은 이 앱·이 구독으로 바로 가는 주소다
  /// (Android 는 sku·package 가 붙은 Play 구독 화면).
  @override
  Future<bool> manageSubscriptions() async {
    String? url;
    try {
      url = (await Purchases.getCustomerInfo()).managementURL;
    } on PlatformException {
      url = null;
    }
    return await openStoreSubscriptions(url: url);
  }

  /// iOS 15+ 는 StoreKit 환불 창을 앱 안에 띄운다 (Transaction.beginRefundRequest).
  /// 못 띄우면(이전 OS·오류) 스토어 환불 페이지로 보낸다. Android 는 앱 안 환불 API 가 없다.
  @override
  Future<RefundOutcome> requestRefund() async {
    if (Platform.isIOS) {
      try {
        final status = await Purchases.beginRefundRequestForActiveEntitlement();
        switch (status) {
          case RefundRequestStatus.success:
            return RefundOutcome.requested;
          case RefundRequestStatus.userCancelled:
            return RefundOutcome.cancelled;
          case RefundRequestStatus.error:
            break;
        }
      } on Object {
        // 활성 권한 없음·iOS 15 미만 → 아래 스토어 페이지로.
      }
    }
    return await openStoreRefund() ? RefundOutcome.openedStore : RefundOutcome.failed;
  }

  /// RevenueCat 문서(purchases_flutter 12.5 `Purchases.logIn`): 익명 사용자를 이 id 로 바꾸고
  /// 그동안 산 것을 옮긴다. 같은 id 로 다시 불러도 된다.
  @override
  Future<bool> identify(String userId) async {
    try {
      await Purchases.logIn(userId);
      return true;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<bool> isIdentified() async {
    try {
      return !await Purchases.isAnonymous;
    } on PlatformException {
      return true; // 모르면 건드리지 않는다. 다음에 다시 본다.
    }
  }

  /// `Purchases.logOut` 은 익명 사용자일 때 오류를 던진다 (purchases_flutter 12.5 문서) → 먼저 확인.
  @override
  Future<void> reset() async {
    try {
      if (!await Purchases.isAnonymous) await Purchases.logOut();
    } on PlatformException {
      // 스토어에 못 닿아도 로그아웃은 계속한다. 다음 구매 전에 identify 가 다시 묶는다.
    }
  }

  static Entitlements _map(CustomerInfo info) {
    final pro = info.entitlements.active[entitlementPro];
    return Entitlements(isPro: pro != null, lifetime: pro != null && pro.expirationDate == null);
  }
}
