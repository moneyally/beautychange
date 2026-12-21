# ADR 0020 — 카메라 보정 등급: 기기 정보를 엔진에 묻고 규칙은 앱 Dart 하나

- 상태: 채택 (2026-12-21)
- 오너 요청: "카메라 보정도 아이콘 줄 + 조절 막대로", "기기별로 나중에 넣는 거 지금 검색해서"

## 배경 (확인한 것)

- Android 성능 등급 `Build.VERSION.MEDIA_PERFORMANCE_CLASS` (API 31+, 없으면 0, 값 30·31·33·34·35·37)
  — source.android.com/docs/compatibility/17/mpc, developer.android.com/topic/performance/performance-class.
- `ActivityManager.isLowRamDevice`·`MemoryInfo.totalMem`, `PowerManager.currentThermalStatus` (API 29+, 우리 minSdk 29).
- iOS: `ProcessInfo.thermalState` 4단계 (developer.apple.com/documentation/foundation/processinfo/thermalstate-swift.enum),
  `ProcessInfo.physicalMemory`. Apple 은 메모리를 성능 판단 기준으로 권하지 않는다 → 한 단계 올리는 데만 쓴다.
  최소 iOS 18 = A12 이상.
- 엔진에는 이미 `setBeautyPlan(RenderPlan)` 과 도구별 카메라 등급(`ssot/tools.yaml camera: q1|q2|q3`)이 있다.

## 결정

1. 채널 계약에 `DeviceHostApi.info() → DeviceInfoMsg(platform, mediaPerformanceClass, totalMemoryMb, lowRamDevice,
   thermalLevel 0~3)` 를 더한다 (Kotlin `DeviceHost.kt`, Swift `DeviceHost.swift`). 앱에는 `DeviceInfo` 만 보인다.
2. 등급 규칙은 앱 `core/device/device_tier.dart` 하나: Android 저사양 q1 · 등급 34↑ q3 · 30~33 q2 · 없음(0) 은 메모리 6GB(−512MB)↑ q2
   아니면 q1. iOS q2, 6GB↑ q3. 발열 2↑ 이면 한 단계 내림. 못 읽으면 q1 (느려지는 것보다 덜 보정하는 쪽).
3. 카메라 보정 판 = 편집기와 같은 `SliderDeck`(아이콘 줄 + 막대, −/+ 1 단위·세밀하게). 보이는 도구는 그 등급에서 실시간으로 그릴 수 있는
   무료 피부·얼굴형만 (피부 매끈·피부톤 밝기 = q1, 얼굴형 5개 = q2↑). 만 14세 미만 숨김 도구는 뺀다. 값은 기기 설정 `cameraBeauty` 에 남는다.
   0 인 도구는 계획에 안 넣는다. 카메라를 열 때 등급을 기다린 뒤 첫 보정을 보낸다.

## 남은 것 · 미확인

- Kotlin·Swift 는 이 환경에서 빌드 못 함 → 실제 기기에서 등급 값 확인 필요. 카메라 GPU 엔진(ADR 0007)이 붙어야 실제 화면에 보정이 그려진다.
- 실시간 발열 변화(ThermalEventMsg)로 등급을 바꾸는 건 엔진이 붙을 때.
