# server — bc_api

구조·결정: `../docs/architecture/PLATFORM.md`, ADR 0008~0012·0043. 상태 확인·AI 만들기·크레딧·결제 웹훅·로그인·원격 설정·견본 사진.

## 로컬

```bash
docker run -d --name bcpg --network host -e POSTGRES_USER=bc -e POSTGRES_DB=bc \
  -e POSTGRES_PASSWORD=dev -e PGPORT=55432 postgres:18
BC_TEST_DATABASE_URL=postgres://bc:dev@127.0.0.1:55432/bc cargo test     # 시험 (시험마다 새 스키마)
DATABASE_URL=postgres://bc:dev@127.0.0.1:55432/bc cargo run -p bc_api   # 시작 때 마이그레이션 자동 적용
curl 127.0.0.1:8080/v1/health
```

compose: `.env` 에 `BC_DB_PASSWORD=…` 를 넣고 `docker compose up --build`.

## 규칙

- DB 구조 변경은 `migrations/NNNN_이름.sql` 새 파일만. 적용된 파일은 고치지 않는다.
- API 를 바꾸면 `openapi.yaml` 먼저, 같은 커밋에 서버·앱 생성물.
- 커밋 전: `cargo fmt --check`, `cargo clippy --all-targets`, `cargo test` (PostgreSQL 18 필요).

## AI 템플릿 설정 (ADR 0014)

| 변수 | 뜻 |
|---|---|
| `OPENAI_API_KEY` | 없으면 AI 경로가 503 `ai_unavailable` (소담 서버와 같은 키를 써도 됨) |
| `BC_STORAGE_KEY` | 사진 암호화 키, `openssl rand -base64 32`. AI 를 켜면 필수. 잃으면 남은 사진을 못 연다(24시간 뒤 어차피 지워짐) |
| `BC_STORAGE_DIR` | 서버 디스크 폴더 (ADR 0043). `ai/` = 암호화된 AI 사진(24시간), `media/` = 공개 견본. 바깥 저장 서비스는 쓰지 않는다. **백업에서 `ai/` 는 뺀다** |
| `BC_AI_RETENTION_HOURS` | 서버 보관 시간, 기본 24. **바꾸면 개인정보 처리방침 제4조도 같이 고친다** |
| `BC_EVENT_KEEP_DAYS` | 이용 통계 보관 날수, 기본 180 — 개인정보 처리방침 제4조의 개월 수와 맞춘다 |
| `BC_FREE_CREDITS` | 새 기기 무료 크레딧, 기본 0 — **0 권장** (앱을 지웠다 깔 때마다 또 받는 구멍) |
| `BC_SIGNUP_CREDITS` | Apple·Google·카카오 첫 가입 혜택 크레딧, 기본 0 — **2 권장**. 같은 로그인은 계정을 지웠다 다시 가입해도 한 번만 (원장의 '한 번만' 키 = 로그인 식별값 sha256). 이메일 가입은 없음 |
| `BC_AI_WORKERS` | 동시에 처리할 작업 수, 기본 2 |
| `BC_REVENUECAT_AUTH` | RevenueCat 웹훅 Authorization 값 (대시보드와 같게, 16자 이상). 없으면 웹훅 경로를 닫음 (ADR 0025) |
| `BC_REVENUECAT_HMAC` | RevenueCat HMAC 서명 비밀 (선택, 있으면 서명 필수) |
| `BC_REVENUECAT_SANDBOX` | `1` 이면 시험 구매(샌드박스)도 크레딧·PRO 로 반영 — 시험 서버만 |

## 운영자 도구

`BC_ADMIN_TOKEN`(32자 이상, `openssl rand -hex 32`)이 있으면 `/v1/admin/…` 이 열린다 (없으면 404).

- 신고 목록·처리: `GET /v1/admin/ai/reports`, `POST /v1/admin/ai/reports/{id}` (ADR 0022)
- 원격 설정 (설계서 11.3): 키·형식은 `ssot/remote_config.yaml` 만. 앱은 받아 두었다가 **다음 실행부터** 쓴다.
  ```bash
  curl -X PUT  -H "Authorization: Bearer $BC_ADMIN_TOKEN" -H 'content-type: application/json' \
       -d '{"value":false}' https://서버/v1/admin/config/launch_film      # 바꾸기 (모르는 키 404, 형식 틀리면 400)
  curl -X DELETE -H "Authorization: Bearer $BC_ADMIN_TOKEN" https://서버/v1/admin/config/launch_film   # 기본값으로
  curl https://서버/v1/config                                                   # 앱이 받는 것
  ```

- 견본 사진 (ADR 0043): 원본은 `ssot/samples.yaml` + `apps/mobile/assets/samples`. cc0·own 만 올라간다.
  ```bash
  BC_ADMIN_TOKEN=… dart run tool/bin/bc_tool.dart samples push --server https://서버   # 바뀐 것만 올리고, 목록에 없는 것은 지움
  curl https://서버/v1/samples                                                          # 앱이 받는 목록
  ```

## 로그인 설정 (ADR 0026)

| 변수 | 뜻 |
|---|---|
| `BC_GOOGLE_CLIENT_IDS` | Google 로그인에서 받아 줄 OAuth 클라이언트 ID, 쉼표로 (웹 클라이언트 ID 는 꼭, iOS 클라이언트 ID 도). 없으면 Google 로그인 503 `login_unavailable` |
| `BC_APPLE_CLIENT_ID` | 앱 번들 ID (iOS 네이티브 로그인의 client_id) |
| `BC_APPLE_TEAM_ID` | Apple 개발자 팀 ID (10자) |
| `BC_APPLE_KEY_ID` | Sign in with Apple 키 ID (10자) |
| `BC_APPLE_PRIVATE_KEY` | 그 키의 .p8 내용 (PKCS#8 PEM, 한 줄로 넣을 땐 줄바꿈을 `\n` 으로) |
| `BC_KAKAO_APP_KEYS` | 카카오 로그인 ID 토큰의 aud 로 받아 줄 앱 키, 쉼표로 (카카오디벨로퍼스 → 앱 키 → 네이티브 앱 키). 없으면 카카오 로그인 503 |
| `BC_RESEND_API_KEY` | 비밀번호 찾기 메일을 보낼 Resend API 키 (비밀값). `BC_MAIL_FROM` 과 둘 다 있어야 켜짐, 없으면 앱이 '비밀번호 찾기'를 숨김 |
| `BC_MAIL_FROM` | 보내는 주소, 예: `뷰티체인지 <no-reply@우리도메인>` (Resend 에 인증한 도메인이어야 아무에게나 보낼 수 있음) |

Apple 넷은 다 있거나 다 없어야 한다 (일부만 있으면 서버가 시작을 멈춤). Apple 을 켜면 `BC_STORAGE_KEY` 도 필요하다
(계정 삭제 때 연결을 끊을 refresh token 을 봉인). 연결 끊기가 실패하면 outbox 가 지수 간격으로 다시 보낸다(최대 30번).

시험은 가짜 GPT 로만 돈다 (진짜 키로 부르지 않음).
