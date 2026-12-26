import 'package:beautychange/app/bootstrap.dart';
import 'package:beautychange/core/billing/entitlements_notifier.dart';
import 'package:edit_core/edit_core.dart';

/// 가게에 올리기 전에 폰에 바로 깔아 써 보는 앱의 시작점 (`.github/workflows/ios_app.yml`).
/// 결제 가게가 아직 없어서 PRO 도구를 열어 둔다. 출시 앱은 `main.dart` 로만 굽는다.
Future<void> main() => bootstrap(extra: [entitlementsProvider.overrideWith(TryEntitlements.new)]);

class TryEntitlements extends EntitlementsNotifier {
  @override
  Entitlements build() => const Entitlements(isPro: true, lifetime: true);
}
