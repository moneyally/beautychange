# 0005. 엔진 플러그인과 Pigeon 계약

- 상태: 채택 (2026-12-20) · 일부 대체: 카메라·렌더 GPU 엔진은 [0007](0007-rust-engine-core.md) (Rust 한 벌)

## 맥락

카메라·GPU 렌더·권한·사진 저장은 네이티브 코드다. 채널 이름과 메시지 모양을 손으로 맞추면 런타임에서야 깨진다.

## 결정

- `packages/beauty_engine`을 Flutter 플러그인으로 두고 계약은 `pigeons/engine_api.dart`(Pigeon 31)에서 생성한다.
  Kotlin 은 `suspend`/`Flow`, Swift 는 `async throws`/`AsyncThrowingStream`.
- iOS 는 SwiftPM 구조(`ios/beauty_engine/Package.swift`), 최소 iOS 18. Android minSdk 29.
- 앱은 `CameraEngine`, `RenderEngine`, `MediaLibrary`, `PermissionGateway` 인터페이스만 보고,
  테스트는 `package:beauty_engine/testing.dart`의 가짜를 쓴다.
- 오류는 `EngineErrorCode` 문자열로 통일한다. 아직 없는 기능은 `unsupported`를 돌려주고 앱이 안내 문구를 보여준다.

## 결과

- 카메라·렌더 GPU 엔진이 들어오기 전에도 앱 전체 흐름을 테스트할 수 있다.
- 계약을 바꾸면 Dart·Kotlin·Swift 생성물과 `Unsupported*Host`, 가짜 엔진을 함께 바꾼다.
