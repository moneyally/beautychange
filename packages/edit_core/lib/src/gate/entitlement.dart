import 'package:meta/meta.dart';

/// 사용자의 이용 권한 스냅샷. 원본은 결제 SDK(RevenueCat) + 서버 크레딧 잔액.
@immutable
class Entitlements {
  const new({this.isPro = false, this.credits = 0, this.lifetime = false});

  static const free = Entitlements();

  final bool isPro;

  /// 남은 AI 크레딧 (포함 + 구매).
  final int credits;
  final bool lifetime;

  Entitlements copyWith({bool? isPro, int? credits, bool? lifetime}) => Entitlements(
    isPro: isPro ?? this.isPro,
    credits: credits ?? this.credits,
    lifetime: lifetime ?? this.lifetime,
  );
}
