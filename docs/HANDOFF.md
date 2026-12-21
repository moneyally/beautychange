# HANDOFF — 지금 상태 (세션이 바뀌면 이것부터)

**규칙:** 작업 단위 하나가 끝날 때마다 이 파일을 고치고 같은 커밋에 넣는다. 맨 위 '지금'·'다음'은 항상 최신으로, 지난 일은 아래 기록에 한 줄.
보고는 한국어, '완료'는 시험·검사를 실제로 돌려 확인한 것만. 못 돌린 건 '미확인'으로 적는다.

## 지금 (2026-12-20)

- 단계: **S2 바닥 고치기 — 진행 중** (앱 버그 8개 고침, 남은 것: 5·6·11번 + 피부 검사). 정책 문서·가격은 초안 완료.
- 카메라 사진 격자 붙음 (ADR 0013). **네이티브(Kotlin·Swift) 코드는 이 환경에서 빌드 못 함 → 실제 기기에서 확인 필요.**
- **AI 템플릿**: 서버(ADR 0014, OpenAI 이미지 편집·크레딧·작업 줄·암호화 보관) + 앱(템플릿 탭 AI 묶음 → 사진 칸 → 만드는 중 격자·안개 → 결과 저장·공유 → AI 보관함). 앱은 `--dart-define=BC_API_URL=…` 이 있을 때만 AI 가 보인다. 실제 OpenAI 호출·실제 기기 공유는 미확인.
- 브랜치: `claude/determined-gauss-1hiyed`
- 앱은 화면·편집 코어·SSOT·권한·보관함 저장까지 있고, **카메라·렌더 엔진은 없음**(`Unsupported*Host`). 실제 사진 편집은 아직 안 됨.

## 다음 할 일 (순서대로)

0. **오너 요청 이어서**: 디자인 손질 — 템플릿 표지 6장 붙음(마켓 모양). 남은 그림: 표지 `cherry_blossom`·`christmas_knit` 2장, 홈·처음·결제 위쪽 사진(`docs/assets/IMAGE_PROMPTS.md`). 받으면 `apps/mobile/assets/ai_covers/<id>.webp`(768×1152, 200KB 안)로 줄여 `ssot/ai_templates.yaml cover:` 한 줄. 그다음 크레딧 구매 → 서버 지급(RevenueCat 웹훅).
1. **S2 남은 것**: 6번(카메라, Dart) → 5번(안드로이드 권한, Kotlin — 여기선 빌드 못 함, 코드·Dart 시험까지) → 피부 검사 강화 → 11번은 S4 엔진에서.
2. **S3 엔진 시험**: 실제 기기 필요 (오너 폰 또는 로컬 PC).
3. 서버 다음 할 일(S6 에서): 계정·RevenueCat 웹훅·크레딧 원장 함수, openapi → Dart 클라이언트 생성을 `bc_tool` 에 연결.

## S1 끝 조건 확인 (2026-12-20)

- [x] `server/` Rust 워크스페이스 `bc_api` (axum 0.8 · sqlx 0.9 · tokio), 모듈 경계 주석
- [x] PostgreSQL 18 에서 `migrations/0001_init.sql` 적용 (표 8개, uuidv7 기본값, 원장 idem_key, 이벤트 파티션)
- [x] `openapi.yaml` + `GET /v1/health` (DB 상태·스키마 번호, 죽으면 503·내부 내용 안 샘)
- [x] 작업 줄 `jobs::PgQueue` (SKIP LOCKED + 임대 + 재시도 + 늦은 보고 무시)
- [x] 시험 10개 통과 (`cargo test`, PostgreSQL 18.7), 뮤테이션 4개 잡힘(잠금·늦은 보고·uuidv7·중복 결제)
- [x] 실행 파일을 실제 DB 에 붙여 `/v1/health` 응답 확인
- [x] `cargo fmt`·`cargo clippy --all-targets` 경고 0
- [ ] **미확인**: Docker 이미지 빌드·compose 기동 — 이 환경에서 Docker Hub 가 `rust:1.97-bookworm` 받기를 429(요청 너무 많음)로 거절. 다음 세션이나 서버에서 `docker compose up --build` 로 확인할 것

## 오너가 정할 것

- **정책 문서 빈칸** (`docs/legal/README.md` '공개 전 채울 것'): 상호·대표자·주소·사업자등록번호·통신판매업 신고번호·이메일·전화·보호책임자·시행일.
- **정책 페이지 올릴 곳**: `site/legal/` 을 GitHub Pages 나 우리 서버에 올리고 주소를 `ssot/app.yaml links` 에. (Apple·Google 제출에 필수)
- **AI 처리 업체**: OpenAI 로 정함(소담 서버 키를 서버 `.env` 에만). OpenAI 는 남용 감시로 최대 30일 보관 → 방침·동의 문구에 그대로 적었음. 보관 0 승인(ZDR)을 받으면 문구를 줄인다.
- **링크로 공유**: 결과를 링크로 보내면 서버 보관(기본 24시간, `BC_AI_RETENTION_HOURS`)보다 오래 살아야 해서 약속과 부딪힌다. 지금은 사진 파일을 앱으로 바로 보내기만 한다. 링크가 필요하면 보관 시간·방침을 같이 정해야 함.
- **새 기기 무료 크레딧** `BC_FREE_CREDITS` (지금 0) · **결과 보관 시간** (지금 24시간).
- PRO 매달 크레딧: 제안 10개 (`docs/pricing.md`). 가격은 확정함.

## 알려진 버그 (2026-12-20 검토) — ✅ 는 고침, 시험·뮤테이션 있음

1. ✅ 저장할 때 마지막 편집이 날아감 — `editor_controller.dart` save 가 applyTool 전 프로젝트로 덮어씀
2. ✅ PRO 결제 뒤 워터마크 없이 다시 저장 불가 — 계획 해시에 워터마크·해상도가 없음
3. ✅ 보관함에 못 넣었는데 '이미 저장됨' — `exportedHash` 를 보관함 실패에도 기록
4. ✅ AI 도구를 거치면 PRO 효과가 결제 검사에서 빠짐 — `render_plan.dart` bakedIntoAiResult
5. 안드로이드 '영구 거부' 오판 → 권한 창이 안 뜸 — `PermissionHost.kt` + 백업 복원
6. (반만 ✅: 편집으로 갈 때 카메라 끄고 돌아오면 켬) 카메라가 편집 화면 뒤에서 켜진 채, 권한 창 뒤 두 번 열림 — `camera_page.dart`·`camera_controller.dart`
7. ✅ 온보딩 뒤 편집 화면 X 오류·뒤로가기로 앱 종료 — `context.go` 뒤 `pop`
8. ✅ 프로젝트 지워도 사진 파일이 남음 — `project_repository.dart`
9. ✅ 결제 화면에 크레딧 혜택 표시, 실제 지급 0 — `billing_service.dart`
10. ✅ 체험 문구가 체험 자격을 안 봄 — `paywall_page.dart`
11. 셰이더 `pow` 음수(NaN)·GLES/Metal 위아래 뒤집힘 — `filter.frag`·`fullscreen.vert` (0007 로 엔진이 바뀌면 엔진 쪽에서 해결)

+ 피부 검사: `skin_protect: 100` 필터는 어떤 색이든 통과, 예외 27개가 '떨어질 것들'과 같음 — `tool/lib/src/lut/verify.dart`

## 환경 메모

- 이 원격 환경엔 Flutter 가 기본으로 없음 → `git clone --depth 1 -b stable https://github.com/flutter/flutter /opt/flutter` 로 깔면 됨 (3.50.3 확인, 디스크 2GB↑ 필요). 깔면 앱·엔진 분석·시험 다 돌아감.
- `dl.google.com` 막힘 → 안드로이드 빌드 불가. 네이티브 빌드는 로컬 기기에서.

## 기록

- 2026-12-21 템플릿 탭 **마켓 모양**(오너 '클링처럼'): 오너가 만든 표지 6장 → `assets/ai_covers/*.webp`, SSOT `cover`(경로는 `<id>.webp` 하나만, check 가 파일·WebP·200KB·pubspec 검사, 표지 없으면 개발 경고·출시 오류). '전체' = 묶음마다 옆으로 넘기는 표지 줄 + 모두 보기, 묶음 고르면 2열. 템플릿 화면 맨 위 예시 사진 + '예시' 표시. 프롬프트를 표지 장면에 맞춤(야경 뒤돌아보기·카페 턱 괴기·커플 노을 공원 셀카·포토부스 한 장 — '네 컷'은 표지가 한 장이라 이름도 '분홍 포토부스'로). 시험 mobile 148·tool 26·edit_core 59·서버 31 통과(서버는 PG16 + uuidv7 대체 함수로 — PG18 아님), 뮤테이션 7개 잡힘. 실기기 미확인.

- 2026-12-21 앱 아이콘 **A 손거울+렌즈 확정**(B 셔터안은 make_icons.py 에 남김): 오너가 고른 손거울+렌즈 그림을 같은 비율로 깔끔한 도형으로 다시 그림(`design/brand/make_icons.py`) → iOS AppIcon 세트·안드로이드 적응형(앞·배경·테마 단색)·스토어 512. 실기기 모양 미확인.

- 2026-12-21 디자인 1단계: 앱 글꼴 Pretendard(SSOT font + 생성 BcFont + check), 고른 탭 아이콘이 흰 알약에 가려 안 보이던 것 고침(secondaryContainer), 한국어 화면 캡처 도구(`test_shots/`), 그림 주문서. 시험 mobile 142 통과.

- 2026-12-20 인스타식 카메라 (ADR 0015): 왼쪽 세로 도구 줄(닫기·보정·얼굴 효과·타이머·비율·구도 선), 아래 [최근 사진][필터 띠+셔터][전환]. 띠를 밀면 필터, 화면을 밀면 띠가 따라옴, 셔터 위에서 밀어도 띠가 움직임. 두 손가락 확대(렌즈 최대 배율에서 멈춤·배율 표시 누르면 1배·한 손가락 먼저 떼도 안 튐), 탭 초점 링, 구도 선 기억. 엔진 계약 setZoom·setFocusPoint·maxZoom(네이티브는 아직 unsupported). 시험 camera 20개 포함 전체 통과, 뮤테이션 14개 잡힘(2개는 프레임워크가 겹쳐 막는 안전장치). 실기기 확대·초점 미확인.

- 2026-12-20 빨간 오류 화면 전수 점검: `test/screen_sweep_test.dart` 가 화면 16개를 작은 폰·큰 글씨(quality_gates font_scale_max_supported)·큰 폰에서 열고 눌리는 것을 하나씩 다 누른 뒤 닫는다(ErrorWidget·칸 넘침·예외 0이어야 통과). 찾아 고친 것: 온보딩·결제·프로젝트 칸·사진 격자 머리·AI 사진 칸·공유 바로가기 줄이 큰 글씨에서 넘침, 알림·링크로 바로 연 화면에서 닫기를 누르면 GoError(`popOrHome`). 시험 mobile 131 통과, 되돌림 뮤테이션 8개 잡힘.

- 2026-12-20 AI 템플릿 앱: 템플릿 탭 AI 묶음(묶음 칩·2열 카드·크레딧/인원 표시, 서버 주소 있는 빌드만) → 사진 칸(한 번에 여러 장 고르기)·다른 사람 동의·더 적기 칸(120자에서 막힘)·장 수 → 처음이면 사진 전송 동의 → 만드는 중(격자 물결+안개, 동작 줄이기면 멈춤, 2초마다 묻기, 나가도 보관함이 이어 받음) → 결과(넘겨 고르기·사진첩 저장·깔린 앱 바로가기 카카오톡·텔레그램·문자·WhatsApp·Messenger·Instagram DM + 시스템 공유) · AI 보관함 · 설정에 동의 끄기. 엔진 ShareHostApi(Android FileProvider·iOS 공유 창). 고침: 긴 본문 시트가 작은 화면에서 넘쳐 버튼이 잘리던 것(`bc_sheet` 스크롤). 시험 mobile 83·engine 9·edit_core 59·tool 24 통과, 뮤테이션 17개 잡힘. 네이티브 빌드·실기기 공유 미확인.

- 2026-12-20 카메라 사진 격자: 왼쪽 아래 최근 사진(흰 테두리 썸네일) → 누르면 아래에서 4열 격자(절반 → 끌어올리면 전체, 60장씩 이어 불러오기), 고르면 편집. 권한은 처음 한 번만 묻고 '나중에'면 시스템 선택기, '선택한 사진만'이면 안내. 엔진 GalleryHostApi(Android MediaStore·iOS PhotoKit, 경로만 주고받음). 편집 갈 때 카메라 끄고 돌아오면 켬(버그 6 앞부분). 시험 mobile 54·engine 9, 뮤테이션 5개. 네이티브 빌드 미확인.

- 2026-12-20 정책: 개인정보 처리방침·이용약관·AI 기능 이용 정책·계정 삭제 안내(합니다체, 법 조문 근거) + `bc_tool gen` 이 디자인 토큰으로 정책 웹페이지 `site/legal/` 생성, `check --release` 가 빈칸을 막음. 공정위(유료 전환 고지·해지 방해 금지·청약철회 고지)·Apple 3.1.2·Google 계정 삭제 요건 반영. 결제 화면에 청약철회 제한 고지, 만 14세 미만 사용 기록 차단(`MinorGateSink`). 가격 확정(주 3,300·월 9,900·연 39,000). 시험 tool 19·mobile 45·edit_core 59 통과.

- 2026-12-20 결제 정리: 경쟁 앱 9개 한국 App Store 가격표 조사 → 제안가 변경(`docs/pricing.md`, entitlements.yaml). 내 정보에 '결제·환불'(iOS 앱 안 환불 창, Android Play 주문 내역), 구독 관리 = RevenueCat managementURL(이 앱 구독으로 바로). 결제 화면: 체험 버튼 '{n}일 무료로 써 보기', 구독 버튼 '구독 시작하기', 연간에 '월 ○○꼴'(스토어 계산), 체험 없는 구독엔 해지 안내, 혜택 문구 손봄, 지키지 못하는 '하루 전 알림' 약속 뺌. 시험 mobile 41 통과, 뮤테이션 5개.

- 2026-12-20 S2-1: 버그 1·2·3·4·7·8·9·10 고침. 계획 해시 v2(필터 색 버전 포함, 예전 '저장됨' 표시는 한 번 풀림), PRO 판정을 계획이 직접(AI 에 구워진 단계 포함), 저장 키 = 해시+워터마크+해상도, 보관함 성공 때만 '저장됨', 휴지통 30일 뒤 원본 사진도 지움(복제가 쓰면 남김), 체험 문구 = 스토어가 준 자격(iOS 자격 조회·Android 무료 기간 옵션), 크레딧 혜택 줄 숨김(S5 에서 다시), 밑에 화면 없는 편집 화면 닫기·뒤로 = 홈. 시험 edit_core 59·mobile 35 통과, 뮤테이션 16개 잡힘.

- 2026-12-20 S1: server/ 뼈대(bc_api·마이그레이션 0001·openapi·health·작업 줄·Dockerfile·compose·README), 시험 10개·뮤테이션 4개. Docker 이미지 빌드는 미확인(429).
- 2026-12-20 S0: PLATFORM 설계서, ADR 0007~0012(0005 일부 대체), ROADMAP, HANDOFF, CLAUDE.md 12장 보고 규칙.
- 2026-12-20 디자인 토큰: 따뜻한 흰색·블러시·카메라 색 (`a5b2977`), `docs/visual-direction.md`.
- 2026-12-20 검토: 앱·엔진·도구 세 갈래 → 위 '알려진 버그'.
