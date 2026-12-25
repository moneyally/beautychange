# 0026. 계정 = Apple·Google 로그인 (식별값만), 계정 삭제는 서버가 끝까지

- 상태: 채택 (2026-12-22, 오너 '애플·구글 둘 다로 진행')

## 맥락

지금까지 앱 설치 하나 = 익명 사용자 하나(기기 토큰, ADR 0014)라서 휴대폰을 바꾸면 크레딧을 잃는다. 이용약관 '회원' 정의와
계정 삭제 안내(docs/legal)는 Apple·Google 로그인을 전제로 쓰여 있다. 확인한 규칙 (공식 문서, 2026-12-22):

- Apple ID 토큰: 공개 키 `https://appleid.apple.com/auth/keys`, `iss = https://appleid.apple.com`, `aud = client_id`(네이티브 iOS = 번들 ID),
  실제 서명은 RS256 (검사 문서의 'ES256' 은 틀림 — OIDC 설정 문서·실제 키 모두 RS256). `sub` 은 팀 안에서 고정.
- Apple 인가 코드는 **1회용·5분**. `POST /auth/token` 에 client_secret(ES256, kid·iss=팀·aud=appleid·sub=client_id, 최대 6개월)과 함께 바꾸면
  id_token·refresh_token 을 준다. 계정 삭제 때는 `POST /auth/revoke` 로 연결을 끊어야 한다(Apple 계정 삭제 안내: 'should').
- App Store 4.8: 다른 회사 로그인(Google)을 주면 같은 수준의 로그인도 함께 (iOS 앱만). Android 는 해당 없음.
  Android 에서 Apple 로그인은 서버 되돌림 주소·Services ID 가 필요하고, 한국 개발자는 새 Services ID 에 서버 알림 주소도 내야 한다.
- Google ID 토큰: 공개 키 `https://www.googleapis.com/oauth2/v3/certs`, `iss = accounts.google.com | https://accounts.google.com`, RS256,
  aud 는 우리 클라이언트 ID 중 하나 (google_sign_in 7.2 는 `serverClientId` = 웹 클라이언트 ID 로 토큰을 받음).
- Google Play: 앱 안 + 웹에서 계정 삭제, 토큰 취소 의무는 없음.

## 결정

- **방식**: iOS = Apple + Google, Android = Google. 앱은 `LoginConfig`(ssot/app.yaml `login`, 공개값)가 비면 Google 을 숨긴다.
  이메일·이름·사진은 받지 않는다 (Apple scopes 없음, Google 은 ID 토큰의 `sub` 만). 개인정보 처리방침 그대로.
- **Google**: 앱이 받은 ID 토큰을 서버가 공개 키로 검사 (RS256 만 — alg 바꿔치기 막음, iss·aud·exp·sub 필수).
- **Apple**: 앱은 인가 코드만 보낸다 → 서버가 Apple 에 직접 바꾸고 받은 ID 토큰을 다시 검사. 가로챈 토큰·코드를 다시 써도 안 된다.
  받은 refresh token 은 AES-256-GCM(BC_STORAGE_KEY, 사용자 id 를 AAD)으로 봉인해 `apple_tokens` 에.
  Apple 설정(번들 ID·팀·키 ID·.p8)은 넷 다 있거나 다 없어야 서버가 뜬다 (일부만이면 시작을 멈춤).
- **연결**: 로그인 = '이 기기가 그 계정을 가리킨다'. 처음이면 익명 사용자 줄이 그대로 계정이 되고(크레딧 유지), 이미 있는 계정이면
  기기를 옮기고 익명 크레딧·이용 권한을 원장으로 넘긴 뒤 익명 줄은 지운 표시 (idem `merge:<id>`). 같은 계정 첫 로그인이 동시에 오면
  고유 제약에 걸린 쪽이 한 번 더 해서 같은 계정에 붙는다. 한 계정 = 로그인 방식 하나 (둘 묶기는 나중).
- **로그아웃**: 이 기기 줄만 지운다. 앱은 서버에 못 닿아도 토큰을 지우고 새 익명 기기로 시작. RevenueCat `logOut`(익명이면 안 부름), Google 세션 정리.
- **계정 삭제** (`DELETE /v1/me`, 한 트랜잭션): 남은 크레딧을 원장으로 0, 식별값·출생연도·보호자 동의 지움, 모든 기기 로그아웃,
  이용 권한 지움, 대기 AI 작업 취소, 남은 AI 사진은 다음 정리 때 바로 지움, 지운 계정엔 환불하지 않음.
  결제 원장·RevenueCat 기록·신고 기록은 법정 보관(전자상거래법). Apple 연결 끊기는 **outbox** 에 넣고 일꾼이 보냄 —
  실패하면 1분·2분·4분… 최대 하루 간격, 30번이면 포기하고 기록. 끝나면 봉인 토큰도 지운다.
  같은 Apple·Google 계정으로 다시 오면 새 계정 (지운 계정이 되살아나지 않음).
- **화면**: 나 탭 맨 위 계정 줄 → 로그인 시트(각 회사 규정 버튼: Apple 패키지 버튼, Google 공식 G 로고·규정 색·공식 문구 'Google 계정으로 로그인')
  → 계정 화면(로그인 방식·로그아웃·계정 삭제). 계정 삭제는 계정 화면 한 곳에서만 (설정에서 뺌).
- 로그인 뒤 RevenueCat 도 계정 id 로 묶는다 (ADR 0025 — 크레딧·PRO 가 계정을 따라오게).

## 결과

- 휴대폰을 바꿔도 같은 계정으로 크레딧이 이어진다. 서버 시험 12개(가짜 Apple·Google 서버 + 진짜 서명 토큰) + 앱 시험 16개, 뮤테이션으로 확인.
- 오너가 할 일: Google Cloud 에 웹·iOS·Android(패키지+SHA-1) 클라이언트 → `ssot/app.yaml login` 과 서버 `BC_GOOGLE_CLIENT_IDS`,
  Apple 개발자 계정에서 App ID 에 Sign in with Apple 켜고 키(.p8) 만들기 → 서버 `BC_APPLE_*`.
- 미확인(이 환경에서 못 함): 실제 기기에서 두 로그인 창, iOS 서명(entitlements 파일·Xcode 설정), Android 서명 SHA-1 등록.
- 로그인 방식 둘 묶기·기기 목록은 ADR 0058 에서 함.
- 나중: Apple 서버 알림(동의 철회·계정 삭제) 받기, 기기 토큰을 Keychain/Keystore 로
  (지금은 앱 설정 저장소 — Android 자동 백업으로 새 폰에 옮겨질 수 있음).
