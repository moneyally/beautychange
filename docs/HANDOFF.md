# HANDOFF — 지금 상태 (세션이 바뀌면 이것부터)

**규칙:** 작업 단위 하나가 끝날 때마다 이 파일을 고치고 같은 커밋에 넣는다. 맨 위 '지금'·'다음'은 항상 최신으로, 지난 일은 아래 기록에 한 줄.
보고는 한국어, '완료'는 시험·검사를 실제로 돌려 확인한 것만. 못 돌린 건 '미확인'으로 적는다.

## 지금 (2026-12-20)

- 단계: **S0 설계 — 끝 (오너 확인 대기)** → 다음 S1 서버 뼈대.
- 브랜치: `claude/determined-gauss-1hiyed`
- 앱은 화면·편집 코어·SSOT·권한·보관함 저장까지 있고, **카메라·렌더 엔진은 없음**(`Unsupported*Host`). 실제 사진 편집은 아직 안 됨.

## 다음 할 일 (순서대로)

1. **S1 서버 뼈대**: `server/` Cargo 워크스페이스(bc_api), PostgreSQL 18 docker compose, `migrations/0001` (PLATFORM 3.1 표), `openapi.yaml` + `/v1/health`, 시험.
2. **S2 바닥 고치기**: 아래 '알려진 버그' 11개 + 피부 검사 강화.
3. **S3 엔진 시험**: 실제 기기 필요 (오너 폰 또는 로컬 PC).

## 알려진 버그 (2026-12-20 검토, 아직 안 고침)

1. 저장할 때 마지막 편집이 날아감 — `editor_controller.dart` save 가 applyTool 전 프로젝트로 덮어씀
2. PRO 결제 뒤 워터마크 없이 다시 저장 불가 — 계획 해시에 워터마크·해상도가 없음
3. 보관함에 못 넣었는데 '이미 저장됨' — `exportedHash` 를 보관함 실패에도 기록
4. AI 도구를 거치면 PRO 효과가 결제 검사에서 빠짐 — `render_plan.dart` bakedIntoAiResult
5. 안드로이드 '영구 거부' 오판 → 권한 창이 안 뜸 — `PermissionHost.kt` + 백업 복원
6. 카메라가 편집 화면 뒤에서 켜진 채, 권한 창 뒤 두 번 열림 — `camera_page.dart`·`camera_controller.dart`
7. 온보딩 뒤 편집 화면 X 오류·뒤로가기로 앱 종료 — `context.go` 뒤 `pop`
8. 프로젝트 지워도 사진 파일이 남음 — `project_repository.dart`
9. 결제 화면에 크레딧 혜택 표시, 실제 지급 0 — `billing_service.dart`
10. 체험 문구가 체험 자격을 안 봄 — `paywall_page.dart`
11. 셰이더 `pow` 음수(NaN)·GLES/Metal 위아래 뒤집힘 — `filter.frag`·`fullscreen.vert` (0007 로 엔진이 바뀌면 엔진 쪽에서 해결)

+ 피부 검사: `skin_protect: 100` 필터는 어떤 색이든 통과, 예외 27개가 '떨어질 것들'과 같음 — `tool/lib/src/lut/verify.dart`

## 환경 메모

- 이 원격 환경엔 Flutter 가 없음 → `apps/mobile`·`packages/beauty_engine` 분석·시험은 못 돌림(미확인). Dart SDK 만으로 `tool`·`edit_core` 시험·`bc_tool gen/check` 는 돌릴 수 있음
  (루트 `workspace:` 에서 Flutter 패키지를 뺀 복사본에서).
- `dl.google.com` 막힘 → 안드로이드 빌드 불가. 네이티브 빌드는 로컬 기기에서.

## 기록

- 2026-12-20 S0: PLATFORM 설계서, ADR 0007~0012(0005 일부 대체), ROADMAP, HANDOFF, CLAUDE.md 12장 보고 규칙.
- 2026-12-20 디자인 토큰: 따뜻한 흰색·블러시·카메라 색 (`a5b2977`), `docs/visual-direction.md`.
- 2026-12-20 검토: 앱·엔진·도구 세 갈래 → 위 '알려진 버그'.
