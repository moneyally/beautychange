# 정책 문서 (2026-12-20 초안)

| 원본 | 웹페이지 (생성물, `bc_tool gen`) |
|---|---|
| `privacy_ko.md` 개인정보 처리방침 | `site/legal/privacy.html` |
| `terms_ko.md` 이용약관 | `site/legal/terms.html` |
| `ai_policy_ko.md` AI 기능 이용 정책 | `site/legal/ai-policy.html` |
| `account_deletion_ko.md` 계정 삭제 안내 (Google Play 필수) | `site/legal/delete-account.html` |
| | `site/legal/index.html` (목록) |

- 웹페이지는 `ssot/design_tokens.json` 색·간격·글자를 그대로 써서 앱과 같은 모양이다 (밝은·어두운 모드). 외부 글꼴·스크립트 없음.
- `.html` 은 직접 고치지 않는다. `.md` 를 고치고 `bc_tool gen`.
- `bc_tool check` 는 `{{채울 칸}}` 이 남으면 경고, `check --release` 는 오류로 막는다.
- **2026-12-20 공정위(2025 개정 전자상거래법·다크패턴 지침)·App Store 3.1.2·Google Play 계정 삭제 요건까지 맞췄다. 그래도 공개 전 변호사 검토를 한 번 받는다.** 개인정보보호위원회 작성지침(2026.4 개정분)·전자상거래법·콘텐츠이용자보호지침과 대조를 한 번 받는다.

## 공개 전 채울 것 (오너)

1. 운영자 정보: 상호, 대표자, 주소, 사업자등록번호, 통신판매업 신고번호, 이메일, 전화, 개인정보 보호책임자
2. 서버 업체·국가 (한국 서울이면 국외 이전 표에서 서버 줄 삭제)
3. ~~AI 처리 업체~~ → OpenAI 로 정함 (최대 30일 보관, 학습 안 씀). 보관 0 승인을 받으면 문서를 고친다.
4. 기능 사용 기록 보관 개월 수 (분석 도구를 정할 때)
5. 시행일
6. 올릴 곳(https 주소) → `ssot/app.yaml links.terms / privacy / support` 에 넣기. 넣으면 결제 화면·설정에 버튼이 생긴다.

## 스토어·공정위 제출 체크리스트

**Apple App Store**
- [ ] App Store Connect '개인정보 처리방침 URL' = privacy.html, 앱 설명 끝에 이용약관(EULA)·개인정보 링크 (가이드라인 3.1.2 — 앱 안 결제 화면과 설명 둘 다)
- [x] 결제 화면에 상품 이름·기간·가격·체험 조건, 구매 복원 버튼
- [ ] 결제 화면 이용약관·개인정보 버튼 — `app.yaml links` 를 채우면 생긴다
- [x] 앱 안 계정 삭제 (5.1.1(v)) — 로그인 기능과 같이 출시
- [ ] 앱 개인정보 라벨: 아래 표대로 입력

**Google Play**
- [ ] 개인정보 처리방침 URL, 데이터 보안 양식(아래 표), 계정 삭제 URL = delete-account.html
- [x] 구독 해지 안내·구독 관리 바로가기

**공정거래위원회 (전자상거래법)**
- [ ] 사업자 정보(상호·대표자·주소·전화·이메일·사업자등록번호·통신판매업 신고번호·호스팅 제공자) — 약관 끝에 있음. 앱 설정 '앱 정보'에도 약관 링크로 닿게 둔다
- [ ] 통신판매업 신고 (관할 구청)
- [x] 청약철회 제한 사전 고지, 무료체험 유료 전환 고지, 해지 방해 금지

## 앱 개인정보 라벨 / 데이터 보안 양식에 적을 내용

| 데이터 | 수집 | 이용자와 연결 | 추적 | 목적 |
|---|---|---|---|---|
| 사진 (AI 기능 때만) | 예 | 예 | 아니요 | 앱 기능. 처리 후 삭제, 선택 사항 |
| 구매 기록 | 예 | 예 | 아니요 | 앱 기능 |
| 사용자 ID (앱이 만든 무작위 값·로그인 식별값) | 예 | 예 | 아니요 | 앱 기능 |
| 제품 상호작용(기능 사용 이벤트) | 예 | 아니요 | 아니요 | 분석 (분석 도구를 붙일 때) |
| 오류 기록 | 예 | 아니요 | 아니요 | 앱 기능 (오류 보고 도구를 붙일 때) |
| 진단 정보 (Google ML Kit: 기기·앱 정보, 성능, 오류 코드) | 예 | 아니요 | 아니요 | 분석. 얼굴 찾기·사람 구분 부품이 Google 로 직접 보냄, 끌 수 없음. 사진·얼굴 정보는 안 보냄 |
| 기기 또는 기타 ID (Google ML Kit: 설치별 식별값, 안드로이드 피사체 찾기는 기기 식별값) | 예 | 아니요 | 아니요 | 분석. 위와 같음 |
| 위치·연락처·건강·금융 정보 | 아니요 | | | |

ML Kit 두 줄의 근거 (2026-12-26 확인): [Android](https://developers.google.com/ml-kit/android-data-disclosure) · [iOS](https://developers.google.com/ml-kit/ios-data-disclosure) · [약관](https://developers.google.com/ml-kit/terms).
'이용자와 연결 아니요'는 Google 이 '사람이나 기기를 콕 집으려는 값이 아니다'라고 적은 데 따른 것이다. ML Kit 판을 올리면 다시 본다.

Google 양식: 전송 중 암호화 '예', 삭제 요청 가능 '예'(계정 삭제 URL).

## 약속 대조표 — 문서에 적은 것 ↔ 앱이 실제로 하는가

문서에 적은 약속은 코드가 지켜야 한다. 출시 전 전부 ✅ 여야 한다.

| 약속 | 어디 | 상태 |
|---|---|---|
| 기본 보정은 휴대폰 안에서만 | 엔진 구조 | ✅ |
| 저장 시 위치 정보 기본 삭제 | `keepLocation=false` 기본값. 원본은 JPEG·HEIC·PNG·WebP 에서 지우고, 지울 수 없는 형식은 넣지 않고 알림 (시험 있음) | ✅ |
| 저장한 영상에 찍은 곳이 안 남음 | Android `VideoPlace.kt` (시험 있음), iOS 는 새로 묶어서 안 옮겨짐 | ⏳ 실제 폰에서 찍은 영상으로 확인 |
| AI 동의 없이는 사진이 폰 밖으로 안 나감 — 시스템 백업·새 폰으로 옮기기 포함 (ADR 0069) | 매니페스트·`data_extraction_rules.xml`·`AppDelegate.swift` (`bc_tool check` 가 봄) | ⏳ 실제 폰에서 백업 확인 |
| Google ML Kit 이 보내는 진단 정보를 알림 | 방침 제3조 7항·제5조·제7조 | ✅ |
| 올해 15살부터 이용, 그 아래는 시작 안 됨 (ADR 0044) | 온보딩 나이 단계 + 서버 `too_young` (시험 있음) | ✅ |
| 계정 삭제 메뉴 | 내 정보 > 계정 > 계정 삭제 (로그인했을 때) | ✅ 화면·서버 삭제 (ADR 0026) |
| 결제·환불·구독 관리 바로가기 | 내 정보 | ✅ |
| AI 동의 전에는 사진 안 보냄 | AI 기능 숨김 상태 | ⏳ S5: 동의 화면 → 업로드 |
| AI 동의 거두기 (설정 > 개인정보 · 권한) | — | ❌ S5 에서 만들 것 |
| 운영자 서버 AI 사진 24시간 삭제 | `ai_jobs.expires_at` + `AiService::sweep` (시험 있음) | ✅ |
| 업체 보관 기간 = 문서에 적은 값 | OpenAI 최대 30일, 방침·동의 문구에 적음 | ✅ |
| 만 18세 미만 AI 이용은 보호자 동의 확인 | 첫 AI 동의 창의 단추가 '보호자 동의 받았어요' (시험 있음) | ✅ |
| 결제 화면에 청약철회 제한 고지 (전자상거래법 17조 2항) | 결제 화면 `paywallWithdrawNote` (시험 있음) | ✅ |
| 무료체험 전 종료일·금액·해지 방법 고지 | 결제 화면 `paywallTrialDisclosure` | ✅ |
| 해지 방해 없음 (해지 화면 바로 열기) | 내 정보 > 구독 관리 | ✅ |
| 연간 중도 해지 환불(이용분 + 10% 공제) | Google Play 콘솔 수동 환불 | ⏳ 운영 절차로 (S6 에서 고객센터 도구) |
| AI 실패·거절 시 크레딧 안 깎음 | 서버 원장 | ⏳ S5 |
| AI 거절 목록(타인 동의 없는 합성 등) 서버가 막음 | — | ❌ S5 |

## AI 업체와 '24시간' 약속

- OpenAI API 는 기본으로 요청 내용을 최대 30일 보관한다(남용 감시). 보관 0(ZDR)은 OpenAI 승인이 필요하고, 2026-08 발표로 일부 최신 모델은 30일 보관이 필수가 된다.
  https://developers.openai.com/api/docs/guides/your-data · https://openai.com/index/offering-zero-data-retention-for-frontier-models
- fal 은 요청마다 보관 시간(`X-Fal-Object-Lifecycle-Preference`)과 입출력 저장 끄기(`X-Fal-Store-IO: 0`)를 정할 수 있다. https://fal.ai/docs/documentation/model-apis/media-expiration
- 그래서 업체를 정할 때 '업체 보관 기간'을 문서·앱 동의 문구(`aiConsentBody`)와 같이 고친다.
