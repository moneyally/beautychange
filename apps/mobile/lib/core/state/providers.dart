import 'dart:io';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/core/analytics/debug_sink.dart';
import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/analytics/minor_gate.dart';
import 'package:beautychange/core/config/remote_config.g.dart';
import 'package:beautychange/core/device/device_tier.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/features/camera/guide/view_net.dart';
import 'package:beautychange/features/camera/live/camera_source.dart';
import 'package:beautychange/features/camera/live/fallback_camera_engine.dart';
import 'package:beautychange/features/camera/live/frame_faces.dart';
import 'package:beautychange/features/camera/live/live_camera_engine.dart';
import 'package:beautychange/features/camera/live/mesh_faces.dart';
import 'package:beautychange/features/camera/live/mlkit_frame_faces.dart';
import 'package:beautychange/features/camera/live/native_camera_source.dart';
import 'package:beautychange/features/editor/face_parts.dart';
import 'package:beautychange/features/editor/live/auto_tone_sampler.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/face_locator.dart';
import 'package:beautychange/features/editor/live/horizon_finder.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:beautychange/features/editor/live/mlkit_face_locator.dart';
import 'package:beautychange/features/editor/person_store.dart';
import 'package:beautychange/features/id_photo/person_mask.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 앱 전역 의존성. 테스트는 ProviderScope(overrides:) 로 가짜를 넣는다.
final sharedPreferencesProvider = Provider<SharedPreferences>(
  (ref) => throw StateError('bootstrap 에서 SharedPreferences 를 override 해야 해요'),
);

final permissionGatewayProvider = Provider<PermissionGateway>((ref) => PigeonPermissionGateway());

/// 네이티브 카메라 엔진 먼저, 이 빌드에 없으면 실시간 카메라 엔진 (camera 플러그인 + Flutter 셰이더, ADR 0023).
final cameraEngineProvider = Provider<CameraEngine>(
  (ref) => FallbackCameraEngine(
    PigeonCameraEngine(),
    LiveCameraEngine(
      source: _cameraSource(ref.watch(remoteConfigProvider)),
      exporter: ref.watch(dartExporterProvider),
      faces: MeshFrameFaceFinder(fallback: MlKitFrameFaceFinder()),
      views: LiteRtViewFinder.new,
      clips: PigeonVideoRenderer(),
      heat: () async => (await ref.read(deviceInfoSourceProvider).info()).thermalLevel,
      soundAllowed: () async =>
          (await ref.read(permissionGatewayProvider).status(PermissionKind.microphone)).usable,
    ),
  ),
);

/// 장면을 받는 카메라: 폰 카메라(ADR 0072)를 먼저, 못 열면 camera 플러그인. 아이폰은 실제 기기에서 확인할 때까지 플러그인.
CameraSource _cameraSource(RemoteConfigValues rc) {
  final native = Platform.isAndroid
      ? rc.nativeCameraAndroid
      : (Platform.isIOS && rc.nativeCameraIos);
  final plugin = PluginCameraSource();
  return native ? PreferredCameraSource(NativeCameraSource(), plugin) : plugin;
}

/// 필터 LUT 표 (실시간 렌더러가 미리보기·저장에서 같이 쓴다).
final lutCacheProvider = Provider<LutCache>((ref) => LutCache());

/// 얼굴 윤곽 찾기 (기기 안 ML Kit, ADR 0018). 시험은 가짜로 바꾼다.
final faceLocatorProvider = Provider<FaceLocator>((ref) => const MlKitFaceLocator());

/// 사진마다 찾은 얼굴 기억 (미리보기·저장·도구 보이기 공통).
final faceStoreProvider = Provider<FaceStore>((ref) => FaceStore(ref.watch(faceLocatorProvider)));

/// 자동 보정 분석 (사진마다 한 번, ADR 0033).
final autoToneProvider = Provider<AutoToneSampler>(
  (ref) => AutoToneSampler(ref.watch(faceStoreProvider)),
);

/// 자동 수평 (사진마다 선을 한 번 찾아 기억, ADR 0053).
final horizonFinderProvider = Provider<HorizonFinder>((ref) => HorizonFinder());

/// 미리보기와 같은 그림을 그리는 Flutter 저장기 (편집 저장·카메라·콜라주 칸).
final dartExporterProvider = Provider<DartExporter>(
  (ref) => DartExporter(
    luts: ref.watch(lutCacheProvider),
    faces: ref.watch(faceStoreProvider),
    person: ref.watch(personStoreProvider).maskFor,
    parts: ref.watch(partsStoreProvider).partsFor,
    // 폰에서만 폰 압축기 (시험·데스크톱은 Dart 로).
    jpeg: Platform.isAndroid || Platform.isIOS ? PigeonJpegEncoder() : null,
    heat: () async => (await ref.read(deviceInfoSourceProvider).info()).thermalLevel,
  ),
);

/// 사람·배경 가르기 (기기 안). 시험은 가짜로 바꾼다.
final personSegmenterProvider = Provider<PersonSegmenter>((ref) => const MlKitPersonSegmenter());

/// 사진마다 만든 사람 지도 기억 (편집기 도구 보이기·미리보기·저장 공통).
final personStoreProvider = Provider<PersonStore>(
  (ref) => PersonStore(ref.watch(personSegmenterProvider)),
);

/// 머리카락·살 나누기 (기기 안). 시험은 가짜로 바꾼다.
final facePartsFinderProvider = Provider<FacePartsFinder>((ref) => LiteRtParts());

/// 사진마다 잰 머리카락·목 기억 (편집기 도구 보이기·미리보기·저장 공통, ADR 0056).
final partsStoreProvider = Provider<PartsStore>(
  (ref) => PartsStore(
    ref.watch(facePartsFinderProvider),
    (path) => ref.read(faceStoreProvider).facesFor(path),
  ),
);

/// 네이티브 엔진 먼저, 저장이 안 되면 Flutter 저장기 (ADR 0016).
final renderEngineProvider = Provider<RenderEngine>(
  (ref) => LiveFallbackRenderEngine(PigeonRenderEngine(), ref.watch(dartExporterProvider)),
);

/// 이 빌드에 네이티브 사진 엔진(bc_engine, ADR 0007)이 붙었는지. 붙기 전(false)에는 실시간 렌더러가
/// 그리는 도구·값만 홈·편집기에 보인다 (ADR 0016 — 눌러도 안 바뀌는 버튼 금지). 엔진이 붙으면 true 로.
final fullEngineProvider = Provider<bool>((ref) => false);

/// 찍은 동영상에 느낌을 입혀 굽는 것 (ADR 0048).
final videoRendererProvider = Provider<VideoRenderer>((ref) => PigeonVideoRenderer());

/// 앨범 영상에서 얼굴을 찾는 데 쓰는 것 (ADR 0065): 장면 꺼내기와 얼굴 찾기 (영상마다 새로).
final videoScannerProvider = Provider<VideoScanner>((ref) => PigeonVideoScanner());
final videoFaceFinderProvider = Provider<FrameFaceFinder Function()>(
  (ref) =>
      () => MeshFrameFaceFinder(fallback: MlKitFrameFaceFinder()),
);

final mediaLibraryProvider = Provider<MediaLibrary>((ref) => PigeonMediaLibrary());

final photoGalleryProvider = Provider<PhotoGallery>((ref) => PigeonPhotoGallery());

final sharerProvider = Provider<Sharer>((ref) => PigeonSharer());

/// 켤 때 기기에서 읽은 원격 설정 (지난 실행에서 서버에서 받은 것). bootstrap 이 첫 화면 전에 한 번 넣는다 —
/// 이번 실행에 새로 받은 값은 다음 실행부터 (쓰는 도중 결제 화면 모양·스와이프 감도가 바뀌지 않게).
final remoteConfigSeedProvider = Provider<Map<String, Object?>>((ref) => const {});

/// 원격 설정. 없는 키·형식이 틀린 값은 ssot/remote_config.yaml 기본값. 받아 오기는 `remoteConfigSyncProvider`.
final remoteConfigProvider = Provider<RemoteConfigValues>((ref) {
  final seed = ref.watch(remoteConfigSeedProvider);
  return RemoteConfigValues((key) => seed[key]);
});

final analyticsSinkProvider = Provider<AnalyticsSink>((ref) => DebugAnalyticsSink());

final minorGateProvider = Provider<MinorGateSink>(
  (ref) => MinorGateSink(
    ref.watch(analyticsSinkProvider),
    isMinor: () => ref.read(appSettingsProvider).ageBand(DateTime.now()) == AgeBand.under14,
    isUnknown: () {
      final s = ref.read(appSettingsProvider);
      return !s.onboardingDone && s.birthYear == null;
    },
  ),
);

final analyticsProvider = Provider<Analytics>((ref) => Analytics(ref.watch(minorGateProvider)));

final toolRegistryProvider = Provider<ToolRegistry>((ref) => ToolRegistry.builtIn);

final faceEffectCatalogProvider = Provider<FaceEffectCatalog>(
  (ref) => FaceEffectCatalog(builtInFaceEffectGroups, builtInFaceEffects),
);

final paywallGateProvider = Provider<PaywallGate>((ref) {
  final rc = ref.watch(remoteConfigProvider);
  return PaywallGate(watermarkEnabled: rc.watermarkEnabled);
});

/// 스와이프 수치는 원격 설정으로 조정할 수 있다 (나머지는 edit_core 기본값).
final filterSwipeConfigProvider = Provider<FilterSwipeConfig>((ref) {
  final rc = ref.watch(remoteConfigProvider);
  return FilterSwipeConfig(
    commitProgress: rc.filterSwipeCommitProgress,
    commitVelocity: rc.filterSwipeCommitVelocity,
  );
});
