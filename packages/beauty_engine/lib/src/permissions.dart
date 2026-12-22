import 'package:beauty_engine/src/engine_error.dart';
import 'package:beauty_engine/src/gen/engine_api.g.dart';
import 'package:edit_core/edit_core.dart';

/// 권한 상태 (설계서 16.1).
enum PermissionState {
  granted,

  /// iOS 사진 '선택한 사진만', Android 14+ 일부 사진 접근.
  limited,

  /// 물어볼 수 있다. 사전 안내 → 시스템 창.
  denied,

  /// 시스템 창이 다시 뜨지 않는다. 설정 이동 안내.
  permanentlyDenied,
  restricted,

  /// 이 OS 버전에서는 권한이 필요 없다.
  notRequired;

  bool get usable => this == granted || this == limited || this == notRequired;
}

abstract interface class PermissionGateway {
  Future<PermissionState> status(PermissionKind kind);

  /// 시스템 창을 띄운다. [PermissionState.permanentlyDenied] 는 시스템이 창 없이 거절했을 때만이고,
  /// 사용자가 창에서 방금 거부했으면 [PermissionState.denied] 다 (engine_api.dart 약속). 영구 거부로 보여도 불러도 된다.
  Future<PermissionState> request(PermissionKind kind);
  Future<bool> openAppSettings();
}

class PigeonPermissionGateway implements PermissionGateway {
  new([PermissionHostApi? api]) : _api = api ?? PermissionHostApi();

  final PermissionHostApi _api;

  @override
  Future<PermissionState> status(PermissionKind kind) =>
      guardEngine(() async => _state(await _api.status(_kind(kind))));

  @override
  Future<PermissionState> request(PermissionKind kind) =>
      guardEngine(() async => _state(await _api.request(_kind(kind))));

  @override
  Future<bool> openAppSettings() => guardEngine(_api.openAppSettings);

  static PermissionKindMsg _kind(PermissionKind k) => PermissionKindMsg.values.byName(k.name);

  static PermissionState _state(PermissionStateMsg s) => switch (s) {
    PermissionStateMsg.granted => PermissionState.granted,
    PermissionStateMsg.limited => PermissionState.limited,
    PermissionStateMsg.denied => PermissionState.denied,
    PermissionStateMsg.permanentlyDenied => PermissionState.permanentlyDenied,
    PermissionStateMsg.restricted => PermissionState.restricted,
    PermissionStateMsg.notRequired => PermissionState.notRequired,
  };
}
