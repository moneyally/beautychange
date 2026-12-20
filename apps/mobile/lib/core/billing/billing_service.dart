import 'dart:io' show Platform;

import 'package:beautychange/core/billing/products.g.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

/// 스토어에서 받은 상품 하나. 가격은 스토어의 현지화 문자열만 쓴다 (설계서 11.4).
@immutable
class StoreOffer {
  const new({required this.product, required this.priceString, this.handle});

  final ProductDef product;
  final String priceString;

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

abstract interface class BillingService {
  Future<Entitlements> current();
  Future<List<StoreOffer>> offers();
  Future<PurchaseOutcome> purchase(StoreOffer offer);

  /// 복원한 뒤의 권한. PRO 가 없으면 [Entitlements.free].
  Future<Entitlements> restore();
}

/// 키가 없는 빌드(개발·테스트). 상품이 없고 구매는 실패한다.
class UnavailableBillingService implements BillingService {
  const new();

  @override
  Future<Entitlements> current() async => Entitlements.free;

  @override
  Future<List<StoreOffer>> offers() async => const [];

  @override
  Future<PurchaseOutcome> purchase(StoreOffer offer) async => const PurchaseFailed();

  @override
  Future<Entitlements> restore() async => Entitlements.free;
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
  Future<List<StoreOffer>> offers() async {
    final offering = (await Purchases.getOfferings()).current;
    if (offering == null) return const [];
    final byStoreId = {for (final p in builtInProducts) p.storeId(ios: Platform.isIOS): p};
    return [
      for (final pkg in offering.availablePackages)
        if (byStoreId[pkg.storeProduct.identifier] case final def?)
          StoreOffer(product: def, priceString: pkg.storeProduct.priceString, handle: pkg),
    ];
  }

  @override
  Future<PurchaseOutcome> purchase(StoreOffer offer) async {
    final pkg = offer.handle;
    if (pkg is! Package) return const PurchaseFailed();
    try {
      final r = await Purchases.purchase(PurchaseParams.package(pkg));
      return Purchased(_map(r.customerInfo));
    } on PlatformException catch (e) {
      return PurchasesErrorHelper.getErrorCode(e) == PurchasesErrorCode.purchaseCancelledError
          ? const PurchaseCancelled()
          : const PurchaseFailed();
    }
  }

  @override
  Future<Entitlements> restore() async => _map(await Purchases.restorePurchases());

  static Entitlements _map(CustomerInfo info) {
    final pro = info.entitlements.active[entitlementPro];
    return Entitlements(isPro: pro != null, lifetime: pro != null && pro.expirationDate == null);
  }
}
