import 'package:beauty_engine/beauty_engine.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 기기 정보 → 카메라 실시간 보정 등급 (설계서 15.1). 규칙은 여기 하나.
///
/// Android: 저사양(isLowRamDevice) → q1, 성능 등급 34↑ → q3, 30~33 → q2,
///   등급 없음(0, 대부분 중저가·옛 기기) → 메모리 6GB↑ q2 아니면 q1.
///   (Media Performance Class: source.android.com/docs/compatibility/17/mpc · developer.android.com/topic/performance/performance-class)
/// iOS: 최소 iOS 18 = A12 이상이라 q2, 메모리 6GB↑ 면 q3. Apple 은 메모리를 성능 기준으로 권하지 않아 한 단계만 올린다.
/// 발열 2↑ (심함) 이면 한 단계 내린다 ([withHeat] 끄면 안 내림 — 저장 크기는 그때그때 `DartExporter` 가 본다).
/// 6GB 는 기기가 알려 주는 총 메모리가 이름보다 조금 작아서 512MB 덜 본다.
QualityTier deviceTier(DeviceInfo d, {bool withHeat = true}) {
  var tier = switch (d.platform) {
    'ios' => d.totalMemoryMb >= 6 * 1024 - 512 ? QualityTier.q3 : QualityTier.q2,
    _ when d.lowRamDevice => QualityTier.q1,
    _ when d.mediaPerformanceClass >= 34 => QualityTier.q3,
    _ when d.mediaPerformanceClass >= 30 => QualityTier.q2,
    _ => d.totalMemoryMb >= 6 * 1024 - 512 ? QualityTier.q2 : QualityTier.q1,
  };
  if (withHeat && d.thermalLevel >= 2 && tier.index > 0) tier = QualityTier.values[tier.index - 1];
  return tier;
}

/// 기기 정보 (엔진 플러그인). 시험은 가짜.
final deviceInfoSourceProvider = Provider<DeviceInfoSource>((ref) => PigeonDeviceInfo());

/// 카메라 보정 등급. 기기 정보를 못 읽으면 가장 가벼운 q1 (느려지는 것보다 덜 보정하는 쪽).
final cameraTierProvider = FutureProvider<QualityTier>((ref) async {
  try {
    return deviceTier(await ref.watch(deviceInfoSourceProvider).info());
  } on Object {
    return QualityTier.q1;
  }
});

/// 저장 크기 등급: 기기 힘만 본다 (발열 X). 앱을 켤 때 폰이 뜨거웠다고 그 뒤 내내 작게 저장하면 안 된다 —
/// 발열은 저장할 때마다 `DartExporter` 가 다시 본다 (ADR 0073). 못 읽으면 q1 (작게 = 어느 폰이든 됨).
final saveTierProvider = FutureProvider<QualityTier>((ref) async {
  try {
    return deviceTier(await ref.watch(deviceInfoSourceProvider).info(), withHeat: false);
  } on Object {
    return QualityTier.q1;
  }
});
