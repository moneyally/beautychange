# 뷰티체인지 — 작업 규칙

이 저장소에서 일하는 사람(과 Claude)이 지키는 규칙이다. 어기면 리뷰에서 되돌린다.
제품 설계의 원본은 Claude Doc **「뷰티체인지 앱 설계서」**
(https://claude.ai/artifact/HarjRx2qcDHT7CMrTGEkK5)이고, 코드에서 장 번호(예: "설계서 19.5")로 가리킨다.
설계서와 코드가 다르면 멋대로 맞추지 말고 둘 중 무엇이 맞는지 정한 뒤 둘 다 고친다.

**세션이 바뀌면 `docs/HANDOFF.md`(지금 상태·다음 할 일)부터 읽는다.** 단계·끝 조건은 `docs/ROADMAP.md`, 앱·엔진·서버 구조는 `docs/architecture/PLATFORM.md`.

## 0. 이 제품이 지키는 것

- **MVP 가 아니라 출시 제품의 기반이다.** 임시 화면, 눌러도 아무 일 없는 버튼, "준비 중" 문구,
  가짜 데이터를 넣지 않는다. 아직 못 만든 기능은 **보이지 않게** 하고(예: `editorSupports`,
  `AccountService.signedIn`), 코드 주석과 설계서에 남은 일을 적는다.
- **AI 가 찍어낸 앱처럼 보이면 실패다.** 문구는 사람이 쓴 말투(20장 규칙), 화면은 토큰으로만 꾸미고,
  같은 동작은 모든 화면에서 같게 한다(두 번 탭 = 기본값, 길게 누름 = 원본 비교).
- **만들고 땡이 아니다 (오너 규칙 2026-12-25).** 화면·효과·그림은 ① 만들고 ② 크게 띄워 보고 ③ 15살 여자애 눈으로
  일부러 트집을 잡아 적고 ④ 고친다. 두세 번 돌고 나서만 "됐다"고 한다. 끝까지 별로면 뺀다. 뺀 것과 아직 별로인 것도 같이 말한다.
- **최신 기기 기준.** Android minSdk 29 / target·compile 37, iOS 18.0 이상.
  OS 새 버전의 권한·정책은 추측하지 말고 **웹 검색으로 공식 문서를 확인**한다.
- **얼굴을 평가하지 않는다.** "결점", "완벽한 얼굴" 같은 말, 체형 평가, 특정 얼굴형을 정답으로 두는 기본값을 쓰지 않는다.

- **어느 화면이든 뒤로 간다.** 아이폰 왼쪽 끝 밀기 · 안드로이드 폰 뒤로 가기 · 왼쪽 위 버튼 셋 다. 고치던 것이 있으면 묻는다.
  `PopScope` 를 바로 쓰지 않고 `core/widgets/back_guard.dart` 를 쓴다(PopScope 만 쓰면 아이폰은 밀어도 아무 일이 없다). 직접 만든 전환은 아이폰에서 쓰지 않는다.

## 1. 저장소 구조

```
ssot/                 단일 원본(SSOT). 사람이 고치는 곳은 여기
design/filters/       필터 색 레시피 (bc_tool lut bake 입력)
tool/                 bc_tool — 생성기·검사기·LUT 도구 (Dart CLI)
packages/edit_core/   순수 Dart 편집 코어: 도구 레지스트리, EditStack, RenderPlan, 정책, 필터·얼굴 효과 목록
packages/beauty_engine/ Flutter 플러그인: Pigeon 계약, 네이티브 권한·사진 저장, 필터 셰이더, 카메라/렌더 엔진 인터페이스
apps/mobile/          앱 (Riverpod 3, go_router 18, material_ui)
server/               API 서버 (Rust axum + PostgreSQL 18). 사진·견본은 서버 디스크에 (ADR 0043)
docs/adr/             되돌리기 어려운 결정 기록
```

pub workspace 하나(`pubspec.yaml`)로 묶여 있다. 패키지를 새로 만들면 루트 `workspace:`에 먼저 넣는다.

## 2. 명령

```bash
export PATH=/opt/flutter/bin:$PATH          # 원격 환경 기준
flutter pub get                              # 루트에서 한 번
dart run tool/bin/bc_tool.dart gen           # SSOT → 생성물
dart run tool/bin/bc_tool.dart check         # SSOT·ARB·문구·생성물 검사 (경고 허용)
dart run tool/bin/bc_tool.dart check --release   # 출시 검사 (경고도 오류)
dart run tool/bin/bc_tool.dart lut bake|verify|pack|import|identity
(cd packages/beauty_engine && dart run pigeon --input pigeons/engine_api.dart)   # 채널 계약 재생성
(cd packages/beauty_engine && tool/shaders.sh)   # 셰이더 SPIR-V·GLES·MSL 교차 컴파일 검사
```

커밋 전에 **반드시** 아래가 모두 통과해야 한다.

| 위치 | 명령 |
|---|---|
| 각 패키지 (`apps/mobile`, `packages/*`, `tool`) | `flutter analyze` → No issues |
| `packages/edit_core`, `packages/beauty_engine`, `apps/mobile` | `flutter test` |
| `tool` | `dart test` |
| 루트 | `bc_tool gen` 후 "바뀐 생성물 없음", `bc_tool check` 통과 |

## 3. SSOT 규칙 (가장 중요)

같은 사실을 두 곳에 쓰지 않는다. 원본을 고치고 `bc_tool gen`으로 나머지를 만든다.
`*.g.dart`, `bc_tool:*` 구간, `InfoPlist.strings`, `values*/strings.xml`은 **직접 고치지 않는다**
(`check`가 생성물과 원본이 다르면 막는다).

| 사실 | 원본 | 생성물 |
|---|---|---|
| 편집 도구·카테고리·렌더 단계·값 정의 | `ssot/tools.yaml` | `edit_core/.../gen/tools.g.dart`, 앱 `labels.g.dart` |
| 필터 목록·강도·피부 보호 | `ssot/filters.yaml` | `edit_core/.../gen/filters.g.dart` |
| 필터 색 | `design/filters/{id}.yaml` 또는 `.cube` | `design/filters/luts/{id}_v{n}.png` (검사 기준, + sha256 은 filters.yaml) · 앱엔 레시피만 `edit_core/.../gen/lut_recipes.g.dart` (폰이 굽는다, ADR 0078) |
| 얼굴 효과 (ADR 0062) | 이름·묶음·무료/PRO `ssot/face_effects.yaml`, 그림 값 `design/effects/{id}.json` | `edit_core/.../gen/face_effects.g.dart`, `labels.g.dart`, `camera/fx/recipes.g.dart` |
| 권한·OS 권한 문구 | `ssot/permissions.yaml` | Manifest·Info.plist 구간, `InfoPlist.strings`, Kotlin 권한 표, `PermissionKind`, `permission_copy.g.dart` |
| 앱 이름·언어·법적 고지 주소 | `ssot/app.yaml` | `InfoPlist.strings`, `strings.xml`, `app_links.g.dart` |
| 분석 이벤트 | `ssot/tracking_plan.yaml` | `events.g.dart` (타입 있는 함수만 쓴다) |
| 원격 설정 키·기본값 | `ssot/remote_config.yaml` | `remote_config.g.dart` |
| 상품·이용 권한 | `ssot/entitlements.yaml` | `products.g.dart` |
| 색·간격·글자·모션 | `ssot/design_tokens.json` | `tokens.g.dart` |
| 성능·필터 승인·접근성·문구 기준 | `ssot/quality_gates.yaml` | 검사기와 테스트가 읽는다 |
| 카메라 묶음 (ADR 0045) | `ssot/cameras.yaml` | `edit_core/.../gen/cameras.g.dart`, `camera_labels.g.dart` |
| 견본 사진·출처·허락 (ADR 0043) | `ssot/samples.yaml` | `samples.g.dart` (서버로는 `bc_tool samples push`) |
| AI 템플릿 | `ssot/ai_templates.yaml` | `edit_core/.../gen/ai_templates.g.dart` |
| 꾸미기 재료 (글꼴·스티커·색) | `ssot/decor.yaml` | `edit_core/.../gen/decor.g.dart` |
| 콜라주 틀 (ADR 0049) | `ssot/collages.yaml` | `edit_core/.../gen/collages.g.dart`, `collage_labels.g.dart` |
| 증명사진 규격 | `ssot/id_photos.yaml` | `edit_core/.../gen/id_photos.g.dart` |
| 화면 약속 (약관·방침과 맞는지) | `ssot/promises.yaml` | `check` 가 읽는다 |
| 화면 문구 | `apps/mobile/lib/l10n/app_ko.arb` (템플릿) | gen-l10n |

- 숫자 상수(강도 기본값, 스와이프 임계값, 화질 상한)를 코드에 다시 쓰지 않는다. 생성 상수나 원격 설정을 쓴다.
- 도구 id·필터 id·이벤트 이름은 **바꾸지 않는다**(저장된 프로젝트·분석 데이터가 깨진다). 바꿔야 하면
  `EditStack` 마이그레이션(`schemaVersion`)을 같이 추가한다.
- 새 값 이름이나 선택지를 tools.yaml 에 넣으면 `param<Name>` / `paramValue<Value>` ARB 키가 필요하다.
  권한을 넣으면 `permKind<Id>`가 필요하다. `check`가 빠진 키를 알려준다.

## 4. 문구 규칙 (설계서 20장)

- 모든 화면 문자열은 ARB 에서 온다. 위젯에 한글·영어 문자열을 직접 쓰지 않는다.
  예외는 상표가 아닌 고정 기호(`PRO`, `3:4`, 숫자)뿐이다.
- `app_ko.arb`가 템플릿이다. 새 키에는 `@key.description`을 단다. `app_en.arb`에는 `@` 메타데이터를 넣지 않는다.
- 해요체. "~습니다", "~하시겠습니까", 사물 높임("되셨어요")을 쓰지 않는다.
- 느낌표·이모지 금지. 과장·압박("최고의", "지금 바로", "마지막 기회") 금지.
- 기술 용어(LUT, HSL, 렌더링, 인페인팅)를 화면에 쓰지 않는다.
- 다른 서비스 이름(인스타, VSCO, 필터명 Clarendon 등)을 쓰지 않는다. 공유 대상 이름(`share*`)만 예외.
- 길이: 버튼·허용 12자, 제목 20자, 토스트 24자 (키 접미사로 검사).
- 오류 문구는 무엇이 안 됐는지 + 할 수 있는 일을 말한다. 사용자를 탓하지 않는다.
- 금지어·길이는 `quality_gates.yaml copy`가 원본이고 `bc_tool check`가 검사한다.

## 5. 앱 코드 규칙 (`apps/mobile`)

- 상태: Riverpod 3. 엔진·저장소·결제·분석은 모두 Provider 로 받아 테스트에서 override 한다.
  화면이 `PigeonCameraEngine()` 같은 구현을 직접 만들지 않는다.
- `Notifier.onDispose` 안에서는 `ref`를 쓸 수 없다. 필요한 객체는 `build()`에서 미리 잡아 둔다.
- 경로는 `Routes` 상수와 도우미(`cameraWith`, `editorWith`, `paywallFor`)로만 만든다.
- 색·간격·반경·모션은 `BcSpace`, `BcRadius`, `BcSize`, `BcMotion`, `BcTheme.of(context)`만 쓴다.
  예외: 카메라 화면은 항상 검은 배경 위 흰 글자(사진 색을 해치지 않게).
- 터치 영역 48dp 이상, 아이콘 버튼에는 `tooltip`(= 접근성 라벨)을 단다.
- 권한은 `ensurePermission(context, ref, kind)`로만 묻는다: 사전 안내 → 시스템 창 → 영구 거부 시 설정 안내.
  방금 거부한 직후에 설정 안내를 또 띄우지 않는다.
- 분석은 `Analytics`의 생성 함수만 쓴다. 사진·얼굴·경로·파일명은 이벤트에 넣지 않는다.
- 결제: 가격은 스토어가 준 `priceString`만 보여준다. 체험이 있으면 결제 버튼 위에 종료일·금액을 적는다.
  RevenueCat 키는 `--dart-define=REVENUECAT_IOS_KEY=… / REVENUECAT_ANDROID_KEY=…`로만 넣는다.
- 저장(내보내기)은 `PaywallGate.export` 판정 → 엔진 export → 보관함 저장 순서다.
  보관함에 못 넣었으면 "저장했어요"를 띄우지 않는다.
- Dart 3.14 문법: 생성자는 `new(...)` / `factory name(...)`(린트 `unnecessary_type_name_in_constructor`).
  `dart fix --apply`가 바꿔 준다. 생성 코드와 Pigeon 정의는 예전 문법이며 린트에서 뺀다.

## 6. 편집 코어 규칙 (`packages/edit_core`)

- 순수 Dart. Flutter·플랫폼 코드를 import 하지 않는다.
- 편집은 비파괴: `EditStack`(op 목록 + cursor) → `RenderPlan.build()`가 고정 단계 순서로 정렬하고
  정책(어린 사용자 얼굴형 상한, 안경 착용 얼굴의 눈 크기 상한)을 적용한다.
  미리보기·내보내기·해시·이용 권한 판정이 모두 **같은 계획 하나**를 본다.
- `RenderPlan.hash`는 정규화 JSON 의 sha256 이다. 엔진이 다른 해시를 돌려주면 저장 실패로 본다.
- 새 규칙에는 테스트를 먼저 쓴다. 테스트 이름은 한국어 문장으로 동작을 적는다.

## 7. 엔진 플러그인 규칙 (`packages/beauty_engine`)

- 채널 계약의 원본은 `pigeons/engine_api.dart`. 생성된 `*.g.dart / .g.kt / .g.swift`는 고치지 않는다.
- 앱에는 `*Msg` 타입을 내보내지 않는다. `lib/beauty_engine.dart`가 내보내는 인터페이스만 쓴다.
- 네이티브 오류 코드는 `EngineErrorCode`와 같은 문자열을 쓴다(`unsupported`, `cameraInUse`, `gpuLost`…).
  플러그인이 없으면(`channel-error`) `unsupported`로 본다 → 앱은 `errorEngineUnavailable`을 보여준다.
- 지금 실제 구현: 권한(Android·iOS), 사진 보관함 저장·읽기(MediaStore·PhotoKit, ADR 0013), 동영상 굽기(Media3·Metal, ADR 0048).
  카메라·렌더 GPU 엔진은 `Unsupported*Host`가 `unsupported`를 돌려준다. 구현할 때 이 클래스를 바꾼다.
  그 사이 앱이 대신 그린다: Flutter 실시간 렌더러(ADR 0016)·실시간 카메라(ADR 0023).
- 필터 수식은 같아야 한다: `packages/edit_core/lib/src/lut/recipe.dart`(굽기·검사, 폰에서도 이걸로 굽는다), 앱 `features/editor/live/live_math.dart`·
  `live_color.dart`(Dart), 앱 `shaders/live_camera.frag`·`live_tone.frag`(GLSL, 실제로 앱에 실림). 하나를 고치면 다 고치고
  `lut verify`와 `packages/beauty_engine/tool/video_shader.sh`(동영상 저장 셰이더, ADR 0048)를 다시 돌린다. `packages/beauty_engine/shaders/filter.frag` 는 네이티브 엔진용으로 남겨 둔 것(지금 앱에 안 실림).
- 권한 선언의 원본은 `ssot/permissions.yaml` 하나다. `never` 목록(위치, `QUERY_ALL_PACKAGES`, 연락처,
  Face ID 등)이 매니페스트·Info.plist 에 나타나면 `check`가 실패한다. 사진 저장은 Android 10+ 에서
  MediaStore 로 권한 없이, iOS 에서는 추가 전용 권한(`photosAdd`)으로만 한다.

## 8. 카메라·필터·얼굴 효과 규칙 (설계서 4장, 19장)

- **가장 큰 화소가 기본** (ADR 0073). 기본은 기기 사진(`platformPhoto`, 셔터음은 기기가 정한다 — 처음 찍을 때까지
  "기기 설정에 따라 셔터음이 날 수 있어요"를 보여준다). 소리 없이 찍기(`silentFrame`, 장면 저장 = 사진이 작다)는 '소리 끔'을 켤 때만.
  한국·일본 등에서 OS 가 셔터음을 강제하는 경로를 우회하는 코드를 넣지 않는다 (고화소 사진을 소리 없이 찍는 길은 만들지 않는다).
- 스와이프: 왼쪽 = 다음, 오른쪽 = 이전, 순환 없음, 끝에서 고무줄. 화면 가장자리 24dp 에서 시작한 제스처는
  시스템 뒤로 가기에 양보한다. 판정은 `FilterSwipeTracker`(edit_core)만 한다. 임계값은 원격 설정.
- 필터 강도는 필터별·렌즈별로 기억한다. 전면 기본값 = 후면 × `front_scale`.
- 필터는 33³ LUT 를 16비트 PNG 로 굽고, 승인 기준(`quality_gates.yaml filters`)을 `lut verify`로 잰다.
  피부 보호(`skin_protect`)는 런타임에 OkLCh 로 적용한다. 흑백·톤 필터는 0.
- 필터 이름은 일반 명사로 짓는다. 다른 앱의 필터 이름을 따라 쓰지 않는다.
- 얼굴 효과: 코드에 효과 이름을 쓰지 않는다. 재료(뿌리기·보석·볼터치·그림·안경)와 값만으로 만든다(ADR 0062, 스킬 `effect-factory`).
  실제 안경이 감지되면 가상 안경을 끈다(`CameraController._onEvent`).

## 9. 보안·개인정보

- 저장소에 넣지 않는다: 키스토어(`*.jks`, `*.keystore`), `key.properties`, `google-services.json`,
  `GoogleService-Info.plist`, `.env*`, API 키. `.gitignore`가 막지만 커밋 전에 `git diff --cached`를 본다.
- 사진·얼굴 데이터는 기기 밖으로 보내지 않는다. AI 기능만 예외이며 동의(`aiConsent*`) 후, 24시간 안 삭제.
- 저장할 때 위치 정보는 기본으로 지운다(`keepLocation=false`).
- 로그·분석·오류 보고에 파일 경로와 사진 정보를 남기지 않는다.

## 10. 막혔을 때

- 라이브러리·OS·스토어 정책을 기억으로 답하지 않는다. **반드시 웹 검색**으로 공식 문서·릴리스 노트를 확인하고,
  확인한 출처를 커밋 메시지나 ADR 에 남긴다.
- 원격 환경에서 Android 빌드는 된다(2026-12-22, 방법은 `docs/HANDOFF.md` 환경 메모). 에뮬레이터는 KVM 이 없어 못 띄우고, iOS 빌드는 맥이 필요하다
  → 둘 다 GitHub Actions `.github/workflows/device.yml` 이 대신 한다(`apps/mobile/integration_test/device_test.dart`).
  그래서 실제 권한 창·카메라·로그인 창은 실제 기기에서 확인하고, 여기서는 분석·시험·Android 빌드·셰이더 교차 컴파일까지 확인한다.
- 확인하지 못한 사실은 설계서 23장 "미확인 목록"에 적는다. 확인된 척하지 않는다.

## 11. Git

- 작업 브랜치에서만 커밋한다. 커밋 메시지는 한국어, 첫 줄은 무엇을 했는지, 본문은 왜·무엇이 바뀌는지.
- 한 커밋은 한 가지 이유로 묶는다(SSOT 변경 / 엔진 / 앱 화면 / 문서).
- 생성물은 원본과 같은 커밋에 넣는다.
- 되돌리기 어려운 결정(저장 형식, 채널 계약, 권한, 결제 구조)은 `docs/adr/`에 기록한다.

## 12. 보고 체계 (HANDOFF)

- 작업 단위 하나(로드맵 단계 안의 한 덩어리)가 끝날 때마다 `docs/HANDOFF.md`의 '지금'·'다음'을 고치고 '기록'에 한 줄 더한다. **같은 커밋에 넣는다.**
- 오너에게 보고는 한국어로: 무엇을 했나 · 무엇을 확인했나(돌린 시험·검사 이름) · 무엇을 못 했나(미확인·막힌 것) · 다음 할 일 · 오너가 정할 것.
- '완료'는 실제로 돌려 본 것만. 이 환경에서 못 돌린 검사(Flutter·네이티브 빌드)는 '미확인'으로 적는다.
- 단계를 넘길 때는 `docs/ROADMAP.md`의 끝 조건을 하나씩 확인하고 HANDOFF 에 적는다.
- 되돌리기 어려운 결정이 생기면 ADR 을 먼저 쓰고, HANDOFF '오너가 정할 것'에 올린다.

