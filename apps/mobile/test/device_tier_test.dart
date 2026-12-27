import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/core/device/device_tier.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// 기기 정보 → 카메라 보정 등급 (설계서 15.1).
void main() {
  QualityTier a({int mpc = 0, int mem = 4096, bool low = false, int thermal = 0}) => deviceTier(
    DeviceInfo(
      platform: 'android',
      mediaPerformanceClass: mpc,
      totalMemoryMb: mem,
      lowRamDevice: low,
      thermalLevel: thermal,
    ),
  );
  QualityTier i({int mem = 4096, int thermal = 0}) =>
      deviceTier(DeviceInfo(platform: 'ios', totalMemoryMb: mem, thermalLevel: thermal));

  test('안드로이드: 저사양 q1, 성능 등급 34↑ q3, 30~33 q2', () {
    expect(a(low: true, mpc: 35), QualityTier.q1, reason: '저사양이면 등급과 상관없이 가장 가볍게');
    expect(a(mpc: 34), QualityTier.q3);
    expect(a(mpc: 35), QualityTier.q3);
    expect(a(mpc: 33), QualityTier.q2);
    expect(a(mpc: 30), QualityTier.q2);
  });

  test('안드로이드 등급 없음(0)은 메모리로: 6GB 쯤↑ q2, 아니면 q1', () {
    expect(a(mem: 5700), QualityTier.q2, reason: '6GB 폰은 총 메모리를 조금 작게 알려 준다');
    expect(a(), QualityTier.q1);
  });

  test('아이폰: q2, 메모리 6GB↑ 면 q3', () {
    expect(i(), QualityTier.q2);
    expect(i(mem: 7900), QualityTier.q3);
  });

  test('발열이 심하면(2↑) 한 단계 내린다, q1 아래로는 안 내린다', () {
    expect(a(mpc: 34, thermal: 2), QualityTier.q2);
    expect(i(mem: 7900, thermal: 3), QualityTier.q2);
    expect(a(low: true, thermal: 3), QualityTier.q1);
    expect(a(mpc: 34, thermal: 1), QualityTier.q3);
  });

  test('저장 크기 등급은 발열을 안 본다 — 켤 때 뜨거웠다고 내내 작게 저장하지 않는다', () {
    const hot = DeviceInfo(
      platform: 'android',
      mediaPerformanceClass: 34,
      totalMemoryMb: 8192,
      thermalLevel: 3,
    );
    expect(deviceTier(hot, withHeat: false), QualityTier.q3);
    expect(deviceTier(hot), QualityTier.q2, reason: '실시간 보정 등급은 여전히 내린다');
  });

  test('saveTierProvider 는 뜨거운 넉넉한 폰도 q3, 못 읽으면 q1', () async {
    final c = ProviderContainer(
      overrides: [deviceInfoSourceProvider.overrideWithValue(_Info(hot: true))],
    );
    addTearDown(c.dispose);
    expect(await c.read(saveTierProvider.future), QualityTier.q3);
    expect(await c.read(cameraTierProvider.future), QualityTier.q2);
    final bad = ProviderContainer(
      overrides: [deviceInfoSourceProvider.overrideWithValue(_Info(fail: true))],
    );
    addTearDown(bad.dispose);
    expect(await bad.read(saveTierProvider.future), QualityTier.q1);
  });
}

class _Info implements DeviceInfoSource {
  new({this.hot = false, this.fail = false});

  final bool hot;
  final bool fail;

  @override
  Future<DeviceInfo> info() async {
    if (fail) throw StateError('no device');
    return DeviceInfo(
      platform: 'android',
      mediaPerformanceClass: 34,
      totalMemoryMb: 8192,
      thermalLevel: hot ? 3 : 0,
    );
  }
}
