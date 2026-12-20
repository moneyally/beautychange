import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/core/analytics/debug_sink.dart';
import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/analytics/minor_gate.dart';
import 'package:beautychange/core/config/remote_config.g.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 앱 전역 의존성. 테스트는 ProviderScope(overrides:) 로 가짜를 넣는다.
final sharedPreferencesProvider = Provider<SharedPreferences>(
  (ref) => throw StateError('bootstrap 에서 SharedPreferences 를 override 해야 해요'),
);

final permissionGatewayProvider = Provider<PermissionGateway>((ref) => PigeonPermissionGateway());

final cameraEngineProvider = Provider<CameraEngine>((ref) => PigeonCameraEngine());

final renderEngineProvider = Provider<RenderEngine>((ref) => PigeonRenderEngine());

final mediaLibraryProvider = Provider<MediaLibrary>((ref) => PigeonMediaLibrary());

final photoGalleryProvider = Provider<PhotoGallery>((ref) => PigeonPhotoGallery());

final sharerProvider = Provider<Sharer>((ref) => PigeonSharer());

/// 원격 설정. 서버 연결 전에는 ssot/remote_config.yaml 기본값.
final remoteConfigProvider = Provider<RemoteConfigValues>((ref) => RemoteConfigValues.defaults);

final analyticsSinkProvider = Provider<AnalyticsSink>((ref) => DebugAnalyticsSink());

final analyticsProvider = Provider<Analytics>(
  (ref) => Analytics(
    MinorGateSink(
      ref.watch(analyticsSinkProvider),
      isMinor: () => ref.read(appSettingsProvider).ageBand(DateTime.now()) == AgeBand.under14,
    ),
  ),
);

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
