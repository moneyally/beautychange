import 'dart:convert';

import 'package:beautychange/core/config/remote_config.g.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 원격 설정을 기기에 둔다 (설계서 11.3). 서버에서 받은 값은 여기 저장만 하고 앱은 **켤 때 한 번** 읽는다 —
/// 쓰는 도중 결제 화면 모양·스와이프 감도가 바뀌지 않게 (다음 실행부터 적용).
class RemoteConfigStore {
  const new(this._prefs);

  static const prefsKey = 'remote_config.v1';

  final SharedPreferences _prefs;

  /// 저장해 둔 값. 없거나 깨졌으면 빈 값 (= 생성 기본값).
  Map<String, Object?> load() {
    final raw = _prefs.getString(prefsKey);
    if (raw == null) return const {};
    try {
      final v = jsonDecode(raw);
      if (v is Map<String, Object?>) return keepKnown(v);
    } on FormatException {
      // 깨진 값은 기본값으로.
    }
    return const {};
  }

  /// 서버가 준 값으로 통째로 바꾼다 (서버에서 지운 키는 기본값으로 돌아가게).
  Future<void> save(Map<String, Object?> values) =>
      _prefs.setString(prefsKey, jsonEncode(keepKnown(values)));

  /// ssot/remote_config.yaml 에 있는 키만. 형식 검사는 [RemoteConfigValues] 가 한다 (틀리면 기본값).
  static Map<String, Object?> keepKnown(Map<String, Object?> v) => {
    for (final e in v.entries)
      if (remoteConfigDefaults.containsKey(e.key)) e.key: e.value,
  };
}
