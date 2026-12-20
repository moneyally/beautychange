import 'dart:io' show Platform;

import 'package:url_launcher/url_launcher.dart';

/// 스토어 구독 관리 화면. 해지는 스토어에서만 할 수 있어서 앱은 이 주소로 보낸다.
/// - App Store: https://apps.apple.com/account/subscriptions
/// - Google Play: https://play.google.com/store/account/subscriptions
///   (sku·package 를 붙이면 그 구독으로 바로 간다 — developer.android.com/google/play/billing/subs)
/// RevenueCat 이 준 managementURL 이 있으면 그쪽이 더 정확하다 (BillingService.manageSubscriptions).
Future<bool> openStoreSubscriptions({String? url}) => _open(
  url ??
      (Platform.isIOS
          ? 'https://apps.apple.com/account/subscriptions'
          : 'https://play.google.com/store/account/subscriptions'),
);

/// 앱 안 환불 창을 못 띄울 때 가는 곳.
/// - App Store: reportaproblem.apple.com (구입 내역에서 환불 요청)
/// - Google Play: 주문 내역. 결제 후 48시간 안이면 여기서 바로 요청할 수 있다
///   (support.google.com/googleplay/answer/2479637).
Future<bool> openStoreRefund() => _open(
  Platform.isIOS
      ? 'https://reportaproblem.apple.com'
      : 'https://play.google.com/store/account/orderhistory',
);

Future<bool> _open(String url) async {
  try {
    return await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } on Object {
    return false;
  }
}
