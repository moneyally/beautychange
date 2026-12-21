import 'package:beauty_engine/src/engine_error.dart';
import 'package:beauty_engine/src/gen/engine_api.g.dart';
import 'package:flutter/foundation.dart' show immutable;

/// 카메라 실시간 보정 등급을 고르는 기기 정보 (설계서 15.1). 등급 규칙은 앱이 정한다.
@immutable
class DeviceInfo {
  const new({
    required this.platform,
    this.mediaPerformanceClass = 0,
    this.totalMemoryMb = 0,
    this.lowRamDevice = false,
    this.thermalLevel = 0,
  });

  /// `android` | `ios`.
  final String platform;

  /// Android Build.VERSION.MEDIA_PERFORMANCE_CLASS (없으면 0). iOS 는 0.
  final int mediaPerformanceClass;
  final int totalMemoryMb;
  final bool lowRamDevice;

  /// 0 정상 ~ 3 위험.
  final int thermalLevel;
}

abstract interface class DeviceInfoSource {
  Future<DeviceInfo> info();
}

class PigeonDeviceInfo implements DeviceInfoSource {
  new([DeviceHostApi? api]) : _api = api ?? DeviceHostApi();

  final DeviceHostApi _api;

  @override
  Future<DeviceInfo> info() => guardEngine(() async {
    final m = await _api.info();
    return DeviceInfo(
      platform: m.platform,
      mediaPerformanceClass: m.mediaPerformanceClass,
      totalMemoryMb: m.totalMemoryMb,
      lowRamDevice: m.lowRamDevice,
      thermalLevel: m.thermalLevel,
    );
  });
}
