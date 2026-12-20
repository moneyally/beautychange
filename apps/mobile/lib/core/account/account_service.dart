import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 로그인 계정 (설계서 13장). 서버가 붙기 전에는 [SignedOutAccountService] 로,
/// 계정이 필요한 화면(프리셋 동기화·계정 삭제)은 로그인했을 때만 보인다.
abstract interface class AccountService {
  bool get signedIn;

  /// 서버 계정과 서버에 있는 데이터를 지운다. 기기 데이터는 호출한 쪽이 지운다.
  Future<void> deleteAccount();
}

class SignedOutAccountService implements AccountService {
  const new();

  @override
  bool get signedIn => false;

  @override
  Future<void> deleteAccount() async {}
}

final accountServiceProvider = Provider<AccountService>((ref) => const SignedOutAccountService());
