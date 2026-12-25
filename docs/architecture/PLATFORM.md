# 플랫폼 설계 (앱 · 엔진 · 서버 · 데이터)

- 상태: 초안 v0 (2026-12-20). 결정은 `docs/adr/0007`~`0012`, 순서는 `docs/ROADMAP.md`, 지금 상태는 `docs/HANDOFF.md`.
- 원칙: **설계는 출시 뒤 100만 사용자 기준으로, 만드는 건 지금 필요한 만큼만.**
  나중에 서버를 늘리거나 나눌 때 **코드가 아니라 설정·배치만 바뀌게** 경계를 처음부터 긋는다.
  (교훈: 같은 팀의 다른 제품이 SQLite 로 시작했다가 PostgreSQL 로 옮기며 쿼리를 하나씩 다시 써야 했다.)

## 1. 전체 그림

```
[폰]
 Flutter 앱 (화면·상태만. 사진을 직접 만지지 않음)
   │  flutter_rust_bridge
 bc_engine (Rust, 한 벌) ── 편집 기록 → 렌더 계획 → GPU(wgpu) → 내보내기
   │                          색 관리 · 큰 사진 타일 · 필터 LUT · 피부 보호
 플랫폼 얇은 층 (Kotlin / Swift) ── 카메라 프레임 · 권한 · 사진 보관함 · 얼굴 인식 모델 실행

[서버]  (같은 저장소 안 server/, 한 프로그램 안 모듈)
 bc_api (Rust: axum + sqlx + tokio)
   ├ account   계정 (애플·구글 로그인), 나이
   ├ billing   PRO 상태 (RevenueCat 웹훅이 원본)
   ├ credits   크레딧 원장
   ├ jobs      AI 작업 접수·상태 (PostgreSQL 작업 줄)
   ├ samples   견본 사진 목록·파일 (ADR 0043)
   └ config    원격 설정·실험
 bc_worker (Python, GPU) ── AI 지우개·배경·화질 (2단계 이후, 처음엔 외부 API)
 PostgreSQL 18 · 서버 디스크 폴더(ai/ 암호화 24시간, media/ 공개 견본) · (나중) NATS · ClickHouse
 바깥 저장 서비스(S3 등)는 쓰지 않는다. 폰에만 있는 것·서버에 있는 것 표 = ADR 0043
```

## 2. 층마다 하는 일과 하지 않는 일

| 층 | 한다 | 안 한다 |
|---|---|---|
| Flutter 앱 | 화면, 상태(Riverpod), 결제 화면, 문구 | 픽셀 처리, 해시 계산(엔진이 함) |
| bc_engine (Rust) | 편집 계획 실행, GPU 렌더, 내보내기, 계획 해시, LUT 해독 | 카메라 열기, 권한, 네트워크 |
| 플랫폼 층 | 카메라 프레임을 엔진 텍스처로 넘김, 권한, 보관함 저장, 얼굴 점 모델 실행 | 필터 수식 (엔진 한 곳에만) |
| bc_api | 돈·상태·작업, AI 사진 24시간 임시 보관(암호화), 견본 사진 | 사용자 사진 모아 두기, 얼굴 데이터 보관 |
| bc_worker | 무거운 AI 한 가지씩 | DB 직접 쓰기 (결과는 API 로 보고) |

**필터 수식·피부 보호·계획 해시는 bc_engine 한 곳에만 있다.** 지금 `tool/lut`(Dart)·`filter.frag`(GLSL) 두 곳에 있는 수식은
엔진이 들어오면 엔진 코드를 기준으로 맞추고, `bc_tool`은 엔진을 불러 쓰거나 같은 시험값으로 대조한다.

## 3. 데이터 규칙 (바꾸면 전부 갈아엎는 것)

- **DB = PostgreSQL 18**, 처음부터. 로컬·시험도 같은 버전(Docker). SQLite 를 서버에 쓰지 않는다.
- **ID = UUIDv7** (`uuidv7()` 기본값, PostgreSQL 18 내장). 시간 순서라 인덱스가 덜 흩어지고, DB 를 나눠도 안 겹친다. 정수 일련번호를 밖으로 내보내지 않는다.
- **시간 = `timestamptz`, UTC 저장.** 화면에서만 기기 시간대로.
- **돈·크레딧 = 정수**(원·크레딧 단위), **원장**: 잔액 칸을 고치지 않고 기록을 한 줄씩 쌓는다. 잔액 = 합계(필요하면 캐시 칸을 같은 트랜잭션에서).
- **삭제 = `deleted_at` 표시.** 계정 삭제 요청만 30일 뒤 진짜로 지운다(개인정보).
- **구조 변경 = 마이그레이션 파일만**(`server/migrations/`, sqlx migrate). 손으로 DB 를 고치지 않는다. 되돌릴 수 없는 변경은 두 번에 나눈다(칸 추가 → 코드 전환 → 옛 칸 삭제).
- **사진·얼굴 데이터는 DB 에 넣지 않는다.** 사진은 서버 디스크 파일의 열쇠(key)만, AI 작업 입력·결과는 24시간 뒤 서버가 지운다(`AiService::sweep`).

### 3.1 첫 표 (v0, 실제 SQL 은 server/migrations/0001 에서)

```sql
users          (id uuid pk default uuidv7(), apple_sub text unique, google_sub text unique,
                birth_year int, created_at, updated_at, deleted_at)
entitlements   (user_id uuid, product text, status text, expires_at timestamptz,
                source text default 'revenuecat', raw jsonb, updated_at, primary key (user_id, product))
credit_ledger  (id uuid pk, user_id uuid, delta bigint, reason text, job_id uuid null,
                idem_key text unique, created_at)                 -- 같은 결제·환불 두 번 방지
ai_jobs        (id uuid pk, user_id uuid, kind text, status text, input_key text, output_key text,
                credits bigint, lease_until timestamptz, attempts int, error text, expires_at, created_at, updated_at)
samples        (id text pk, sha256 text, width int, height int, tags text[], filters text[], person text,
                license text, source_url text, author text, sort int, updated_at)   -- 공개 견본 사진
remote_config  (key text pk, value jsonb, updated_at)
outbox         (id uuid pk, topic text, payload jsonb, created_at, sent_at)   -- 밖으로 보낼 일
events         (session uuid, name text, props jsonb, ts timestamptz) partition by range (ts)   -- 누구인지 모르게 (ADR 0047)
```

## 4. 나중에 바꿀 수 있게 해 두는 경계

| 지금 | 커지면 | 코드에서 바뀌는 곳 |
|---|---|---|
| 작업 줄 = PostgreSQL `ai_jobs` + `FOR UPDATE SKIP LOCKED` + 임대(lease) | NATS JetStream | `jobs::Queue` 트레잇 구현 하나 |
| 한 프로그램 안 모듈 | 모듈을 서버로 분리 | 모듈 사이는 함수 대신 **정해진 인터페이스**로만 부름(직접 표 조회 금지) |
| 분석 = `events` 파티션 표 | ClickHouse | `analytics::sink` 하나 |
| 외부로 알림 = `outbox` 표를 일꾼이 읽어 보냄 | 메시지 브로커 | 일꾼만 |
| VPS 한 대 + docker compose | Kubernetes / 관리형 DB | 배포 설정만 |
| 외부 AI API | 자체 GPU 일꾼 | `bc_worker` 안 |

## 5. 앱 ↔ 서버 약속

- 원본 = `server/openapi.yaml`. 앱의 Dart 클라이언트와 서버 타입은 여기서 생성한다(지금 SSOT 방식 그대로, `bc_tool check`가 차이를 막는다).
- 모든 쓰기 요청에 `Idempotency-Key` 헤더 → 같은 요청을 두 번 보내도 한 번만 처리.
- 버전은 경로에 `/v1/`. 깨지는 변경은 `/v2/`로만.

## 6. 보안·개인정보

- 서버로 가는 사진은 AI 기능 동의 뒤에만, 우리 서버로 바로(TLS), 암호화해 두고 24시간 뒤 삭제.
- 올해 15살이 되는 해부터 쓴다 (ADR 0044). 그 아래는 처음 화면에서 막고 출생연도도 저장하지 않는다.
- 비밀값은 저장소에 넣지 않는다. 서버는 환경 변수, 앱은 `--dart-define`.
- 서버 지역은 한국 사용자 기준 한국(서울) 우선. 해외에 두면 개인정보처리방침에 국외 이전을 적는다.

## 7. 성능 목표 (출시 기준, `quality_gates.yaml`에 옮길 것)

- 앱 설치 크기 80MB 이하.
- 편집 미리보기 슬라이더 반응 16ms 안(60fps), 중간급 안드로이드(메모리 4GB)에서 30fps 이상.
- 12MP 사진 내보내기 2초 안, 48MP 는 타일로 메모리 400MB 이하.
- API p95 200ms 안(AI 작업 제외).

## 8. 확인 못 한 것 (미확인 — 확인한 척하지 않음)

- Flutter 텍스처에 wgpu 결과를 바로 넘기는 길: iOS(Metal)는 서드파티 `flutter_wgpu_texture` 사례가 있으나 **Android 경로는 공식 확인 못 함**.
  0007 의 1주 시험(spike)에서 실제 기기로 확인한다. 안 되면 대안 = 엔진이 GPU 버퍼를 플랫폼 텍스처로 복사(한 번 복사 비용).
- 16비트 PNG LUT 를 플랫폼 디코더 없이 엔진이 직접 읽는 것 — 엔진에서 `png` 크레이트로 직접 읽을 예정(색 관리 끔).

## 출처

- flutter_rust_bridge 2.12.0: https://pub.dev/packages/flutter_rust_bridge · https://github.com/fzyzcjy/flutter_rust_bridge
- flutter_wgpu_texture (서드파티, wgpu 0.19 + Metal): https://docs.rs/crate/flutter_wgpu_texture/0.2.1/source/Cargo.toml.orig
- PostgreSQL 18 출시·uuidv7(): https://www.postgresql.org/about/news/postgresql-18-released-3142/ · https://neon.com/postgresql/postgresql-18/uuidv7-support
- PostgreSQL 작업 줄(SKIP LOCKED): https://www.prisma.io/blog/you-dont-need-a-job-queue-postgres-already-has-skip-locked · https://dbos.dev/blog/making-postgres-queues-scale
