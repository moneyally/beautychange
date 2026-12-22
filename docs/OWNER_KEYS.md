# 오너가 받아 와야 할 키·계정 목록

출시 전에 오너가 직접 만들어 와야 하는 것들이다. 코드는 다 만들어 두었고, 값이 없으면 그 기능만 숨겨진다
(앱이 안 죽고, 눌러도 아무 일 없는 버튼도 안 생긴다). 값이 생기면 아래 '넣는 곳'에 넣고 Claude 에게 "○○ 키 넣었어" 라고 하면 된다.

**규칙:** '공개값'은 채팅에 그냥 줘도 된다. **'비밀'은 채팅에 붙이지 말고** 서버 설정(`.env`)이나 빌드 명령에 직접 넣는다.
새 키가 필요해지면 이 문서에 줄을 더한다 (HANDOFF 와 같이 고친다).

마지막 정리: 2026-12-22

## 한눈에

| # | 무엇 | 어디서 받나 | 공개/비밀 | 넣는 곳 | 없으면 | 돈 |
|---|---|---|---|---|---|---|
| 1 | 서버 주소 | 서버를 올린 뒤 (호스팅 미정) | 공개 | 앱 빌드 `--dart-define=BC_API_URL=https://…` | AI·로그인·크레딧 전부 숨김 | 호스팅비 |
| 2 | 서버 DB | PostgreSQL 18 (호스팅에서) | 비밀 | 서버 `DATABASE_URL` | 서버가 안 켜짐 | 호스팅비 |
| 3 | 사진 암호화 키 | 직접 만듦: `openssl rand -base64 32` | 비밀 | 서버 `BC_STORAGE_KEY` | AI·Apple 로그인·비밀번호 찾기 꺼짐 | 0 |
| 4 | OpenAI 키 | platform.openai.com | 비밀 | 서버 `OPENAI_API_KEY` | AI 템플릿 503 | 쓴 만큼 |
| 5 | RevenueCat 앱 키 (iOS·Android) | app.revenuecat.com → 프로젝트 → API keys | 공개(앱용) | 앱 빌드 `--dart-define=REVENUECAT_IOS_KEY=…` / `REVENUECAT_ANDROID_KEY=…` | 결제·PRO·크레딧 구매 숨김 | 무료 구간 있음 |
| 6 | RevenueCat 웹훅 비밀 | RevenueCat → Integrations → Webhooks (Authorization 값을 직접 정함, 16자↑) | 비밀 | 서버 `BC_REVENUECAT_AUTH` (선택: `BC_REVENUECAT_HMAC`) | 산 크레딧이 서버에 안 들어옴 | 0 |
| 7 | Google 로그인 ID 3개 | Google Cloud 콘솔 → 사용자 인증 정보 → OAuth 클라이언트 (웹·iOS·Android) | 공개 | `ssot/app.yaml login` 의 google 두 칸 + 서버 `BC_GOOGLE_CLIENT_IDS` | Google 버튼 숨김 | 0 |
| 8 | Apple 로그인 키 | developer.apple.com → Keys → Sign in with Apple (.p8), 팀 ID, 키 ID | **.p8 은 비밀** | 서버 `BC_APPLE_CLIENT_ID`·`BC_APPLE_TEAM_ID`·`BC_APPLE_KEY_ID`·`BC_APPLE_PRIVATE_KEY` | Apple 로그인 503 | 개발자 계정 연 $99 |
| 9 | 카카오 네이티브 앱 키 | developers.kakao.com → 내 애플리케이션 → 앱 키 | 공개 | `ssot/app.yaml login.kakao_native_app_key` + 서버 `BC_KAKAO_APP_KEYS` | 카카오 버튼 숨김 | 0 |
| 10 | 메일 보내기 (비밀번호 찾기) | resend.com 가입 + 우리 도메인 인증 | **API 키는 비밀** | 서버 `BC_RESEND_API_KEY`·`BC_MAIL_FROM` | '비밀번호를 잊었어요' 숨김 (가입·로그인은 됨) | 월 3,000통 무료 |
| 11 | 우리 도메인 | 도메인 업체 (가비아·Cloudflare 등) | 공개 | 메일(10)·정책 페이지(12)에 씀 | 메일을 아무에게나 못 보냄 | 연 1~2만원 |
| 12 | 정책 페이지 주소 3개 | `site/legal/` 을 올린 주소 (GitHub Pages 나 우리 서버) | 공개 | `ssot/app.yaml links` (terms·privacy·support) | 약관·개인정보 버튼 숨김, 스토어 제출 불가 | 0 |
| 13 | 사업자 정보 | 사업자등록증·통신판매업 신고 | 공개 | `docs/legal/*` 빈칸 (`docs/legal/README.md` 목록) | 정책 문서 출시 검사에서 막힘 | 신고비 |
| 14 | 운영자 토큰 | 직접 만듦: `openssl rand -hex 32` (32자 이상) | 비밀 | 서버 `BC_ADMIN_TOKEN` | 신고 목록·원격 설정 바꾸기 경로가 없음(404) | 0 |

## 하나씩 — 받는 법

### 3. 사진 암호화 키 (`BC_STORAGE_KEY`)
터미널에서 `openssl rand -base64 32` 한 줄. 나온 값을 서버 `.env` 에. **잃어버리면** 서버에 남은 사진(최대 24시간치)·Apple 연결 토큰을 못 연다. 따로 안전한 곳에 적어 둔다.

### 6. RevenueCat 웹훅
RevenueCat 대시보드 → Integrations → Webhooks → 주소 `https://<서버>/v1/webhooks/revenuecat`, Authorization 칸에 아무 긴 문자열(16자 이상) →
같은 값을 서버 `BC_REVENUECAT_AUTH` 에. 시험 구매(샌드박스)도 반영하려면 시험 서버에만 `BC_REVENUECAT_SANDBOX=1`.

### 7. Google 로그인
Google Cloud 콘솔 → API 및 서비스 → 사용자 인증 정보 → OAuth 클라이언트 ID 만들기를 세 번:
- **웹 애플리케이션** → 이 ID 를 `ssot/app.yaml login.google_server_client_id` 와 서버 `BC_GOOGLE_CLIENT_IDS` 에
- **iOS** (번들 ID `com.beautychange.app`) → `login.google_ios_client_id` 와 서버 `BC_GOOGLE_CLIENT_IDS` 에 (쉼표로 이어서)
- **Android** (패키지 `com.beautychange.app` + 서명 SHA-1, 디버그·출시 둘 다) → 어디에도 안 넣음 (만들어만 두면 됨)

### 8. Apple 로그인
developer.apple.com → Identifiers → App ID 에 'Sign in with Apple' 켜기 → Keys 에서 새 키(Sign in with Apple 체크) → .p8 파일 받기(한 번만 받을 수 있음).
서버에: `BC_APPLE_CLIENT_ID`=번들 ID, `BC_APPLE_TEAM_ID`=팀 ID(10자), `BC_APPLE_KEY_ID`=키 ID(10자), `BC_APPLE_PRIVATE_KEY`=.p8 내용(한 줄로 넣을 땐 줄바꿈을 `\n`).
넷 중 하나만 있으면 서버가 일부러 안 켜진다(설정 실수를 숨기지 않게).

### 9. 카카오 로그인
developers.kakao.com → 내 애플리케이션 → 앱 만들기 →
1. 플랫폼: Android 패키지 `com.beautychange.app` + **키 해시**(디버그·출시 둘 다), iOS 번들 ID `com.beautychange.app`
2. 카카오 로그인 **켜기**, **OpenID Connect 켜기** (이게 꺼져 있으면 로그인이 실패함)
3. 동의항목은 **비워 둔다** (이메일·이름 안 받음)
4. 앱 키 → **네이티브 앱 키**(32자)를 Claude 에게 → `ssot/app.yaml` 과 서버 `BC_KAKAO_APP_KEYS` 에 넣고 `bc_tool gen` (앱의 돌아올 주소가 자동으로 들어감)

### 10~11. 비밀번호 찾기 메일
도메인 하나 준비 → resend.com 가입 → Domains 에 도메인 추가 → 알려 주는 DNS 기록(SPF·DKIM, DMARC 권장)을 도메인 업체에 넣기 →
API Keys 에서 키 만들기 → 서버 `BC_RESEND_API_KEY`=키(비밀), `BC_MAIL_FROM`=`뷰티체인지 <no-reply@우리도메인>`.
넣은 뒤 네이버·다음 메일로 실제로 한 번 받아 본다 (아직 미확인).

### 12~13. 정책 페이지·사업자 정보
`docs/legal/README.md` 의 '공개 전 채울 것' 목록: 상호·대표자·주소·사업자등록번호·통신판매업 신고번호·이메일·전화·개인정보 보호책임자·시행일.
채우면 `bc_tool gen` 이 `site/legal/` 을 다시 만들고, 그 폴더를 올린 주소를 `ssot/app.yaml links` 에.

## 키 말고 오너가 정할 것 (HANDOFF '오너가 정할 것' 에도 있음)

- 서버 올릴 곳(호스팅) · 새 기기 무료 크레딧(`BC_FREE_CREDITS`, 지금 0) · 작업 카드 길게 누르기 동작 · 링크로 공유할지.
