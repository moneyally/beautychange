import 'dart:io' show Platform;

import 'package:url_launcher/url_launcher.dart';

/// 스토어 구독 관리 화면. 해지는 스토어에서만 할 수 있어서 앱은 이 주소로 보낸다.
/// - App Store: https://apps.apple.com/account/subscriptions
/// - Google Play: https://play.google.com/store/account/subscriptions
Future<bool> openStoreSubscriptions() => launchUrl(
  Uri.parse(
    Platform.isIOS
        ? 'https://apps.apple.com/account/subscriptions'
        : 'https://play.google.com/store/account/subscriptions',
  ),
  mode: LaunchMode.externalApplication,
);
