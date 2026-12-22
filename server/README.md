# server — bc_api

구조·결정: `../docs/architecture/PLATFORM.md`, ADR 0008~0012. 지금(S1)은 상태 확인과 작업 줄만.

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
| `BC_STORAGE_DIR` | 암호화된 사진 폴더 |
| `BC_AI_RETENTION_HOURS` | 서버 보관 시간, 기본 24. **바꾸면 개인정보 처리방침 제4조도 같이 고친다** |
| `BC_FREE_CREDITS` | 새 기기 무료 크레딧, 기본 0 |
| `BC_AI_WORKERS` | 동시에 처리할 작업 수, 기본 2 |
| `BC_REVENUECAT_AUTH` | RevenueCat 웹훅 Authorization 값 (대시보드와 같게, 16자 이상). 없으면 웹훅 경로를 닫음 (ADR 0025) |
| `BC_REVENUECAT_HMAC` | RevenueCat HMAC 서명 비밀 (선택, 있으면 서명 필수) |
| `BC_REVENUECAT_SANDBOX` | `1` 이면 시험 구매(샌드박스)도 크레딧·PRO 로 반영 — 시험 서버만 |

시험은 가짜 GPT 로만 돈다 (진짜 키로 부르지 않음).
