// 엔진 계약의 원본 (설계서 12.3). 이 파일을 고친 뒤:
//   cd packages/beauty_engine && dart run pigeon --input pigeons/engine_api.dart
// 생성물은 손으로 고치지 않는다: lib/src/gen/engine_api.g.dart,
//   android/src/main/kotlin/com/beautychange/engine/gen/EngineApi.g.kt,
//   ios/beauty_engine/Sources/beauty_engine/gen/EngineApi.g.swift
//
// 규칙: 픽셀은 채널로 넘기지 않는다. 텍스처 id·파일 경로·JSON 렌더 계획만 오간다.
// 예외 둘: 동영상 굽기의 겹침 그림(색표·알갱이·날짜·얼굴 효과, ADR 0048) — 영상 프레임 자체는 넘기지 않는다.
//   피사체 지도(한 장에 한 번, 1.2MB 안쪽, ADR 0055).
import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/src/gen/engine_api.g.dart',
    dartOptions: DartOptions(),
    kotlinOut: 'android/src/main/kotlin/com/beautychange/engine/gen/EngineApi.g.kt',
    kotlinOptions: KotlinOptions(package: 'com.beautychange.engine.gen'),
    swiftOut: 'ios/beauty_engine/Sources/beauty_engine/gen/EngineApi.g.swift',
    swiftOptions: SwiftOptions(),
    dartPackageName: 'beauty_engine',
  ),
)
// ───────────────────────── 권한 ─────────────────────────

/// ssot/permissions.yaml 의 kinds 와 같은 순서·이름 (bc_tool check 가 비교한다).
enum PermissionKindMsg { camera, microphone, photosFull, photosAdd, notifications, tracking }

enum PermissionStateMsg {
  granted,

  /// iOS 사진 '선택한 사진만'.
  limited,

  /// 아직 묻지 않았거나 한 번 거부. 다시 물을 수 있다.
  denied,

  /// 다시 물어도 시스템 창이 뜨지 않는다. 설정 이동 안내를 띄운다.
  permanentlyDenied,

  /// 기기 관리·자녀 보호로 막힘. 안내만 한다.
  restricted,

  /// 이 OS 버전에서는 권한이 필요 없다 (예: Android 10+ 저장).
  notRequired,
}

@HostApi()
abstract class PermissionHostApi {
  /// iOS 알림 설정은 비동기로만 읽을 수 있어 status 도 async 다.
  @async
  PermissionStateMsg status(PermissionKindMsg kind);

  /// 시스템 창을 띄운다. 결과 약속: permanentlyDenied 는 **시스템이 창 없이 거절했을 때만** (앱이 설정 안내를 띄운다).
  /// 사용자가 창에서 방금 거부했으면 denied — 다음 [status] 가 영구 거부로 볼 수 있다.
  /// 이미 영구 거부로 보여도 불러도 된다 (막혔으면 창 없이 바로 돌아온다).
  @async
  PermissionStateMsg request(PermissionKindMsg kind);

  /// 앱 설정 화면을 연다. 열었으면 true.
  bool openAppSettings();
}

// ───────────────────────── 카메라 ─────────────────────────

enum LensMsg { front, rear }

enum CaptureModeMsg {
  /// 프리뷰 프레임을 그대로 저장한다. 셔터음이 없다 (기본값, remote silent_capture_default).
  silentFrame,

  /// 플랫폼 사진 촬영 파이프라인. 화질이 가장 높지만 지역 규정상 셔터음이 날 수 있다.
  platformPhoto,
}

class CameraConfigMsg {
  CameraConfigMsg({
    required this.lens,
    required this.aspectRatio,
    required this.mirrorFront,
    required this.captureMode,
    required this.targetFps,
  });

  LensMsg lens;

  /// 가로 ÷ 세로 (3:4 = 0.75, 9:16 = 0.5625, 1:1 = 1).
  double aspectRatio;
  bool mirrorFront;
  CaptureModeMsg captureMode;
  int targetFps;
}

class CameraSessionMsg {
  CameraSessionMsg({
    required this.textureId,
    required this.width,
    required this.height,
    required this.lens,
    required this.hasFlash,
    required this.maxZoom,
  });

  int textureId;
  int width;
  int height;
  LensMsg lens;
  bool hasFlash;

  /// 이 렌즈의 최대 확대 배율 (1 이면 확대 없음). 두 손가락으로 벌릴 때 이 값에서 멈춘다.
  double maxZoom;
}

/// 스와이프 중에는 두 필터를 split 위치에서 나눠 그린다 (설계서 19.1).
class FilterBlendMsg {
  FilterBlendMsg({
    required this.left,
    required this.right,
    required this.split,
  });

  FilterSlotMsg left;
  FilterSlotMsg? right;

  /// 0~1, 화면 가로 기준 경계 위치. right 가 null 이면 무시한다.
  double split;
}

class FilterSlotMsg {
  FilterSlotMsg({
    required this.lutAsset,
    required this.intensity,
    required this.skinProtect,
    required this.effectsJson,
  });

  /// null 이면 원본.
  String? lutAsset;

  /// 0~100.
  int intensity;

  /// 0~100.
  int skinProtect;

  /// {"grain":20,"sparkle":45,...} 와 sparkle_style·sparkle_source.
  String effectsJson;
}

class CaptureResultMsg {
  CaptureResultMsg({
    required this.path,
    required this.width,
    required this.height,
    required this.lens,
    required this.captureMode,
  });

  /// 앱 전용 폴더의 원본 파일. 갤러리 저장은 내보내기 단계가 한다.
  String path;
  int width;
  int height;
  LensMsg lens;
  CaptureModeMsg captureMode;
}

class FaceBoxMsg {
  FaceBoxMsg({
    required this.trackId,
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
    required this.wearsGlasses,
  });

  int trackId;

  /// 0~1 정규화 좌표 (프리뷰 기준).
  double left;
  double top;
  double right;
  double bottom;
  bool wearsGlasses;
}

sealed class EngineEventMsg {}

class FacesEventMsg extends EngineEventMsg {
  FacesEventMsg(this.faces);
  List<FaceBoxMsg> faces;
}

/// 0 정상 ~ 3 위험. 2 이상이면 앱이 프리뷰 해상도·fps 를 낮춘다 (설계서 15.1).
class ThermalEventMsg extends EngineEventMsg {
  ThermalEventMsg(this.level);
  int level;
}

/// code: camera_in_use, camera_disconnected, gpu_lost, model_load_failed, unsupported.
class ErrorEventMsg extends EngineEventMsg {
  ErrorEventMsg(this.code, this.message);
  String code;
  String? message;
}

@HostApi()
abstract class CameraHostApi {
  @async
  CameraSessionMsg open(CameraConfigMsg config);

  @async
  CameraSessionMsg switchLens(LensMsg lens);

  void setFilter(FilterBlendMsg blend);

  /// RenderPlan.toEngineJson() 중 카메라 실시간 단계(워프·피부·메이크업·색·효과)만.
  void setBeautyPlan(String planJson);

  /// null 이면 끈다. id 는 ssot/face_effects.yaml.
  void setFaceEffect(String? effectId, int glitter);

  /// 1 ~ maxZoom. 범위 밖이면 엔진이 자른다.
  void setZoom(double ratio);

  /// 탭한 곳에 초점·밝기를 맞춘다. x·y 는 프리뷰 기준 0~1.
  void setFocusPoint(double x, double y);

  @async
  CaptureResultMsg capture();

  @async
  void close();

  Stream<EngineEventMsg> events();
}

// ───────────────────────── 폰 카메라 (ADR 0072) ─────────────────────────
//
// 장면은 폰 코드가 쥐고 바로 세워 Flutter 텍스처에 그린다. 앱(필터 셰이더·얼굴 효과)이 장면을 원할 때만
// 작게 줄인 NV21 을 한 장씩 넘긴다 — 픽셀을 채널로 넘기는 세 번째 예외 (작게 줄인 것만, 앞 장 답이 온 뒤에만).

class NativeOpenMsg {
  NativeOpenMsg({
    required this.lens,
    required this.aspectRatio,
    required this.sound,
    required this.photo,
  });

  LensMsg lens;

  /// 가로 ÷ 세로. 3:4·1:1·4:5 는 4:3 장면으로, 9:16 은 16:9 장면으로 연다.
  double aspectRatio;

  /// 동영상에 소리를 담을 수 있다 (마이크를 이미 허락받았을 때만 true — 여기서 묻지 않는다).
  bool sound;

  /// 기기 사진 찍기(고화질 촬영)도 묶는다.
  bool photo;
}

class NativeInfoMsg {
  NativeInfoMsg({
    required this.textureId,
    required this.width,
    required this.height,
    required this.lens,
    required this.maxZoom,
    required this.hasFlash,
  });

  int textureId;

  /// 바로 선 미리보기 크기 (세로 화면 기준).
  int width;
  int height;
  LensMsg lens;
  double maxZoom;
  bool hasFlash;
}

/// 바로 선(회전 0) 화면과 같은 거울의 NV21 장면. 가로는 8 의 배수, 세로는 짝수. 색은 BT.601 전범위.
class NativeFrameMsg {
  NativeFrameMsg({
    required this.width,
    required this.height,
    required this.timeUs,
    required this.nv21,
  });

  int width;
  int height;

  /// 카메라가 장면을 찍은 때 (단조 시계, 마이크로초).
  int timeUs;
  Uint8List nv21;
}

class NativeShotMsg {
  NativeShotMsg({required this.path, required this.width, required this.height});

  String path;
  int width;
  int height;
}

class NativeClipMsg {
  NativeClipMsg({required this.path, required this.mirrored});

  String path;

  /// 전면 영상이 화면처럼 거울로 담겼나.
  bool mirrored;
}

@HostApi()
abstract class NativeCameraHostApi {
  /// 이미 열려 있으면 닫고 다시 연다. 이 폰에서 못 열면 `unsupported`, 다른 앱이 쓰면 `camera_in_use`.
  @async
  NativeInfoMsg open(NativeOpenMsg request);

  /// 비율을 바꾼다. 장면 모양(4:3·16:9)이 바뀌어 다시 묶었으면 새 정보, 그대로면 null.
  @async
  NativeInfoMsg? setAspectRatio(double ratio);

  /// 0 = 장면을 보내지 않는다. 아니면 긴 변을 이만큼으로 줄여 [NativeCameraFlutterApi.onFrame] 으로 보낸다.
  void frames(int longEdge);

  /// 조용한 촬영: 지금 장면을 원래 크기로 바로 세워 [aspectRatio] 로 가운데 자르고, [mirror] 면 좌우를 뒤집어
  /// [path] 에 BMP 로 쓴다 (화면은 전면을 거울로 보여 준다 — 그대로 저장하려면 false).
  @async
  NativeShotMsg grab(String path, double aspectRatio, bool mirror);

  /// 기기 사진 (open 때 photo 였을 때만). 지역 규정이 요구하면 셔터음이 난다.
  @async
  String takePicture(String path);

  @async
  void startVideo(String path, bool sound);

  @async
  NativeClipMsg stopVideo();

  /// 1 ~ maxZoom.
  void setZoom(double ratio);

  /// 미리보기 기준 0~1.
  void setFocusPoint(double x, double y);

  @async
  void close();
}

@FlutterApi()
abstract class NativeCameraFlutterApi {
  /// 다 쓴 뒤 답한다 — 답이 와야 다음 장을 보낸다.
  @async
  void onFrame(NativeFrameMsg frame);

  /// 쓰는 중 카메라가 끊겼다 (`camera_disconnected`·`camera_in_use`·`gpu_lost`).
  void onError(String code, String message);
}

// ───────────────────────── 기기 ─────────────────────────

/// 카메라 실시간 보정 등급(q1~q3)을 고르는 데 쓰는 기기 정보 (설계서 15.1). 등급 규칙은 앱 Dart 쪽 하나.
/// platform: android | ios.
/// mediaPerformanceClass: Android Build.VERSION.MEDIA_PERFORMANCE_CLASS (API 31+, 없으면 0). iOS 는 0.
/// totalMemoryMb: Android ActivityManager.MemoryInfo.totalMem, iOS ProcessInfo.physicalMemory (MB).
/// lowRamDevice: Android ActivityManager.isLowRamDevice. iOS 는 false.
/// thermalLevel: 0 정상 ~ 3 위험 (Android PowerManager.currentThermalStatus, iOS ProcessInfo.thermalState 를 접음).
class DeviceInfoMsg {
  DeviceInfoMsg({
    required this.platform,
    required this.mediaPerformanceClass,
    required this.totalMemoryMb,
    required this.lowRamDevice,
    required this.thermalLevel,
  });

  String platform;
  int mediaPerformanceClass;
  int totalMemoryMb;
  bool lowRamDevice;
  int thermalLevel;
}

@HostApi()
abstract class DeviceHostApi {
  DeviceInfoMsg info();
}

// ───────────────────────── 렌더 ─────────────────────────

enum ImageFormatMsg { jpeg, heic, png }

class PreviewMsg {
  PreviewMsg({required this.textureId, required this.width, required this.height});

  int textureId;
  int width;
  int height;
}

class ExportRequestMsg {
  ExportRequestMsg({
    required this.sourcePath,
    required this.planJson,
    required this.maxLongEdge,
    required this.watermark,
    required this.format,
    required this.quality,
    required this.outPath,
    required this.keepLocation,
    required this.retouchedLabel,
  });

  String sourcePath;
  String planJson;

  /// 0 이면 원본 크기.
  int maxLongEdge;
  bool watermark;
  ImageFormatMsg format;

  /// 1~100 (jpeg·heic).
  int quality;
  String outPath;

  /// false 면 원본의 GPS 메타데이터를 결과에 옮기지 않는다 (설정 '위치 정보 남기기').
  bool keepLocation;

  /// true 면 결과 메타데이터에 '보정한 사진' 표기를 넣는다 (설정 '보정한 사진 표기 넣기').
  bool retouchedLabel;
}

class ExportResultMsg {
  ExportResultMsg({
    required this.path,
    required this.width,
    required this.height,
    required this.renderHash,
  });

  String path;
  int width;
  int height;

  /// 엔진이 받은 계획의 해시. edit_core RenderPlan.hash 와 같아야 한다.
  String renderHash;
}

@HostApi()
abstract class RenderHostApi {
  @async
  PreviewMsg openPreview(String sourcePath, int maxLongEdge);

  @async
  void updatePreview(int textureId, String planJson);

  @async
  void closePreview(int textureId);

  @async
  ExportResultMsg export(ExportRequestMsg request);
}

/// 사진 보관함 저장 (설계서 5.4).
///
/// iOS 는 추가 전용 권한(photosAdd)으로 카메라 롤에 넣는다. 추가 전용 권한으로는 앨범을 만들 수 없어
/// [album] 은 Android 에서만 쓴다. Android 10 이상은 MediaStore 로 권한 없이 Pictures/[album] 에 넣는다.
@HostApi()
abstract class MediaHostApi {
  /// 저장한 항목 id (iOS localIdentifier, Android content URI). 확장자가 mp4·mov 면 동영상으로 넣는다.
  @async
  String saveToLibrary(String path, String album);

  /// RGBA 원시 파일([rawPath], 한 픽셀 4바이트 premultiplied, 줄 사이 빈칸 없음)을 폰 기본 압축기로 JPEG [outPath] 에 쓴다.
  /// 큰 사진(2400만 화소)을 Dart 로 굽으면 CPU 한 줄이 몇 초씩 꽉 차 뜨거워진다 → Android Bitmap.compress·iOS ImageIO (ADR 0073).
  /// 실패하면 앱이 Dart 로 다시 굽는다.
  @async
  void encodeJpeg(String rawPath, int width, int height, int quality, String outPath);
}

// ───────────────────────── 보관함 읽기 ─────────────────────────

/// 사진 보관함의 사진 한 장. 픽셀은 담지 않는다.
class PhotoAssetMsg {
  PhotoAssetMsg({
    required this.id,
    required this.width,
    required this.height,
    required this.takenAtMs,
  });

  /// iOS PHAsset.localIdentifier, Android MediaStore content URI.
  String id;
  int width;
  int height;

  /// 찍은 시각(없으면 추가한 시각), 유닉스 밀리초.
  int takenAtMs;
}

/// 카메라 왼쪽 아래 최근 사진·사진 격자 (설계서 4.2 갤러리).
///
/// 사진 보관함 읽기 권한(photosFull: 전체 또는 선택한 사진만)이 있을 때만 부른다. 권한이 없으면
/// 앱은 시스템 사진 선택기를 쓴다. '선택한 사진만'이면 허용한 사진만 돌아온다.
/// 썸네일·원본은 픽셀 대신 앱 캐시 폴더의 파일 경로로 돌려준다.
@HostApi()
abstract class GalleryHostApi {
  /// 최근 사진부터 [offset] 번째에서 [limit] 장. 동영상은 뺀다.
  @async
  List<PhotoAssetMsg> recent(int offset, int limit);

  /// 긴 변 [size] px 정사각 썸네일 JPEG 파일 경로. 같은 사진·크기면 캐시를 다시 쓴다.
  @async
  String thumbnail(String id, int size);

  /// 편집용 원본을 앱 캐시 폴더로 복사한 경로. iCloud 사진이면 내려받는다.
  @async
  String exportOriginal(String id);
}

// ───────────────────────── 공유 ─────────────────────────

/// 사진 공유 (결과 화면의 공유·앱 바로가기).
///
/// 바로가기 id: kakaotalk · telegram · sms · whatsapp · messenger · instagram.
/// Android 는 설치된 앱만 돌려주고 그 앱으로 바로 보낸다 (매니페스트 queries 의 패키지만 확인, QUERY_ALL_PACKAGES 없음).
/// iOS 는 앱을 콕 집어 보낼 공개 방법이 없어 빈 목록이고, 공유 창에 설치된 앱이 모두 뜬다.
@HostApi()
abstract class ShareHostApi {
  List<String> installedTargets();

  /// [target] 이 null 이면 시스템 공유 창. 창을 열었으면 true.
  @async
  bool share(String path, String mime, String? target);
}

// ───────────────────────── 피사체 ─────────────────────────

/// 고른 것일 가능성 지도 (0~255, 위에서 아래로 한 줄씩).
class SubjectMaskMsg {
  SubjectMaskMsg({required this.width, required this.height, required this.values});

  int width;
  int height;
  Uint8List values;
}

/// 사진에서 눈에 띄는 것(사람·반려동물·음식·손에 든 것까지) 통째로 찾기. 기기 안에서만 (ADR 0055).
/// iOS = Vision 전경 따기, Android = ML Kit subject segmentation(시험판, 모델은 Play 서비스가 받는다).
/// 없거나 아직 못 하면 null — 부르는 쪽이 사람 지도로 대신한다.
@HostApi()
abstract class SubjectHostApi {
  @async
  SubjectMaskMsg? find(String path);
}

// ───────────────────────── 동영상 ─────────────────────────

/// RGBA 8888 그림 한 장 (위에서 아래로, 줄 사이 빈칸 없음).
class PixelsMsg {
  PixelsMsg({required this.width, required this.height, required this.rgba});

  int width;
  int height;
  Uint8List rgba;
}

/// 찍은 동영상에 카메라 느낌을 입히는 일 하나 (ADR 0048).
///
/// 셰이더는 shaders/video_look.frag.in 하나에서 두 기기 것을 만든다. 값 묶음([params])은 셰이더의 vec4 순서 그대로.
class VideoRenderMsg {
  VideoRenderMsg({
    required this.sourcePath,
    required this.outPath,
    required this.width,
    required this.height,
    required this.crop,
    required this.inner,
    required this.mirror,
    required this.params,
    required this.lut,
    required this.dodge,
    required this.tone,
    required this.stamp,
    required this.grainGray,
    required this.grainColor,
    required this.overlayFps,
    required this.eyes,
    required this.eyesFps,
    required this.bitrate,
    required this.sound,
    required this.startMs,
    required this.endMs,
    required this.maxFps,
    required this.speed,
  });

  String sourcePath;
  String outPath;

  /// 나가는 크기 (짝수).
  int width;
  int height;

  /// 바로 선 원본에서 쓸 자리 0~1: 왼쪽, 위, 너비, 높이.
  Float64List crop;

  /// 나가는 그림에서 영상이 놓일 자리 0~1: 왼쪽, 위, 너비, 높이 (종이 테두리가 있으면 그 안쪽).
  Float64List inner;

  /// 좌우를 뒤집는다 (안드로이드 전면 카메라 파일은 거울이 아니라서).
  bool mirror;

  /// 셰이더 값: uMain.z(번들거림) · uLeft · uSkin · uFx · uGrain · uMain.w(빛번짐) 순서로 1 + 4 + 4 + 4 + 3 + 1 칸.
  Float64List params;

  PixelsMsg lut;
  PixelsMsg dodge;
  PixelsMsg tone;
  PixelsMsg stamp;
  PixelsMsg grainGray;
  PixelsMsg grainColor;

  /// 0 이면 움직이는 겹침(얼굴 효과·반짝이)이 없다. 있으면 1초에 이만큼 [VideoFlutterApi.overlayAt] 으로 묻는다.
  int overlayFps;

  /// 눈 크기 (ADR 0064): 1초에 [eyesFps] 칸, 칸마다 눈 여섯 × (가운데 x, y, 반지름, 세기). 비었으면 없음.
  /// 시각은 나가는 영상 기준이고, 끝을 넘으면 마지막 칸.
  Float64List eyes;
  int eyesFps;
  int bitrate;

  /// false 면 소리를 빼고 저장한다.
  bool sound;

  /// 원본에서 쓸 구간 (밀리초). [endMs] 0 = 끝까지.
  int startMs;
  int endMs;

  /// 1초에 이만큼까지만 (60장짜리 앨범 영상). 0 = 원본 그대로 (빠르기를 바꾼 iOS 영상은 30).
  int maxFps;

  /// 빠르기 (1 = 그대로, 2 = 두 배 빠르게). 소리는 높낮이를 지킨다. 구간([startMs]·[endMs])은 원본 시각이다.
  double speed;
}

class VideoResultMsg {
  VideoResultMsg({
    required this.path,
    required this.width,
    required this.height,
    required this.durationMs,
  });

  String path;
  int width;
  int height;
  int durationMs;
}

/// 카메라 장면 몇 장을 정한 차례대로 묶어 영상으로 (왔다갔다 찍기, ADR 0063).
class ClipMsg {
  ClipMsg({
    required this.framesPath,
    required this.outPath,
    required this.width,
    required this.height,
    required this.order,
    required this.fps,
    required this.bitrate,
  });

  /// NV12(밝기 전부 → 색 반 크기) 장면을 그대로 이어 붙인 파일. 색은 BT.709 좁은 범위.
  String framesPath;
  String outPath;

  /// 짝수.
  int width;
  int height;

  /// 보여 줄 차례 (파일 속 몇 번째 장면인지).
  Int32List order;
  int fps;
  int bitrate;
}

@HostApi()
abstract class VideoHostApi {
  /// 장면을 묶어 소리 없는 H.264 영상으로.
  @async
  VideoResultMsg clip(ClipMsg request);

  /// 한 번에 하나. 도는 중이면 `busy`, [cancel] 로 멈추면 `cancelled` 오류.
  @async
  VideoResultMsg render(VideoRenderMsg request);

  /// 굽던 것을 멈춘다. 없으면 아무 일도 없다.
  void cancel();
}

@FlutterApi()
abstract class VideoFlutterApi {
  /// 0~1.
  void onProgress(double value);

  /// [timeMs] 때의 겹침 그림 (왼쪽 반 검은 바탕, 오른쪽 반 흰 바탕).
  @async
  PixelsMsg overlayAt(int timeMs);
}

/// 영상을 훑으며 장면을 작게 줄여 차례로 넘겨 달라 (앨범 영상에서 얼굴 찾기, ADR 0065).
class VideoScanMsg {
  VideoScanMsg({
    required this.sourcePath,
    required this.startMs,
    required this.endMs,
    required this.fps,
    required this.longEdge,
  });

  String sourcePath;
  int startMs;
  int endMs;

  /// 1초에 많아야 이만큼.
  int fps;

  /// 줄인 장면의 긴 변.
  int longEdge;
}

/// 장면 하나. 파일에 담긴 방향 그대로다 — 바로 세우려면 [rotation] 만큼 시계 방향으로.
class VideoSceneMsg {
  VideoSceneMsg({
    required this.timeMs,
    required this.width,
    required this.height,
    required this.bytesPerRow,
    required this.rotation,
    required this.bgra,
    required this.bytes,
  });

  int timeMs;
  int width;
  int height;
  int bytesPerRow;

  /// 0·90·180·270.
  int rotation;

  /// true = BGRA (iOS), false = NV21 (안드로이드).
  bool bgra;
  Uint8List bytes;
}

@HostApi()
abstract class VideoScanHostApi {
  /// 넘긴 장면 수. 못 여는 파일은 `decode`.
  @async
  int scan(VideoScanMsg request);
}

@FlutterApi()
abstract class VideoScanFlutterApi {
  /// 다 보고 나서 답한다(그동안 기기는 기다린다). false = 그만.
  @async
  bool sceneAt(VideoSceneMsg scene);
}
