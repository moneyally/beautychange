# 0027. 로그인 방법을 따로 담기 — 카카오, 이메일+비밀번호

- 상태: 채택 (2026-12-22). 0026(Apple·Google 로그인)을 넓힌다.
- 오너 요청: "회원가입도 같이 분리", "카카오 로그인도", "이메일은 귀찮으니 비밀번호로, 토큰 보안 철저히".

## 결정

1. **회원가입 = 처음 로그인.** 앱은 로그인 없이 쓰고(익명 기기), 로그인하면 그 기기의 익명 사용자가 그대로 계정이 된다.
   따로 '가입' 단계는 없다 — 크레딧·기록이 끊기지 않는다.
2. **로그인 방법은 `identities` 표에 따로** (`provider`, `subject` → `user_id`, 0006 마이그레이션).
   `users` 에서 `apple_sub`·`google_sub` 칸을 지웠다. 새 방법을 더해도 `users` 는 안 바뀐다.
   계정 하나에 같은 회사 로그인은 하나(`UNIQUE (user_id, provider)`).
   이미 로그인한 기기가 처음 보는 다른 로그인을 하면 **새 계정** (원래 계정은 그대로 — 남의 계정에 몰래 붙지 않게).
3. **카카오 로그인 추가.** 공식 Flutter SDK `kakao_flutter_sdk_user`(Apache-2.0).
   카카오 OpenID Connect 를 켜면 ID 토큰을 준다 → 서버가 Google 과 같은 방법으로 검사한다:
   iss `https://kauth.kakao.com`, 공개키 `https://kauth.kakao.com/.well-known/jwks.json`, RS256, aud = 앱 키, sub = 회원번호.
   동의항목은 비워 둔다(이메일·이름 안 받음). Apple 로그인이 이미 있어 App Store 4.8 을 계속 지킨다.
4. **이메일+비밀번호 가입 추가** (Apple·Google·카카오를 못 쓰거나 안 쓰고 싶은 사람).
   - 비밀번호는 **Argon2id** 로만 저장한다 (OWASP 권장값 m=19 MiB, t=2, p=1). 원래 비밀번호·되돌릴 수 있는 값(Base64 등)은 어디에도 남기지 않는다.
   - 8자 이상, 흔히 털린 비밀번호는 거절. 틀리면 이메일마다(15분 5번)·기기마다(20번) 잠깐 잠금(무작정 대입 막기). 찾기 번호 맞히기도 같이 센다.
   - 이메일은 로그인 이름이자 '비밀번호 찾기' 받는 곳. 평소 로그인에 메일은 안 쓴다.
   - 비밀번호 찾기: 6자리 번호를 메일로, 10분·한 번·5번 틀리면 폐기, DB 엔 HMAC 만. 바꾸면 다른 기기 로그인을 모두 끊는다.
     메일 보내는 키(`BC_RESEND_API_KEY` 등)와 보내는 도메인이 없으면 '비밀번호 찾기'를 숨긴다.
   - 만 14세 미만은 가입하지 않는다 (개인정보보호법 22조의2, 보호자 동의 절차 없음). 출생연도는 온보딩에서 받는다.
5. **출입증(기기 토큰)**: 서버엔 SHA-256 해시만(0002), 앱에선 iOS 키체인·Android 키스토어 보안 저장소(ADR 0028).

## 앱 화면

- 로그인 시트: 카카오(맨 위) · Apple(iOS) · Google — 설정(`ssot/app.yaml login`)이 있는 것만, 맨 아래 [이메일로 계속하기]는 서버만 있으면 늘.
  카카오 버튼 = 카카오 디자인 가이드(바탕 #FEE500·공식 말풍선 심볼·'카카오 로그인'), 심볼은 카카오 배포 리소스에서 잘라 씀(`docs/assets/KAKAO_SYMBOL_NOTICE.md`).
- 카카오 SDK `kakao_flutter_sdk_user` 2.1.0: 카카오톡이 있으면 카카오톡, 실패(취소 말고)면 카카오계정 웹 로그인. ID 토큰이 없으면(OpenID Connect 꺼짐) 실패.
  돌아올 주소 `kakao{앱 키}` 는 bc_tool 이 Info.plist·AndroidManifest(AuthCodeHandlerActivity, exported) 에 넣는다.
- 계정 삭제 때 회사 쪽 연결도 끊는다 (Google `disconnect`, 카카오 `unlink`). Apple 은 서버가 끊는다(ADR 0026).
- 이메일 화면·비밀번호 찾기 화면: `docs/design/SCREENS_SPEC.md`.
- 앱 HTTP 클라이언트는 401 중 `unauthorized`(기기 출입증 없음)일 때만 출입증을 지운다 — 예전엔 모든 401 에 지워서 비밀번호가 틀리면 익명 크레딧과 끊길 뻔했다.

## 안 하는 것

- 문자 인증: 건당 비용, 문자 폭탄 공격, NIST 가 '제한됨'으로 분류.
- 네이버: 공식 Flutter 패키지가 없고 ID 토큰을 안 준다 — 나중에.
- 메일 1회용 번호 로그인: 오너가 '귀찮다'고 해서 비밀번호로.

## 근거

- Kakao: https://developers.kakao.com/docs/ko/kakaologin/utilize , https://kauth.kakao.com/.well-known/openid-configuration , https://pub.dev/packages/kakao_flutter_sdk_user
- App Store 4.8·5.1.1(v): https://developer.apple.com/app-store/review/guidelines/
- 비밀번호 저장: https://cheatsheetseries.owasp.org/cheatsheets/Password_Storage_Cheat_Sheet.html
- 비밀번호 찾기: https://cheatsheetseries.owasp.org/cheatsheets/Forgot_Password_Cheat_Sheet.html , NIST SP 800-63B
- 만 14세 미만: 개인정보보호법 제22조의2

## 미확인

- 카카오 ID 토큰의 aud 가 네이티브 앱 키인지 — 실제 토큰으로 확인해야 한다.
- 네이버·다음 메일로 잘 도착하는지 — 보내는 도메인(SPF·DKIM·DMARC) 준비 뒤 실제로 보내 본다.
