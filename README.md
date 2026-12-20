# 뷰티체인지

찍고, 바로 예쁘게. 티 나지 않게 내 얼굴 그대로 다듬는 카메라·사진 편집 앱 (Android 10+, iOS 18+).

- 제품 설계: Claude Doc 「뷰티체인지 앱 설계서」
- 작업 규칙: [CLAUDE.md](CLAUDE.md) — 코드를 고치기 전에 먼저 읽는다
- 결정 기록: [docs/adr](docs/adr/README.md)

## 구성

| 경로 | 내용 |
|---|---|
| `ssot/` | 도구·필터·얼굴 효과·권한·문구 기준·이벤트·원격 설정·상품·디자인 토큰의 단일 원본 |
| `design/filters/` | 필터 색 레시피 |
| `tool/` | `bc_tool`: 생성기, 검사기, LUT 굽기·검사 |
| `packages/edit_core/` | 편집 코어 (순수 Dart) |
| `packages/beauty_engine/` | 엔진 플러그인 (Pigeon, Kotlin, Swift, 셰이더) |
| `apps/mobile/` | Flutter 앱 |

## 시작

```bash
flutter pub get
dart run tool/bin/bc_tool.dart gen
dart run tool/bin/bc_tool.dart check
cd apps/mobile && flutter test
```

결제 키는 빌드할 때만 넣는다.

```bash
flutter run --dart-define=REVENUECAT_IOS_KEY=... --dart-define=REVENUECAT_ANDROID_KEY=...
```

키 없이 실행하면 결제 화면이 상품을 불러오지 못했다고 안내한다.
