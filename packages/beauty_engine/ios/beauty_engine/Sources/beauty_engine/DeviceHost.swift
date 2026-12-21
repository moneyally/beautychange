import Foundation

/// 카메라 실시간 보정 등급을 고르는 기기 정보 (설계서 15.1). 등급 규칙은 앱 Dart 쪽 하나(device_tier.dart).
/// 메모리는 ProcessInfo.physicalMemory, 발열은 ProcessInfo.thermalState(4단계 → 0~3).
/// Apple 은 메모리를 성능 판단 기준으로 쓰는 것을 권하지 않는다 → 등급 규칙에서 보조로만 쓴다.
final class DeviceHost: DeviceHostApi {
  func info() throws -> DeviceInfoMsg {
    let p = ProcessInfo.processInfo
    let thermal: Int64
    switch p.thermalState {
    case .nominal: thermal = 0
    case .fair: thermal = 1
    case .serious: thermal = 2
    case .critical: thermal = 3
    @unknown default: thermal = 0
    }
    return DeviceInfoMsg(
      platform: "ios",
      mediaPerformanceClass: 0,
      totalMemoryMb: Int64(p.physicalMemory / (1024 * 1024)),
      lowRamDevice: false,
      thermalLevel: thermal
    )
  }
}
