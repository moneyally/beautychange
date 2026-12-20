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
