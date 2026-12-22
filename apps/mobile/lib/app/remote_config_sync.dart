import 'package:beautychange/core/config/remote_config_store.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 앱을 켜면 한 번 서버 원격 설정을 받아 기기에 저장한다 (설계서 11.3). 적용은 다음 실행부터 —
/// [remoteConfigProvider] 는 켤 때 읽은 값을 계속 쓴다. 서버 주소가 없는 빌드는 아무것도 안 한다.
/// 받지 못하면(오프라인 등) 저장해 둔 값·기본값을 그대로 쓴다.
final remoteConfigSyncProvider = FutureProvider<void>((ref) async {
  final api = ref.watch(aiApiProvider);
  if (api == null) return;
  try {
    final values = await api.remoteConfig();
    await RemoteConfigStore(ref.read(sharedPreferencesProvider)).save(values);
  } on Exception {
    // 네트워크·서버 오류: 다음 실행 때 다시 받는다.
  }
});
