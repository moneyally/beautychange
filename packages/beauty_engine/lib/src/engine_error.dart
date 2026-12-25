import 'package:flutter/services.dart';

/// 엔진이 돌려주는 오류 종류. 앱은 이 값만 보고 문구를 고른다 (ARB error*).
enum EngineErrorCode {
  /// 이 빌드·기기에 엔진이 없다 → errorEngineUnavailable.
  unsupported,

  /// 다른 앱이 카메라를 쓰는 중 → cameraErrorStart.
  cameraInUse,
  cameraDisconnected,

  /// GPU 컨텍스트 손실 → errorGpu.
  gpuLost,

  /// 기기가 뜨거워 처리를 줄였다 → errorThermal.
  thermal,

  /// 사진을 읽지 못했다 → errorDecode.
  decode,
  noActivity,
  busy,

  /// 사용자가 멈췄다 (동영상 굽기) — 알리지 않는다.
  cancelled,
  unknown;

  static EngineErrorCode fromWire(String code) => switch (code) {
    // channel-error: 플러그인이 등록되지 않은 빌드 (Pigeon 이 응답 없음을 이렇게 알린다).
    'unsupported' || 'channel-error' => unsupported,
    'camera_in_use' => cameraInUse,
    'camera_disconnected' => cameraDisconnected,
    'gpu_lost' => gpuLost,
    'thermal' => thermal,
    'decode' => decode,
    'no_activity' => noActivity,
    'busy' => busy,
    'cancelled' => cancelled,
    _ => unknown,
  };
}

class EngineException implements Exception {
  const new(this.code, [this.message]);

  factory from(PlatformException e) => EngineException(EngineErrorCode.fromWire(e.code), e.message);

  final EngineErrorCode code;
  final String? message;

  @override
  String toString() => 'EngineException(${code.name}${message == null ? '' : ': $message'})';
}

/// 플랫폼 호출을 감싸 [EngineException] 으로 바꾼다.
Future<T> guardEngine<T>(Future<T> Function() call) async {
  try {
    return await call();
  } on PlatformException catch (e) {
    throw EngineException.from(e);
  } on MissingPluginException {
    throw const EngineException(EngineErrorCode.unsupported);
  }
}
