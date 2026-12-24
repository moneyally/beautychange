# '나' 탭·설정 화면 조사 보고서 (뷰티 카메라 앱, 2026-12-24)

대상: 10~20대 여성용 한국 뷰티 카메라·편집 앱(Flutter)의 '나' 탭.
방법: 웹 검색, 공식 문서(Apple·Google·Samsung·Adobe·각 앱 도움말·앱스토어 등록 정보), 한국 법령·공정위·개인정보위 자료를 확인했다.
표시: **[확인]** = 공식 문서나 1차 자료에서 직접 확인 / **[2차]** = 제3자 가이드·뉴스·법률 해설만 있음 / **[미확인]** = 못 찾음(추측 안 함).

---

## 0. 한눈에 보는 결론 (우선순위)

### P0 — 안 하면 심사 거절·과태료 위험 (꼭 넣기)
| # | 빠진 것 | 왜 | 근거 |
|---|---|---|---|
| 1 | **계정 삭제(탈퇴) 버튼을 앱 안에** (계정 화면에서 찾기 쉽게, '비활성화'만으론 안 됨, 처리 기간 안내, 끝나면 확인) | Apple 5.1.1(v)·Google Play 계정 삭제 정책 | [확인] Apple 가이드라인·「Offering account deletion」, Google Play 도움말 13327111 |
| 2 | **탈퇴 전 "구독은 앱스토어/플레이에서 따로 해지해야 계속 결제 안 됨" 안내 + 해지 화면 바로가기** | Apple FAQ가 직접 요구 | [확인] Apple 「Offering account deletion」 |
| 3 | **Apple 로그인 사용자 탈퇴 시 Sign in with Apple 토큰 회수(REST `/auth/revoke`)** | Apple 요구 | [확인] Apple TN3194·「Offering account deletion」 |
| 4 | **웹에서도 탈퇴 요청할 수 있는 페이지** (앱 이름·개발자 이름 표시, 앱으로 다시 안 보내고 거기서 요청) + Play Console 데이터 보안 양식에 링크 | Google Play 요구 | [확인] Google Play 도움말 13327111 |
| 5 | **'구매 복원(Restore Purchases)' 버튼** (사용자가 눌러서 시작 — 앱 켤 때 자동 복원만으론 거절 사례) | Apple 3.1.1 | [확인] 3.1.1 원문, [2차] 거절 통지 인용 포럼 |
| 6 | **구독 관리·해지 바로가기** (iOS: StoreKit `showManageSubscriptions` / Android: `play.google.com/store/account/subscriptions?sku=…&package=…`) | Google Play 구독 정책이 앱 안 해지 경로 요구, 한국 다크패턴 규제(취소·탈퇴 방해 금지) | [확인] Android 개발자 문서·Play 정책 9900533, [확인] 공정위 다크패턴(2025.2.14 시행) 보도 |
| 7 | **사업자 정보 표시** (상호·대표자·주소·전화·이메일·사업자등록번호·통신판매업 신고번호·호스팅 제공자 + 공정위 사업자정보 공개페이지 링크). 작은 화면은 '순차 표시 + 확인 방법'으로 대체 가능 | 전자상거래법 제10조 — 공정위가 **앱도 사이버몰**로 보고 앱 초기화면 미표시를 제재한 사례 있음(글램·당연시) | [확인] law.go.kr 공정위 결정문 |
| 8 | **청약철회(환불) 안내** — 결제 전·결제 화면·FAQ에 '가능 여부·기한(7일)·방법·효과', 디지털콘텐츠 제한하려면 '철회 불가 사실 표시 + 시험사용(무료 체험 등) 제공' | 전자상거래법 제13조 제2항·제17조 제2항 제5호·제6항 | [2차] 판례·논문 해설, 공정위 결정문 |
| 9 | **미성년자 결제 취소 안내** ("법정대리인 동의 없는 미성년자 결제는 본인·법정대리인이 취소할 수 있어요") | 공정위가 미고지에 시정명령·과태료 350만원 부과 사례 | [확인] law.go.kr 공정위 결정문, 참고: EPIK 유료약관 제6조 |
| 10 | **만 14세 미만 처리** — 가입 시 나이 확인, 14세 미만이면 법정대리인 동의(+확인), 아이가 읽기 쉬운 고지 | 개인정보보호법 제22조의2 (10대 대상 앱이라 필수 쟁점) | [확인] 법령·개인정보위 가이드라인(2022.7) |
| 11 | **개인정보 처리방침 링크를 앱 안에서 쉽게** (수집 항목·용도·보관/삭제·동의 철회·삭제 요청 방법 포함) | Apple 5.1.1(i) | [확인] Apple 가이드라인 원문 |

### P1 — 법·스토어와 직결되진 않지만 경쟁 앱이 다 갖춘 것 / 곧 필요한 것
| # | 빠진 것 | 근거 |
|---|---|---|
| 12 | **알림 설정 화면** — '서비스 알림'과 '광고·이벤트 알림'을 따로, 야간(21~08시) 광고 별도 동의, 동의일 표시(2년마다 재확인용) | [2차] 정보통신망법 제50조 해설 다수 |
| 13 | **AI 결과물 표시 설정/안내** — 지금 '보정 라벨'을 AI기본법 제31조(생성형 AI 사전 고지·결과물 표시)와 연결 | [2차] 과기정통부 보도·법률 해설(2026.1.22 시행, 유예 있음) |
| 14 | **저장 형식·화질** — HEIC/JPEG 선택(또는 '호환 우선'), 저장 해상도(일반/고화질), 편집본 내보내기 품질 | [확인] Apple HEIF 문서·Samsung HEIF/RAW, [확인] Photoshop Express JPEG 품질 슬라이더, [2차] B612 HD/HD+ |
| 15 | **위치·메타데이터 기본값** — 내보낼 때 위치 정보 기본 꺼짐(Lightroom 방식), 카메라 정보(EXIF) 유지 여부 | [2차] Adobe 직원 답변·Lightroom 안내 |
| 16 | **촬영 후 자동 저장 켜기/끄기** | [확인] BeautyPlus 도움말, [2차] B612 가이드 |
| 17 | **촬영 방법** — 볼륨 버튼으로 찍기, 화면 아무 데나 눌러 찍기, 손바닥 셀카, 떠다니는 셔터 | [확인] Samsung 카메라 설정 |
| 18 | **마지막 설정 기억(필터·뷰티 강도·모드)** = '설정 유지' | [확인] iPhone 'Preserve Settings', Samsung 'Settings to keep' |
| 19 | **기본 워터마크/로고 켜기·끄기** (유료 혜택이면 그렇다고 표시) + 날짜 스탬프 | [확인] BeautyPlus 'BeautyPlus Watermark' 토글, Samsung 'Watermark', [2차] Facetune·Wink·Picsart는 유료로 제거 |
| 20 | **셔터음 설정** (한국 판매 폰은 TTA 표준 때문에 기본 카메라 무음 불가 — 앱 무음은 법 위반 근거 없음, 다만 몰카 오해 주의 문구) | [확인] BeautyPlus 'Shutter Sound' 토글, [2차] TTA 표준(법적 구속력 없음) 보도 |
| 21 | **도움말/FAQ + 문의하기를 설정 안에** (구독 문의도 여기로) | [확인] EPIK 앱스토어 등록 '프로필 > 설정 > 문의하기', [2차] Facetune 'Settings > Contact us' |
| 22 | **내 데이터 열람·다운로드 요청** (개인정보 열람 요구권 제35조는 모든 처리자 대상, 전송요구권은 대기업 대상이라 지금은 의무 아님) | [2차] 법률 해설 |
| 23 | **연령 신호 API 대비** — Apple Declared Age Range(iOS 26), Google Play Age Signals(2026 전 세계 확대) | [확인] Apple 개발자 Q&A, Android 개발자 블로그 |

### P2 — 있으면 좋은 것
- 저장 위치/앨범 이름, 원본·편집본 '새 사본으로 저장' 여부(덮어쓰기 X 명시), 앱 캐시와 '내 작업(프로젝트)' 용량을 나눠 보여 주기, 설정 초기화(Samsung 'Reset settings'), 진동 피드백, 접근성(글자 크기·움직임 줄이기·색 대비 — 앱 안 별도 화면 대신 OS 설정 존중), 베타 기능(실험실) 토글, 앱 버전·업데이트 확인, 콘텐츠 자격 증명(Content Credentials) 같은 '편집 이력' 메타데이터.

---

## 1. 지금 우리 '나' 탭과 비교

| 지금 있음 | 판단 |
|---|---|
| 계정 줄(Apple/Google/Kakao/이메일 로그인) | Kakao·Google 같은 제3자 로그인만 주 계정으로 쓰면 Apple 4.8 '동등한 다른 로그인' 요구 → **Apple 로그인이 있으니 충족** [확인]. 계정 화면 안에 **탈퇴**를 둘 것(P0-1). |
| 구독 카드(PRO) | **구독 관리·해지 바로가기, 구매 복원, 다음 결제일·가격·자동 갱신 안내**가 같이 있어야 함(P0-5·6). |
| 크레딧 | Apple 3.1.1 원문: "인앱 구매로 산 크레딧은 만료되면 안 됨" [확인] → 유효기간을 두면 안 됨. 구독 보너스 크레딧처럼 기간 있는 건 '구매한 크레딧'과 구분 표시 권장. |
| 내 작업(휴지통 30일) | 좋음. 저장 공간 화면에서 용량과 함께 보여 주면 더 좋음. |
| AI 기록, 신고 기록 | 좋음. AI기본법 '생성형 AI 결과물' 표시와 연결(P1-13). |
| 원본도 저장 | BeautyPlus 'Save Another Original Photo'와 같음 [확인]. BeautyPlus는 "저장 공간을 더 씀" 경고를 붙임 → 우리도 붙이기. |
| 보정 라벨 | AI기본법 표시 의무와 연결해 '꺼도 되는지' 기준 정리 필요. |
| 위치 유지 | Lightroom은 내보낼 때 위치 정보 **기본 꺼짐** [2차] → 10대 사용자 안전상 기본 끄기 권장. |
| 앞카메라 좌우반전 | iPhone 'Mirror Front Camera', Samsung 'Save selfies as previewed', BeautyPlus 'Mirror the Front-Facing Camera' 모두 있음 [확인]. |
| 고화질 촬영(셔터음 경고) | 유지. |
| 격자 | iPhone Grid, Samsung Grid lines [확인]. 수평계(Level)도 고려. |
| 언어, 다크 모드, 캐시 삭제, 권한, AI 동의, 라이선스, 정책, 의견 보내기, 앱 공유, 정보 | 유지. **사업자 정보·청약철회 안내·처리방침**이 '정책' 안에 묻히면 안 됨(P0-7·8·11). |

**빠진 큰 묶음**: 탈퇴 / 구매 복원 / 구독 관리 바로가기 / 사업자 정보 / 환불(청약철회) 안내 / 미성년자 결제 취소 안내 / 14세 미만 처리 / 알림 설정 / 저장 형식·화질 / 자동 저장 / 촬영 방법(볼륨·터치) / 설정 기억 / 워터마크·날짜 / 셔터음 / 도움말·문의 / 데이터 열람 요청.

---

## 2. 카메라 설정 — 다른 앱은 이렇게

### iPhone 기본 카메라 [확인: Apple iPhone 사용 설명서]
- **Formats**: High Efficiency(HEIF/HEVC, 기본) vs Most Compatible(JPEG/H.264). 일부 기능은 High Efficiency 필요. 경로: 설정 > 카메라 > 포맷. (Apple 지원 116944)
- **Preserve Settings**: 마지막 카메라 모드·필터·조명·심도·Live Photo 설정을 다음에 열 때 유지.
- **Mirror Front Camera**: 미리보기처럼(반전 그대로) 셀카 저장.
- **Prioritize Faster Shooting**: 연속으로 빨리 누를 때 처리 방식 바꿔 더 많이 찍게(기본 켬).
- 그 밖에 Grid·Level·볼륨 버튼 연사 등은 사용 설명서 목차에 있음(세부 문구는 이번에 못 읽음 [미확인]).

### Samsung Galaxy 카메라 [확인: Samsung 지원 ANS10001353]
- Pictures: **Swipe Shutter**(연사/GIF), **Watermark**, **Advanced picture options**(HEIF·RAW 저장)
- Selfies: **Save selfies as previewed**, 스와이프로 카메라 전환
- General: **Grid lines**, **Location tags**, **Shooting methods**(볼륨 버튼·음성 명령·떠다니는 셔터·손바닥 보이기), **Settings to keep**(마지막 모드·셀카 각도·**필터** 기억), **Storage location**, **Shutter sound**, **Vibration feedback**
- Privacy: Permissions, **Reset settings**, About Camera, **Contact us**
- 타이머는 설정이 아니라 빠른 조작(Quick controls)에 있음.

### BeautyPlus [확인: BeautyPlus 도움말 — 지금은 feedback.pixocial.com으로 넘어감]
- **자동 저장**: Classic 카메라 모드에서만, 오른쪽 위 점 세 개 메뉴에서 켬.
- **Save Another Original Photo**: 원본 따로 저장(저장 공간 더 씀 경고).
- **BeautyPlus Watermark**: 설정에서 끄기.
- **Mirror the Front-Facing Camera**: 반전 끄기.
- **Shutter Sound**: 설정에서 끄기.

### B612 [2차: Guiding Tech 가이드]
- 기본은 갤러리에 **자동 저장 안 함** → 점 세 개 메뉴에서 **Auto Save** 켬.
- **High Resolution**: HD(약 600KB) → HD+(2~3MB).

### VSCO [2차]
- VSCO Capture: 사진 자동 저장 여부·해상도(12MP/48MP)를 Camera Settings에서 고름.

### SNOW·Meitu·Ulike·Wink·Epik
- 공식 도움말에서 카메라 설정 항목을 **찾지 못함 [미확인]**. Meitu는 저장 화면의 '로고 추가' 기본 켬·'원본 화질' 선택이 사용자 Q&A에만 있음 [2차, 신뢰 낮음].
- Wink: 내보내기 때 해상도·프레임·비트레이트 설정 가능(일본 앱스토어 설명) [확인: 앱스토어 등록 정보], 워터마크 없는 내보내기는 유료 혜택 [2차].

### 우리 앱에 넣을 카메라 설정 제안
| 항목 | 기본값 제안 | 참고 |
|---|---|---|
| 촬영 후 자동 저장 | 켬(아니면 첫 촬영 때 물어보기) | BeautyPlus·B612 |
| 마지막 설정 기억(필터·뷰티 강도·모드) | 켬 | iPhone·Samsung |
| 기본 필터 / 기본 뷰티 강도 | '마지막 값' 또는 사용자가 고정 | 위 '설정 유지'와 하나로 묶기 |
| 저장 형식 | JPEG(호환 우선), HEIC 선택 가능 | Apple·Samsung |
| 저장 화질 | 일반 / 고화질(용량 안내) | B612 HD/HD+ |
| 촬영 방법 | 볼륨 버튼 셔터 켬, 화면 터치 셔터 끔 | Samsung |
| 타이머 기본값 | 끔(카메라 화면에서 바꾸기) | Samsung은 설정이 아니라 빠른 조작 |
| 앞카메라 플래시(화면 플래시) | 카메라 화면 토글 | [미확인] 공식 설정 항목으로는 못 찾음 |
| 워터마크/로고·날짜 스탬프 | 끔(또는 무료는 켬·PRO는 끔이면 그 사실 표시) | BeautyPlus·Samsung |
| 셔터음 | 켬(끄면 "남을 몰래 찍지 마세요" 한 줄) | BeautyPlus·TTA 보도 |
| 격자·수평계 | 끔 | iPhone·Samsung |
| 진동 피드백 | 켬 | Samsung |
| 카메라 설정 초기화 | — | Samsung |

---

## 3. 편집·내보내기 설정
- **Photoshop Express** [확인: Adobe 도움말]: 워터마크, 이미지 크기 조절(비율 유지 프리셋), **JPEG 품질 슬라이더**(100%가 가장 좋지만 파일 큼, 내보내기·공유 때 적용), 저장 위치·파일 이름(고급), PNG/JPEG 선택.
- **Lightroom 모바일** [2차: Adobe 도움말 검색 요약 + Adobe 직원 답변]: 'Save copy to device'는 기본 설정으로 저장, 'Export as'에서 파일 종류·크기·품질 + 더 보기(메타데이터 포함, 카메라 정보, **위치 정보**, 파일 이름, 출력 선명도, 색 공간). iOS 위치 정보는 기본 꺼짐. Android는 공유 메뉴에서 **Content Credentials**·워터마크·메타데이터 포함 선택.
- **Meitu** [2차, 신뢰 낮음]: 저장 때 화질 슬라이더·'원본 화질' 선택.

**제안**: 설정 > 편집·내보내기 — 기본 내보내기 화질(일반/최고), 형식(JPEG/PNG/HEIC), 위치 정보 포함(기본 끔), 촬영 정보(EXIF) 유지(기본 켬), "편집본은 항상 새 사본으로 저장(원본 안 덮음)" 명시, 편집 이력·AI 사용 정보(Content Credentials 류) 넣기(P2).

---

## 4. 알림 설정 (한국 법)
- [2차, 여러 해설 일치] 정보통신망법 제50조:
  - 영리 목적 앱 푸시는 원칙적으로 **광고성 정보** → 사전 동의 필요.
  - **야간(21시~다음 날 8시)** 광고 전송은 **별도 동의**(제50조 제3항), 기준은 기기 도착 시각.
  - 동의받은 날부터 **2년마다 수신동의 여부 확인**(제50조 제8항) — 전송자 이름·동의 날짜·유지/철회 방법을 알림. 위반은 과태료 대상.
- **제안**: 설정 > 알림 — ① 서비스 알림(AI 작업 완료·구독 결제 안내 등, 광고 아님) ② 혜택·이벤트 알림(광고, 기본 끔) ③ 야간 혜택 알림(별도 동의, 기본 끔) ④ 각 동의 날짜 표시 ⑤ OS 알림 권한 꺼져 있으면 설정 바로가기.
- 한계: 방통위 안내서 원문은 못 봄 → 시행령·안내서 원문으로 다시 확인 필요.

---

## 5. 저장 공간 관리
- 공식 문서로 '저장 공간 화면' 구성을 정리한 경쟁 앱은 못 찾음 [미확인]. 근거 있는 건: BeautyPlus는 원본 저장 시 공간 경고, B612는 고화질 용량 차이 안내, Samsung은 저장 위치(내장/SD) 선택 [확인/2차].
- **제안**: 설정 > 저장 공간 — 캐시(지우면 다시 받음) / 내 작업(프로젝트) / 휴지통(30일, 지금 비우기) / AI 결과 임시 파일 따로 표시.

---

## 6. 구독·구매

### 구매 복원 [확인]
- Apple 3.1.1 원문: "인앱 구매로 산 크레딧·게임 화폐는 만료되면 안 되고, **복원 가능한 인앱 구매에는 복원 수단**을 둬야 한다."
- [2차] 거절 통지 인용: "'복원' 버튼을 두고 사용자가 누를 때 복원을 시작하라. 앱 실행 시 자동 복원으로는 해결 안 됨."
- Facetune: iOS 설정 아이콘 > "Restore purchases", Android "Restore My Purchases" [2차: Lightricks 도움말 요약].

### 구독 관리·해지 바로가기
- **iOS** [확인]: StoreKit `showManageSubscriptions(in:subscriptionGroupID:)`(SwiftUI `manageSubscriptionsSheet`). 웹 주소 `https://apps.apple.com/account/subscriptions`는 개발자들이 쓰고 심사 통과 사례는 있지만 **Apple 공식 문서엔 없음** [2차].
- **Android** [확인: Android 개발자 문서]: `https://play.google.com/store/account/subscriptions?sku=<productId>&package=<패키지명>` (만료 안 된 구독), 상품 모르면 `https://play.google.com/store/account/subscriptions`.
- **Google Play 구독 정책** [확인: Play 정책 도움말 9900533]: 구독 관리·해지 방법을 분명히 설명하고, **앱 안에서 온라인 해지 방법으로 가는 길**을 둬야 함(계정 설정에서 Play 구독 센터로 링크하면 충족).
- **Apple 3.1.2(c)** [확인]: 구독 권하기 전에 가격으로 무엇을 받는지 분명히 설명.
- **한국 다크패턴 규제** [확인: 2025.2.14 시행 보도]: 취소·탈퇴 방해 금지(가입보다 해지를 복잡하게 X), 숨은 갱신, 반복 간섭(7일 이상 안 보게 설정 가능하면 예외) 등. 정기결제 **가격 인상·무료→유료 전환**은 별도 명시 동의(제13조 제6항). 2026.10.6 공정위 가이드라인: 해지 시 설문 강제·챗봇/1:1 상담으로만 해지 → 방해 소지, 해지 버튼은 마이페이지처럼 한 번에 가는 곳 권고 [2차].
- **제안**: 구독 카드 안에 '다음 결제일·가격·자동 갱신 여부' + [구독 관리/해지] + [구매 복원] + [환불 안내].

---

## 7. 계정 삭제 (탈퇴)

### Apple [확인]
- 5.1.1(v): "계정 만들기를 지원하면 앱 안에서 계정 삭제도 제공해야 한다." 계정 중심 기능이 아니면 로그인 없이 쓰게.
- 「Offering account deletion in your app」:
  - 찾기 쉽게(보통 계정 설정 안).
  - **계정 기록 전체와 관련 개인정보 삭제** 제공 — '일시 비활성화'만은 부족.
  - 웹에서 마무리해야 하면 그 페이지로 **바로 가는 링크**.
  - 시간이 걸리면 알리고, 끝나면 확인을 줌. 현지 법 기한 준수.
  - 인앱 구매가 있으면 결제·해지가 어떻게 되는지 설명. **자동 갱신 구독이 있으면 "결제는 Apple로 계속되니 먼저 해지하라"고 알림.**
  - Sign in with Apple은 REST API로 토큰 회수, 서버 알림 처리.
  - (FAQ) 규제 산업이 아니면 전화·메일·고객센터로만 삭제하게 하면 안 됨.
- TN3194: `/auth/revoke`가 사용자 개입 없이 토큰을 없애는 유일한 방법. 토큰을 저장 안 했어도 삭제 요청은 처리해야 함.

### Google Play [확인: 도움말 13327111, 정책 10144311]
- 앱 안에 **눈에 띄는** 삭제 경로(계정 설정 등).
- **웹 링크**: 정상 동작, 앱/개발자 이름(스토어 표기 그대로), 거기서 바로 요청 가능(앱으로 돌려보내지 않음). Play Console 데이터 보안 양식에 입력.
- 계정 삭제 시 연결된 사용자 데이터도 삭제. 보안·사기 방지·법적 이유로 남기는 건 처리방침 등에 분명히 알림.
- 계정 '동결(freezing)'은 대체 안 됨.
- 계정 없이 쓰는 기능이 있어도 계정 만들기가 있으면 삭제 필요.
- 계정 말고 **일부 데이터만 삭제** 요청 경로도 보여 줄 수 있음.

### 경쟁 앱 [2차]
- Facetune: 계정 설정에서 삭제, 30일 안에 개인정보·사진 영구 삭제, 앱 지워도 구독은 안 끝남.
- Picsart: 앱 설정 > Delete Account, "삭제해도 구독은 안 끝나니 먼저 해지".
- VSCO: 설정 > Delete my account, 보안 문구 입력 후 삭제.

### 우리 앱 탈퇴 흐름 제안
계정 화면 > [계정 삭제] → ① 지워지는 것(내 작업·AI 기록·크레딧 소멸 — 구매 크레딧이면 환불 안내 필요)·남는 것(법정 보관 거래기록 등)과 기간 ② 구독 중이면 "앱스토어/플레이에서 먼저 해지" + 바로가기 ③ 확인 → 처리 → 완료 알림 ④ Apple 로그인이면 토큰 회수. 웹 탈퇴 요청 페이지 따로.

---

## 8. 개인정보·10대 보호

### 만 14세 미만 [확인: 법령·개인정보위]
- 개인정보보호법 **제22조의2**(2023.3.14 신설): 만 14세 미만 아동 개인정보는 **법정대리인 동의**, 동의 확인. 동의받으려고 법정대리인 이름·연락처만은 아이에게 받을 수 있음.
- 같은 조 제3항: 아이에게 알릴 때 **이해하기 쉬운 양식과 쉬운 말**.
- 개인정보위 「아동·청소년 개인정보 보호 가이드라인」(2022.7): 아이 혼자 한 동의는 효력 없음, 점검 결과 **나이 허위 입력 막는 조치 미흡**이 문제로 지적됨.
- **제안**: 가입 때 생년(또는 14세 이상 여부) 확인 → 14세 미만이면 법정대리인 동의(휴대폰 문자 확인 등) 또는 가입 제한, 아이용 쉬운 안내문 따로.

### 연령 신호 API [확인]
- Apple **Declared Age Range**(iOS 26~): 사용자가 나이대 공유 여부 결정, 법이 요구하는 지역에선 반드시 확인(18+ 앱도), iOS 26 미만에선 못 씀.
- Google **Play Age Signals API**: 2026.7 전 세계 개발자 확대 발표, 부모가 Family Link에서 아이 나이대(예: 16~17) 공유, 기본은 공유 안 함.
- **제안**: Flutter 쪽에서 두 API로 '10대면 기본값 더 안전하게'(위치 끔·공개 공유 제한·광고 알림 끔) 적용 검토.

### 정보주체 권리
- 열람(제35조)·정정·삭제(제36조)·처리정지(제37조)는 모든 처리자에 적용 → 처리방침에 행사 방법, 앱 설정에 **[내 정보 열람/다운로드 요청]** 버튼이 있으면 가장 쉬움 [2차].
- 전송요구권(제35조의2): 2025.3.13 신설, 민간 확대는 매출 1,800억 초과+민감·고유식별 5만 명↑ 또는 100만 명↑ 처리자 등, 민간 시행 2027.2.20 [2차] → **지금 규모에선 의무 아님**.
- Apple 5.1.1(i) [확인]: 처리방침에 수집 데이터·용도, 제3자(분석·광고 SDK 포함) 동등 보호, **보관/삭제 방침과 동의 철회·삭제 요청 방법**.
- Apple 5.1.4 [확인]: 미성년자로부터 사진 등 개인정보를 모으는 앱은 처리방침 필수, 아동 개인정보 법 준수.

### 미성년자 결제 [확인]
- 공정위 결정문: 미성년자와 계약할 때 "법정대리인 동의가 없으면 본인 또는 법정대리인이 취소할 수 있다"를 **알리지 않은 것**에 시정명령 + 과태료 350만 원.
- 참고(국내 경쟁 앱): EPIK 유료 이용약관 제6조 — 미성년자 동의 없는 구매 취소 가능, 성인 정보 도용 등 속임수면 취소 불가 [확인: terms.snow.me/EPIK/paid].
- 단, 앱마켓 결제는 취소 처리가 마켓 정책을 따른다고 약관에 적음(EPIK 제8조 제5항·제10조 제5항).

---

## 9. AI 표시 (보정 라벨과 연결)
- 인공지능기본법 2026.1.22 시행 [2차: 과기정통부 보도·법률 해설]: 제31조 ① 생성형 AI 기반임을 **사전 고지** ② 결과물이 생성형 AI로 만들어졌음을 **표시** ③ 딥페이크 결과물 표시·예술 창작 예외. 표시는 '주된 이용자의 연령'을 고려해 알아보기 쉽게. 기업 규제는 최소 1년 유예·지원데스크 언급, 정확한 유예 범위는 [미확인].
- **제안**: 'AI 동의' 화면에 사전 고지 문구, AI 생성·합성 결과물은 저장 때 표시(보이는 라벨 또는 메타데이터)를 기본으로 하고, '보정 라벨 끄기'가 AI 생성물 표시까지 끄지 않게 분리. 시행령·가이드라인 원문 확인 필요.

---

## 10. 접근성
- 장애인차별금지법 제21조: 전자정보를 만들고 배포하는 **민간 법인도** 장애인이 동등하게 접근하도록 수단 제공 [2차: 논문·판례 해설]. 모바일 앱 접근성 지침은 행안부 고시(2011-38호) → 국가표준(KS) 승격, 18개 세부 지침 [2차]. 표준 번호·강제 범위는 [미확인].
- **제안**: 앱 안에 별도 접근성 화면보다 OS 글자 크기·굵은 글씨·움직임 줄이기·스크린리더(버튼 이름표) 존중 → 설정에는 '움직임 효과 줄이기', '셔터 진동' 정도만.

---

## 11. 도움말·문의·버전·베타
- EPIK: 구독 문의는 "EPIK > 프로필 > 설정 > 문의하기" [확인: 한국 앱스토어 등록 정보]. Facetune: 설정 > Contact us [2차]. Samsung 카메라: 설정 안 Contact us·About [확인].
- **제안**: 설정 > 고객센터 — FAQ(구독·환불·복원·탈퇴·저장 안 됨), 1:1 문의(앱 버전·기기 자동 첨부), 공지사항, 앱 버전(최신 여부), 베타 기능(실험실).

---

## 12. 한국 법 표시 정리 (사업자 정보·청약철회)

### 사업자 정보 (전자상거래법 제10조) [확인: 공정위 결정문, 2차: 실무 해설]
- 초기 화면에 상호·대표자·영업소 주소·전화/이메일·사업자등록번호·호스팅 제공자 등(제1~6호), 이용약관은 연결 화면 가능.
- 공정위 **사업자정보 공개페이지를 초기 화면에 연결**(시행규칙 제7조 제2항).
- **앱도 사이버몰**: 앱 안에서 디지털콘텐츠('젬')를 판 '글램' 앱이 초기 화면 미표시로 제10조 위반, '당연시' 앱도 공개페이지 미연결로 위반.
- 휴대폰처럼 화면이 작으면 **순차 표시** 가능, 대표자·사업자등록번호·약관은 '확인 방법 표시'로 대체 가능.
- 참고: EPIK 한국 앱스토어 등록 정보에 사업자등록번호·전화·이메일·주소 표시 [확인].
- 주의: 전부개정 전자상거래법(2026.7.21 시행 표시) 이후 조문 번호·문구는 원문 재확인 필요.
- **제안**: '나' 탭 맨 아래(또는 설정 > 정보)에 '사업자 정보' 접기 영역 + 공정위 공개페이지 링크.

### 청약철회 [2차: 판례·논문 해설, 공정위 결정]
- 원칙: 계약서 받은 날부터 **7일** 안 철회(제17조 제1항). 표시·광고와 다르면 받은 날부터 3개월·안 날부터 30일(제17조 제3항).
- 디지털콘텐츠는 **제공이 시작됐고** + **'철회 불가' 사실 표시 + 시험사용 상품 제공 등 조치**(제17조 제6항)를 했을 때만 철회 제한(제2항 제5호). 조치 안 했으면 제한 못 함.
- 나눠 쓰는 디지털콘텐츠(예: 크레딧 묶음)는 **안 쓴 부분** 7일 안 철회 방해 금지 시정명령 사례.
- 계약 전 고지(제13조 제2항): 청약철회 기한·행사 방법·효과 등.
- 공정위 2026.11.6 소비자보호지침 개정안 행정예고 — 청약철회·다크패턴·사이버몰 표시 해석 구체화(확정 여부 [미확인]).
- 참고 문구 사례: EPIK 유료약관 제8조(7일·사용분 제외는 구매 때 고지), 제10조(3영업일 내 같은 결제수단 환불), 단 "AI 서비스 결제는 환불 불가" 조항도 있음 — 우리 앱에 그대로 베끼면 제17조와 부딪칠 수 있어 법률 검토 필요.
- **제안**: 결제 화면·구독 카드·FAQ에 "결제 후 7일 안, 쓰지 않은 크레딧/기간은 철회 가능 / 쓴 부분은 철회 불가(무료 체험 제공) / 앱마켓 결제는 마켓 환불 절차" 안내 + 별도 '유료 이용약관'.

---

## 13. 못 찾은 것 (추측 안 함)
- SNOW·B612·Meitu·Ulike·Wink·Epik·Picsart의 **설정 화면 항목 전체 목록**(공식 도움말에 없음 또는 JS 페이지라 못 읽음). 실제 앱 화면을 직접 보는 게 확실함.
- Instagram 카메라 설정('원본 저장' 외) 공식 문서.
- iPhone '볼륨 버튼 연사'·'격자'·'수평계' 문구(사용 설명서 페이지가 목차만 읽힘).
- 앞카메라 화면 플래시·터치 촬영을 '설정 항목'으로 둔 뷰티앱 공식 근거.
- 방통위 광고성 정보 안내서 원문, 전자상거래법 시행령 미성년자 고지 조문 번호, AI기본법 유예 범위, KS 모바일 앱 접근성 표준 번호.

---

## 출처
**Apple**
- App Review Guidelines(3.1.1·3.1.2(c)·4.8·5.1.1(i)(v)·5.1.4): https://developer.apple.com/app-store/review/guidelines/
- 5.1.1 계정 삭제 안내(한국어): https://developer.apple.com/kr/help/app-review/guideline-reference/5-1-1-account-deletion
- Offering account deletion in your app: https://developer.apple.com/support/offering-account-deletion-in-your-app
- TN3194 Sign in with Apple 토큰 회수: https://developer.apple.com/documentation/technotes/tn3194-handling-account-deletions-and-revoking-tokens-for-sign-in-with-apple
- showManageSubscriptions: https://developer.apple.com/documentation/storekit/appstore/showmanagesubscriptions(from:subscriptiongroupid:)
- apps.apple.com/account/subscriptions 사용 포럼: https://developer.apple.com/forums/thread/770323
- 복원 버튼 거절 인용 포럼: https://developer.apple.com/forums/thread/730977 , https://developer.apple.com/forums/thread/130231
- HEIF/HEVC(Formats): https://support.apple.com/116944
- iPhone 카메라 설정(Preserve·Mirror·Faster Shooting): https://support.apple.com/guide/iphone/save-camera-settings-iph62000de98/ios , https://support.apple.com/en-kg/guide/iphone/change-advanced-camera-settings-iphb362b394e/15.0
- Declared Age Range / 연령 인증 Q&A: https://developer.apple.com/kr/support/age-assurance/

**Google**
- 계정 삭제 요구 사항: https://support.google.com/googleplay/android-developer/answer/13327111
- 사용자 데이터 정책: https://support.google.com/googleplay/android-developer/answer/10144311
- 구독 정책: https://support.google.com/googleplay/android-developer/answer/9900533
- 구독 딥링크: https://developer.android.com/google/play/billing/subscriptions
- Play Age Signals API: https://android-developers.googleblog.com/2026/07/google-play-age-signals-api-safer-experiences.html

**기기·경쟁 앱**
- Samsung 카메라 설정: https://www.samsung.com/us/support/answer/ANS10001353
- BeautyPlus 자동 저장: https://support.beautyplus.com/hc/en-us/articles/360062904713-How-can-I-save-photos-automatically-after-capturing
- BeautyPlus 원본 저장: https://support.beautyplus.com/hc/en-us/articles/1500000861401-How-can-I-save-the-original-photos
- BeautyPlus 워터마크: https://support.beautyplus.com/hc/en-us/articles/360061148973-How-can-I-remove-the-watermark
- BeautyPlus 반전: https://support.beautyplus.com/hc/en-us/articles/5962198745111-My-photo-looks-reversed-after-capturing
- BeautyPlus 셔터음: https://support.beautyplus.com/hc/en-us/articles/360061148993-How-do-I-turn-off-the-shutter-sound
- B612 가이드(2차): https://www.guidingtech.com/how-to-use-b612-camera-app/
- Facetune FAQ: https://facetuneapp.com/faq , 복원: https://lightricks.zendesk.com/hc/en-us/articles/6097145504786-Troubleshooting-Facetune-VIP-Access-Issues , 안전/삭제: https://facetuneapp.com/is-facetune-safe
- Picsart 계정 삭제: https://support.picsart.com/hc/en-us/articles/360002256137-Deleting-your-account , 데이터 관리: https://support.picsart.com/hc/en-us/articles/360017946998-How-can-I-manage-my-data
- VSCO Capture: https://www.vsco.co/capture , VSCO 삭제(2차): https://www.technobezz.com/how-to-delete-your-vsco-account
- Lightroom 모바일 내보내기: https://helpx.adobe.com/lightroom-cc/using/save-and-export-photo-ios.html , 위치 정보(커뮤니티): https://community.adobe.com/t5/lightroom-ecosystem-cloud-based-discussions/export-location-on-lightroom-ios/m-p/11492131/highlight/true
- Photoshop Express 환경설정: https://helpx.adobe.com/photoshop-express/mobile/apply-settings/preferences.html
- Wink 앱스토어: https://apps.apple.com/jp/app/id1594288016?mt=8 , 리뷰(2차): https://videoconverter.wondershare.com/reviews/wink-review.html
- EPIK 한국 앱스토어: https://apps.apple.com/kr/app/epik-%EC%97%90%ED%94%BD-ai-%EC%82%AC%EC%A7%84-%EC%98%81%EC%83%81-%ED%8E%B8%EC%A7%91/id1577705074 , 유료 이용약관: https://terms.snow.me/EPIK/paid
- Meitu Q&A(2차, 신뢰 낮음): https://www.pconline.com.cn/ask/59232.html

**한국 법·기관**
- 공정위 결정(앱 초기화면 사업자 표시·디지털콘텐츠 청약철회): https://www.law.go.kr/LSW/ftcInfoP.do?ftcSeq=711 , https://www.law.go.kr/LSW/ftcInfoP.do?ftcSeq=753
- 공정위 결정(미성년자 취소 고지 미이행 과태료): https://www.law.go.kr/LSW/ftcInfoP.do?ftcSeq=939
- 전자상거래법(위키문헌, 2026.7.21 시행 표시): https://ko.wikisource.org/wiki/%EC%A0%84%EC%9E%90%EC%83%81%EA%B1%B0%EB%9E%98_%EB%93%B1%EC%97%90%EC%84%9C%EC%9D%98_%EC%86%8C%EB%B9%84%EC%9E%90%EB%B3%B4%ED%98%B8%EC%97%90_%EA%B4%80%ED%95%9C_%EB%B2%95%EB%A5%A0_(%EC%A0%9C21312%ED%98%B8)
- 청약철회 제한(판결 해설): https://www.scourt.go.kr/sjudge/1687581268434_133428.pdf , 논문: https://repository.klri.re.kr/bitstream/2017.oak/8961/1/17727k.pdf
- 사업자정보 표시 실무(2차): https://thecheck.co.kr/online-shop-business-info-display/
- 다크패턴 규제 시행(2025.2.14): https://www.lawtimes.co.kr/news/articleView.html?idxno=205545 , Q&A: https://www.newsis.com/view/NISX20250213_0003063585
- 다크패턴 가이드라인(2026.10): https://www.lawtimes.co.kr/news/articleViewAmp.html?idxno=228371 , https://www.seoul.co.kr/news/economy/2026/10/06/20261006500113
- 소비자보호지침 개정안 행정예고(2026.11): https://www.lawtimes.co.kr/news/articleView.html?idxno=230113
- 개인정보보호법 제22조의2(법제처 영문/국문): https://elaw.klri.re.kr/kor_service/lawViewMultiContent.do?hseq=62389
- 아동 개인정보(개인정보 포털): https://www.privacy.go.kr/front/campaign/campaignChild.do , 가이드라인 점검 보도: https://m.korea.kr/briefing/pressReleaseView.do?newsId=156515904
- 전송요구권(2차): https://www.daeryunlaw.com/newsletter/news/158 , https://www.bkl.co.kr/law/insight/newsletter/6469
- 광고성 정보(2차): https://blog.bizgo.io/trend/marketing-consent-advertising-message-guide/ , https://www.pushwoosh.com/blog/privacy-compliant-push-korea/
- AI기본법 제31조: https://m.korea.kr/news/reporterView.do?newsId=148959404 , https://www.lawtalk.co.kr/posts/161692 , 시행령: https://www.mofa.go.kr/upload/cntnts/www/인공지능 발전과 신뢰 기반 조성 등에 관한 기본법 시행령.pdf
- 촬영음 TTA 표준(2차): https://www.newsis.com/view/NISX20231106_0002510974 , https://supple.kr/news/cmry1t1pn003d9az2z23gwhst
- 장애인차별금지법 제21조·모바일 접근성(2차): https://www.scourt.go.kr/sjudge/1773799225853_110025.pdf , https://koreascience.kr/article/JAKO201415139871810.pdf
