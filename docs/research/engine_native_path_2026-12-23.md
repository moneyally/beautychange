<!-- 네이티브 엔진 길 조사 (S3) — 2026-12-23, 조사 에이전트 보고 원문 (웹 검색·공식 문서·저장소 확인). 숫자·라이선스는 쓰기 전에 다시 확인. -->

**S3 엔진 경로 조사 결과 (2026-12-23 기준)**

결론부터. Rust+wgpu는 **사진 편집·내보내기 엔진으로는 맞다**. 하지만 **실시간 카메라 경로로는 아직 위험하다.** 그래서 갈림길을 둘로 나누는 걸 권한다.
- **편집·내보내기**: 지금 바로 bc_engine으로 간다. Flutter 화면 연결도 필요 없고 Linux 시험 환경에서 시험할 수 있다.
- **실시간 카메라**: 0023의 Flutter 셰이더 길을 그대로 두고, 나중에 OS별 얇은 파이프라인으로 옮긴다.

S3 시험은 "화면 연결"과 "12MP 렌더"를 따로 재는 것으로 다시 짠다.

## 저장소 문서에서 바로잡을 점

`PLATFORM.md` 8절은 `flutter_wgpu_texture`에 "iOS(Metal) 사례가 있다"고 적고 있다. 지금 README로는 **macOS(Metal)·Windows·Linux·웹만 되고, iOS와 Android는 둘 다 "Soon"**(MIT, 0.2.1, 2026-03)이다. 그러니 "iOS는 확인됨"이라는 전제는 성립하지 않는다.

## (1) 선택지 비교

| 선택지 | 성숙도(2026-12) | 위험 | 공수 | 라이선스 |
|---|---|---|---|---|
| **A. Rust + wgpu** (+flutter_rust_bridge 2.12 또는 빌드 훅) | wgpu 31.0.1(2026-12-05), 몇 달마다 큰 버전이 오르며 API가 깨짐. Flutter 연결 패키지는 전부 초기 단계: `flutter_wgpu` 0.1.0(Android=SurfaceProducer, iOS=IOSurface), `nitro_webgpu` 0.0.2(8일 전, 실기기 확인은 Android Vulkan 한 대뿐, iOS 실기기는 아직) | ① GLES 기기: wgpu GL 백엔드는 SurfaceProducer 창에 EGL 스왑체인을 못 만들어 CPU로 되읽는다(nitro_webgpu 문서). ② 카메라 프레임(AHardwareBuffer YUV)을 wgpu로 가져오는 길이 공식 API에 없다. Firefox도 wgpu-hal로 직접 짜는 중(Bugzilla 2008706). ③ Mali·PowerVR 드라이버 버그 | 큼. 크로스 컴파일, CI, 연결 코드를 직접 짬 | MIT/Apache-2.0 |
| **B. C++ GPUPixel식** (GLES / Metal) | GPUPixel = **Apache-2.0**(LICENSE 파일 직접 확인), C++11, **OpenGL ES 전용**(Metal 경로 없음), 피부·얼굴 보정 포함 | iOS에서 GLES는 폐기 예정 API. 얼굴 점 모델의 라이선스가 README에 안 적혀 있어 확인 필요. 수식을 우리 것으로 갈아 끼워야 함 | 중간 | Apache-2.0 |
| **C. Flutter 셰이더 유지 + flutter_gpu** | 조각 셰이더: 안정. flutter_gpu: **"early preview, API 안정성 보장 없음"**, master 채널 권장. 외부 텍스처 공유 제안 #199224는 **어제(2026-12-22) 열렸고 일정 없이 대기 목록**에 있음 | 셰이더 제약(UBO/SSBO 없음, sampler2D만, 두 인자 `texture()`만, 부호 없는 정수·bool 없음). 12MP를 타일로 쪼개는 건 직접 해야 함. 서버에서 같은 렌더를 못 씀 | 작음(이미 있음) | BSD-3 |
| **D. OS별 네이티브** (CameraX CameraEffect+GLES/Vulkan, AVFoundation+Metal) | CameraX `CameraEffect`/`SurfaceProcessor`가 공식, 1.4부터 HDR OpenGL 미리보기 지원. Flutter iOS 외부 텍스처는 `CVMetalTextureCacheCreateTextureFromImage`로 감쌈(BGRA·NV12). 엔진 코드에 픽셀 복사 호출 없음(직접 확인). "복사 0"은 추론이고 IOSurface 기반 버퍼여야 함 | 수식이 두 벌이 됨. 0007이 거부한 이유 그대로 | 큼(두 벌) | Apache/BSD |

보충 수치:
- wgpu 기본 한도: `max_texture_dimension_2d` 8192(GLES 3.1 하위 한도는 2048), 셰이더 단계당 샘플링 텍스처 16개.
- 12MP(4000×3000)는 8192 안에 들어간다. 48MP 이상(8000×6000 넘는 것)은 타일이 필수다.
- Vulkan 규격 최소값은 4096이고, Roadmap 2022 프로파일이 8192다.
- Android Vulkan 지원(2025-11 대시보드): Vulkan 1.1이 60.5%, Vulkan 없음이 8.85%.

## (2) 권장 경로

1. **bc_engine = Rust+wgpu, 첫 목표는 "헤드리스 렌더·내보내기"로 한정한다.**
   - 하는 일: RenderPlan 실행 → 12MP 타일 → JPEG·해시.
   - 입출력은 파일 경로와 JSON뿐이라 Pigeon `RenderHostApi.export`와 맞고, Flutter 텍스처가 필요 없다.
   - 서버 재사용과 "색이 기기마다 같다"는 0007의 장점이 그대로 산다.
   - 연결은 flutter_rust_bridge 없이 Dart 빌드 훅 + `cargo` + C ABI로 충분하다. 렌더 경로는 Kotlin/Swift 호스트가 JNI/C로 부르면 된다. 이 저장소는 이미 `hooks:`를 쓴다.
2. **편집 미리보기는 2단계로 간다.**
   - Android: 호스트가 `createSurfaceProducer().getSurface()` → `ANativeWindow`를 wgpu Vulkan 서피스로 연다(nitro_webgpu 방식).
   - iOS: IOSurface 기반 CVPixelBuffer를 MTLTexture로 바꿔 wgpu `create_texture_from_hal`로 쓴다.
   - **Flutter가 GLES로 돌고 있는 기기에서는 지금의 Dart 실시간 렌더러로 떨어뜨린다.** 3.50이 나쁜 Vulkan 드라이버를 GLES로 내리기 때문(#193875, PowerVR B-시리즈 차단 #191808)이고, wgpu도 같은 판단을 따라야 한다.
3. **카메라는 0023을 유지한다.** 성능이 모자라면 D(CameraX SurfaceProcessor와 Metal)로 가되, **셰이더 원본을 WGSL 하나로 두고 naga로 GLSL ES·MSL을 뽑는다**. 그러면 "수식 원본 하나" 원칙을 지킬 수 있다. Flutter 런타임 셰이더는 UBO를 못 쓰므로 naga 출력을 그대로 넣을 수는 없고, Dart/GLSL 쪽은 계속 대조용으로 둔다.
4. **flutter_gpu는 지켜보기만 한다.** #199224(`wrapNativeTexture`)가 들어오면 C 경로가 다시 유력해진다.

## 시험 계획 (S3를 S3a·S3b로 나눔)

**기기 없이 Linux 시험 환경에서 할 수 있는 것 (S3a, 약 3~4일)**
- `bc_engine` 크레이트를 헤드리스 wgpu(Vulkan lavapipe)로 돌린다.
  - wgpu 자체 CI와 nitro_webgpu CI가 lavapipe에서 돈다.
  - 이 컨테이너에는 `libvulkan.so.1`만 있고 ICD가 없다. `mesa-vulkan-drivers`가 필요하다.
- 골든 이미지 대조:
  - 같은 고정 시험 사진과 RenderPlan(LUT 4면체 보간, 색 행렬, `live_tone.frag` 톤·피부)을 엔진과 Dart `toneOf`/`skinOf`/`Lut3D.sample`로 각각 렌더한다.
  - 평균 차이와 최대 ΔE 기준을 둔다. 엔진 수식을 일부러 망가뜨리면 시험이 실패하는지(뮤테이션)도 확인한다.
- 계획 해시가 `edit_core RenderPlan.hash`와 같은지 확인한다.
- 12MP·48MP 타일 처리의 메모리 상한(400MB)을 잰다. lavapipe 속도는 참고만 한다.
- `cargo ndk`(arm64-v8a)와 `aarch64-apple-ios` 크로스 빌드가 되는지 확인한다.
- macOS 실행기(Metal)와 Android 에뮬레이터(Vulkan)에서 SurfaceProducer 연결 통합 시험을 하고 화면을 캡처한다. iOS 시뮬레이터에서 IOSurface 경로도 본다.

**실기기가 필요한 것 (S3b, 약 2일)**
- 중급 Android(Mali·Adreno 각 1대)와 iPhone에서:
  - 12MP 내보내기 시간(목표 2초)
  - 미리보기 슬라이더 지연(목표 16ms)
  - 발열
- Vulkan 차단 목록 기기(Flutter가 GLES로 도는 기기)에서 Dart 렌더러로 떨어지는지.
- MediaTek 하드웨어 버퍼 stride 깨짐(#193551) 재현 여부.
- 카메라 30fps 실측(0023의 미확인 항목들).

## (3) Flutter 3.24~3.50에서 관련 있는 변경

- **SurfaceProducer**: 3.24에서 처음 쓸 수 있게 됨. 3.27에서 `onSurfaceCreated`가 `onSurfaceAvailable`로 바뀌고 `handlesCropAndRotation`이 추가됨. 3.29에서 `onSurfaceDestroyed`가 `onSurfaceCleanup`으로 바뀜(이제 그리기 멈춤이 무효화보다 먼저 옴). Android 10(API 29) 이상은 HardwareBuffer 기반으로 Vulkan과 맞춰짐.
- **Impeller·Vulkan 외부 텍스처**:
  - 3.50: AHB 텍스처 소멸자 수정(#189666), RegisterExternalTexture 경쟁 조건 제거(#192951), 2D 텍스처 배열(#188778), `ImageFilter.shader`에 filterQuality 지원(#188544).
  - 최근 PR: Vulkan에서 SurfaceTexture를 GL 중간 단계로 복사하던 흰 화면 깜빡임 수정(#197801/#197802). 옛 `createSurfaceTexture`는 복사가 끼므로 쓰지 말 것.
- **조각 셰이더**: 3.44에서 이름으로 uniform을 붙이는 `getUniformFloat`, 3.50에서 텍스처 샘플러와 early return이 같이 있으면 컴파일 경고(#191969). GLES 텍스처 단위 한도 검사 강화(#189332).
- **camera_android_camerax** 0.7.6+4: NV21 스트림, `MediaSettings.fps`, Impeller 전면 거울 수정.

## 출처
- https://github.com/flowsai/flutter_wgpu_texture/ · https://pub.dev/packages/flutter_wgpu · https://pub.dev/packages/nitro_webgpu · https://crates.io/crates/wgpu
- https://docs.rs/wgpu-types/latest/wgpu_types/struct.Limits.html · https://bugzilla.mozilla.org/show_bug.cgi?id=2008706 · https://bugzilla.mozilla.org/show_bug.cgi?id=2073910
- https://github.com/pixpark/gpupixel · https://raw.githubusercontent.com/pixpark/gpupixel/main/LICENSE
- https://github.com/flutter/flutter/blob/main/docs/engine/impeller/Flutter-GPU.md · https://github.com/flutter/flutter/issues/199224 · https://github.com/flutter/flutter/issues/194142 · https://github.com/flutter/flutter/issues/192059
- https://docs.flutter.dev/ui/design/graphics/fragment-shaders · https://docs.flutter.dev/release/breaking-changes/android-surface-plugins · https://docs.flutter.dev/release/release-notes/release-notes-3.50.0 · https://flutter.dev/blog/whats-new-in-flutter-3-44
- https://flutter.googlesource.com/mirrors/engine/+/HEAD/shell/platform/darwin/graphics/FlutterDarwinExternalTextureMetal.mm · https://github.com/flutter/flutter/issues/193551 · https://github.com/flutter/flutter/pull/197802
- https://developer.android.com/reference/androidx/camera/core/CameraEffect · https://pub.dev/packages/camera_android_camerax/changelog · https://developer.android.com/about/dashboards · https://docs.vulkan.org/spec/latest/appendices/roadmap.html · https://pub.dev/packages/flutter_rust_bridge

## 확인 못 한 것
- GPUPixel 얼굴 점 모델의 라이선스
- Impeller 조각 셰이더의 샘플러 개수 상한 숫자
- 실제 상용 뷰티 앱이 Rust+wgpu를 쓴 사례(못 찾음)
- 12MP 렌더 실측값
