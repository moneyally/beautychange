# AI 사진 생성·말로 고치기 입력창 UX 조사 (2025~2026)

조사일: 2026-12-24 · 방법: 웹 검색 + 공식 문서 직접 열기. 공식 문서로 확인한 것은 **[확인]**, 앱스토어 설명·기사로만 본 것은 **[2차]**, 못 찾은 것은 **[미확인]**으로 표시했어.
(Canva·Midjourney·Picsart 고객센터 페이지는 직접 열기가 403 으로 막혀서 검색 요약만 썼음 → [2차] 처리.)

---

## 0. 결론 먼저

1. **대세는 "채팅 한 줄 입력 + 사진 붙이기 + 칩"**. ChatGPT·Gemini·구글 포토는 대화형(이어서 고치기), 메이투·픽스아트·하이픽·윙크는 "편집 도구 안의 한 줄 입력(브러시로 영역 → 말로 바꾸기)" 형태.
2. **"남의 프롬프트 가져다 쓰기"는 버튼 3종 패턴**: Midjourney 의 *Use Prompt / Use Image / Use Style* · ChatGPT 의 *공유 → 프롬프트 템플릿 → 링크 복사* · CapCut/Dreamina 의 프롬프트 라이브러리(열어서 값만 바꿔 생성).
3. **비용은 누르기 전에 보여 준다**: Canva Dream Lab 은 "지금 요청이 얼마 드는지" 사용량 막대에 표시, CapCut 은 성공 시에만 차감·부족하면 "크레딧 부족 + 구매".
4. **붙여넣기는 OS 규칙이 핵심**: iOS 16+ 는 코드로 클립보드를 읽으면 "붙여넣기 허용?" 창이 뜸 → 시스템 붙여넣기 버튼(UIPasteControl)·편집 메뉴로만 읽어야 창이 안 뜸. 안드로이드 12+ 는 읽을 때 "OO 앱이 클립보드에서 붙여넣음" 토스트, 13+ 는 복사 때 시스템이 미리보기를 띄우므로 앱이 따로 "복사됨" 토스트를 띄우면 중복.
5. **안전**: 실제 인물 성적 합성·미성년 성적 콘텐츠는 모든 회사가 금지(구글은 문서로 명시). 한국은 2024-10 성폭력처벌법 개정으로 딥페이크 **제작만으로도** 처벌, 소지·시청도 처벌. 구글 플레이는 AI 생성 앱에 **앱 안 신고 버튼 필수**, 애플은 AI 콘텐츠 생성 앱에 **필터링 방법 필수**.
6. **Flutter 클립보드 이미지**: `super_clipboard`(MIT, 6개 플랫폼) 또는 `pasteboard`(Apache-2.0, Android·iOS 지원) 사용 가능. 글자 붙여넣기는 Flutter 기본 `Clipboard`, 키보드 이미지(안드로이드 GIF/스티커 키보드)는 기본 `TextField.contentInsertionConfiguration`, 공유는 `share_plus`(BSD-3).

---

## 1. 앱별 입력창 방식

| 앱 | 입력창 모양 | 확인된 기능 | 근거 |
|---|---|---|---|
| **ChatGPT** | 대화 스레드(이어서 말로 고침) + 별도 **Images 탭** | 비율 메뉴 선택(또는 말로), **템플릿**(포스터·로고 등에서 시작 → 세부 수정), 후속 질문에 **선택지 버튼 or 직접 입력**, 모바일 **Edit → 영역 표시 후 코멘트**, **Remove 브러시**(실행취소·붓 크기), **참조 사진 저장 후 `@이름`으로 다시 쓰기**, 모바일 전용 **Sketch**(@ → 스케치), 만든 그림은 Images 에 자동 모음, **공유 → 프롬프트 템플릿 → 링크 복사**, 남은 사용량 % 표시(정확한 장 수는 아님) | [확인] [OpenAI 도움말 Images in ChatGPT](https://help.openai.com/en/articles/11084440-images-in-chatgpt) |
| **Gemini 앱** | 대화 + 도구 메뉴 "이미지 만들기" | 템플릿 고르기 or 입력, **참조 사진 업로드·여러 장 합치기**, **한 번에 최대 4장**(Pro/Ultra 10장), 편집기 도구 **Describe(말로)·Restyle·Select(길게 눌러 영역)·Resize(비율)·Erase(브러시)**, 실행취소/다시, **`@저장한 스타일 이름`**, 프롬프트 팁(동사로 시작·스타일·주체·동작·배경), **편집은 18세 이상만**, 위반 감지 시 이미지 삭제될 수 있음 | [확인] [Gemini 도움말](https://support.google.com/gemini/answer/14286560?hl=en) · [Nano Banana 팁(구글 블로그)](https://blog.google/products/gemini/nano-banana-tips/) |
| **Google 포토 "Help me edit"** | 편집기 안 한 줄(타이핑 or 음성) | 2025-08 픽셀10 → 2025-09 미국 안드로이드 → 2025-11 iOS. 배경 바꾸기·물건 넣기 등 말로 | [확인] [구글 블로그(안드로이드)](https://blog.google/products/photos/android-conversational-editing-google-photos/) · [구글 블로그(예시 10개)](https://blog.google/products-and-platforms/products/photos/how-to-tips-editing-prompts/) · [9to5Google iOS](https://9to5google.com/2025/11/11/google-photos-help-me-edit-ios-nano-banana/) |
| **Apple Image Playground** | 칩 조합형(글 입력 + 개념 칩) | 최대 7개 요소 조합, 개념 칩(테마·표정·의상·소품·장소), 사진 속 사람 고르기, 스타일 **애니메이션·일러스트·스케치**(실사 없음), ChatGPT 스타일·"Any Style"(스타일을 말로), 결과 아래에서 추가 입력으로 고치기 | [확인] [애플 Mac 사용 설명서](https://support.apple.com/en-mn/guide/mac-help/mchld5412d00) · [Vision Pro 설명서](https://support.apple.com/guide/apple-vision-pro/tan08caf3fa1/visionos) · [2차] [Engadget](https://engadget.com/2286648/what-is-image-playground-app-how-to-use) |
| **Picsart** | 프롬프트 바 + 스타일 필터 | 48개 스타일 필터가 프롬프트 바에 붙음, 비율 1:1·9:16·16:9·4:3·**Auto**, **AI Replace = 브러시로 칠하고 무엇으로 바꿀지 입력** | [2차] [Picsart 생성기 페이지](https://picsart.com/ai-image-generator) · [고객센터 AI 생성기](https://support.picsart.com/hc/en-us/articles/9242210898589-How-do-I-use-the-AI-Image-Generator) · [AI Replace](https://support.picsart.com/hc/en-us/articles/9813819557021-How-do-I-use-AI-Replace) (직접 열기 403) |
| **Meitu(메이투)** | 편집 도구 안 입력 | "AI Modify: 글을 입력하면 화면을 자연스럽게 바꿈", AI Expand(바깥 채우기), AI Edit "Regenerate·빠른 명령", AI Replace/Remove 스마트 선택 | [2차] [MS 스토어](https://apps.microsoft.com/store/detail/9P92JZM0JCLT) · [앱스토어(독일)](https://apps.apple.com/de/app/id416048305) |
| **Wink**(메이투) | 부분 다시 그리기 | "Partial Redraw 가 프롬프트를 지원해 고른 부분을 정확히 바꿈" | [2차] [앱스토어](https://apps.apple.com/us/app/1594288016) |
| **Hypic**(바이트댄스) | AI Editor 한 줄 | "간단한 프롬프트로 어떤 사진이든 편집", **참조 사진 지원**(폴라로이드 등) | [2차] [앱스토어(일본)](https://apps.apple.com/JP/app/id1644042837) |
| **SNOW / EPIK**(네이버 스노우) | **프롬프트 없음 — 테마(템플릿) 선택 + 셀카 여러 장** | AI 프로필: 셀카 10~20장 → 테마별 결과, "얼굴 한 명만" 안내. EPIK AI 졸업앨범: 셀카 8~12장 → 60장, 유료 패키지 | [2차] [SNOW 앱스토어](https://apps.apple.com/kr/app/snow-%EC%8A%A4%EB%85%B8%EC%9A%B0-ai-%ED%94%84%EB%A1%9C%ED%95%84-%EA%B3%A0%ED%99%94%EC%A7%88-%EC%B9%B4%EB%A9%94%EB%9D%BC/id1022267439) · [TechCrunch EPIK](https://techcrunch.com/2023/10/06/ai-app-epik-hits-no-1-on-the-app-store-for-its-viral-yearbook-photo-feature) |
| **CapCut / Dreamina** | 프롬프트 + 프롬프트 라이브러리 | 미리 만든 프롬프트를 열어 주제·스타일·조명만 바꿔 생성, 크레딧 성공 시 차감·부족하면 "크레딧 부족 + 구매", 매일 무료 크레딧 | [2차] [CapCut 크레딧 도움말](https://www.capcut.com/help/how-to-use-credits) · [Dreamina 앱스토어](https://apps.apple.com/gb/app/id6749606485) |
| **Canva (Dream Lab / Craft)** | 프롬프트 + 참조 사진 | 프롬프트당 4장, 참조 사진 최대 12장(PNG/JPG), 참조 사용 방식 드롭다운, "차 파란색으로" 같은 후속 지시, **사용량 막대가 이번 요청 비용까지 표시** | [2차] [Canva Dream Lab 도움말](https://www.canva.com/help/generate-with-dreamlab/) · [Canva Craft](https://www.canva.com/help/canva-craft/) (직접 열기 403) |
| **Midjourney 웹(모바일 브라우저)** | 상단 Imagine 바 + Explore 피드 | 피드 그림마다 **Use Image(참조로) / Use Style(스타일 참조) / Use Prompt(글을 입력창에)**, Remix Subtle/Strong | [2차] [MJ 문서 Explore](https://docs.midjourney.com/docs/explore-page) · [Web vs Discord](https://docs.midjourney.com/hc/en-us/articles/33329300781837-Web-vs-Discord) (직접 열기 403) |
| **Adobe Firefly 모바일** | 프롬프트 + 아래 설정 패널 | 비율(정사각·4:3·3:4·16:9·세로 9:19), 콘텐츠 종류(아트/사진/자동)·카메라 각도·스타일, 모델마다 설정 다름 | [확인] [Adobe 도움말 비율](https://helpx.adobe.com/firefly/mobile/generate-images-with-text-to-image/customize-generated-images/set-aspect-ratio-of-images.html) |
| **Lensa / Remini** | 셀카 업로드 → 결과 팩(프롬프트 거의 없음) | Lensa: 아바타 전에 18세 이상 체크박스, 그래도 노출 결과 사고(2022) / Remini: 프롬프트 UX 공식 자료 못 찾음 | [2차] [TechCrunch Lensa](https://techcrunch.com/2022/12/06/prisma-ai-regulation) · [MIT Tech Review](https://www.technologyreview.com/2022/12/12/1064751/the-viral-ai-avatar-app-lensa-undressed-me-without-my-consent/) · [미확인] Remini |

### 부정 프롬프트(빼고 싶은 것)
- **새 모델은 따로 칸을 없애는 추세**: Ideogram 은 4.0/4.5 에서 부정 프롬프트 칸을 없애고 "빼고 싶은 것의 반대를 긍정으로 쓰라"고 안내(모델이 부정을 잘 못 알아듣기 때문). [확인] [Ideogram 문서](https://docs.ideogram.ai/using-ideogram/generation-settings/negative-prompt) · [부정 다루기](https://docs.ideogram.ai/using-ideogram/getting-started/prompting-guide/4-handling-negatives)
- ChatGPT·Gemini·Firefly 모바일 도움말에도 부정 칸은 없음 [미확인=문서에 없음]. → **우리 앱도 칸으로 두지 말고 "빼고 싶은 것" 칩(예: "안경 없이", "보정 과하지 않게")을 서버에서 긍정 문장으로 바꿔 넣는 방식**이 맞음.

### 사진 여러 장·장 수
- Gemini 4장(유료 10장), Canva 4장, EPIK 60장 팩. 우리처럼 크레딧이면 **기본 1장 + "4장 받기(크레딧 x4)" 선택**이 흔한 형태.

---

## 2. 복사·붙여넣기 OS 규칙 (공식 문서)

### iOS
- iOS 16+ : 앱이 **코드로** 클립보드를 읽으면 "붙여넣기 허용" 창이 뜸. 사용자가 **시스템 붙여넣기 버튼(UIPasteControl)·편집 메뉴의 붙여넣기·⌘V** 로 붙이면 안 뜸. Info.plist 키로 끌 수 없음. [확인] [애플 UIPasteControl 문서](https://developer.apple.com/documentation/uikit/uipastecontrol) · [애플 포럼(Info.plist 키 없음)](https://developer.apple.com/forums/thread/713770) · [MacRumors iOS 16.1 앱별 설정](https://macrumors.com/2022/10/17/ios-16-1-paste-from-other-apps-settings)
- iOS 16.1 부터 설정 > 앱 > "다른 앱에서 붙여넣기 (묻기/거부/허용)" 앱별 설정. [2차] 위 MacRumors
- **`UIPasteboard.hasImages` · `detectPatterns` 는 창 없이 "있는지만" 확인 가능**, 내용을 읽으면 창이 뜸. → "클립보드에 사진이 있어요 [붙여넣기]" 띄우기 전 확인용으로 안전. [확인] [hasImages 문서](https://developer.apple.com/documentation/uikit/uipasteboard/hasimages) · [애플 포럼](https://developer.apple.com/forums/thread/649996)
- UIPasteControl 은 UIMenu 안에 못 넣음(포럼 보고). [2차] [애플 포럼](https://developer.apple.com/forums/thread/823447)

### 안드로이드
- **Android 10+ : 포커스 받은 앱(또는 기본 키보드)만 클립보드 읽기 가능** → 백그라운드에서 몰래 읽기 불가. [확인] [Android 10 개인정보 변경](https://developer.android.com/about/versions/10/privacy/changes)
- **Android 12+ : `getPrimaryClip()` 으로 읽으면 "OO 앱이 클립보드에서 붙여넣음" 토스트**. `getPrimaryClipDescription()`(종류만 확인)은 토스트 없음 → "사진이 있는지" 확인은 Description 으로. [확인] [안드로이드 복사·붙여넣기 가이드](https://developer.android.com/develop/ui/views/touch-and-input/copy-paste)
- **Android 13+ : 복사하면 시스템이 미리보기 UI를 띄움** → 앱이 "복사됐어요" 토스트를 또 띄우면 중복, **12L 이하에서만 앱 토스트** 권장. 민감한 내용은 `EXTRA_IS_SENSITIVE` 로 미리보기 숨김. 13+ 는 일정 시간 뒤 클립보드 자동 비움. [확인] 위 가이드 · [Android 13 동작 변경](https://developer.android.com/about/versions/13/behavior-changes-all) · [안전한 클립보드](https://developer.android.com/privacy-and-security/risks/secure-clipboard-handling)
- 이미지는 클립보드에 **content URI** 로 들어옴(글자처럼 바로 안 들어 있음) → 앱이 ContentResolver 로 읽음. 위 가이드.

---

## 3. "남의 프롬프트 복사·리믹스·공유" 패턴

| 패턴 | 어디 | 내용 |
|---|---|---|
| 버튼 3종 | Midjourney | Use Prompt(글만) / Use Image(그 그림을 참조로) / Use Style(화풍만) → 내 입력창에 채워 줌 [2차] |
| 프롬프트 템플릿 링크 | ChatGPT 모바일 | 공유 → 프롬프트 템플릿 → 링크 복사 [확인] OpenAI 도움말. 80년대 사진 유행 때 "이미지 뒤 정확한 프롬프트 공유 → 남이 자기 사진으로 실행" 보도 [2차] [t2online](https://t2online.in/tech/tech-news/how-to-get-the-viral-80s-look-on-chatgpt/2007890) |
| 프롬프트 라이브러리 | CapCut/Dreamina | 미리 만든 프롬프트 열고 값만 바꿔 생성 [2차] |
| 저장 참조 `@` | ChatGPT·Gemini | 사진·스타일 저장 후 `@이름` 으로 재사용 [확인] |
| 내 얼굴 사용 권한 | Sora(영상) | "내 캐릭터(예전 카메오)를 누가 쓸 수 있나: 나만/승인한 사람/맞팔/모두", 언제든 회수, 내가 나온 영상 알림·삭제 [2차] [9to5Mac](https://9to5mac.com/2025/10/06/when-people-create-sora-deepfakes-of-you-you-can-now-set-limits/) · [OpenAI Sora 안전](https://openai.com/index/creating-with-sora-safely) |

**핵심 원칙(리믹스)**: 공유되는 건 **"프롬프트·템플릿·스타일 값"만**, 원래 사람의 **얼굴 사진은 절대 같이 안 넘김**. 받는 사람은 **자기 사진**을 올려 실행.

---

## 4. 바로 생성·크레딧 확인 UX

- **Canva**: 사용량 막대에 "이번 요청 비용"까지 미리 보임, 참조 사진도 사용량을 쓸 수 있음 [2차]
- **CapCut**: 잔액 확인 → **성공 시에만 차감**, 부족하면 "크레딧 부족 + 구매하기" [2차]
- **ChatGPT**: 남은 사용량 % 만 보임(몇 장인지는 아님), 한도 걸리면 다시 되는 시각 안내 [확인]
- **Gemini**: 하루 한도, 유료면 늘어남 [확인]

→ 업계 공통: **버튼 자체에 비용을 적고**(예: "바로 생성 · 💎3"), **매번 확인창은 안 띄움**, 잔액 부족·비싼 옵션(여러 장·고화질)일 때만 확인. 실패하면 차감 안 함(또는 환불).

---

## 5. 안전 (실제 인물·미성년)

- **구글(Gemini)**: 실제 인물의 성적·친밀한 이미지 생성·배포 금지, 동의 없는 친밀 이미지·**실제 인물 사진에서 가슴·성기 키우기 편집**을 위반 예시로 명시. 아동 성착취물은 실제·AI·만화 상관없이 생성·업로드·**편집** 금지. [확인] [Gemini 앱 이용 가이드라인](https://support.google.com/gemini/answer/18481641) · [정책 가이드라인](https://gemini.google/policy-guidelines/)
- **Gemini 연령**: 이미지 생성 13세+, **편집·최신 모델은 18세+**. [확인] Gemini 도움말
- **ChatGPT**: 청소년 계정은 일부 업로드 전 "민감한 개인정보 피하기" 안내, 보호자가 청소년의 이미지 생성·편집 허용 여부 제어, 이미지 신고 기능. [확인] OpenAI 도움말. 실제 인물 세부 규칙은 시스템 카드 본문(PDF)에 있음 [미확인=본문 못 읽음] [GPT-4o 이미지 시스템 카드 부록](https://openai.com/index/gpt-4o-image-generation-system-card-addendum/)
- **Lensa 교훈**: 18세 체크박스 + "누드 금지" 정책이 있었는데도 노출 결과가 나와 비판받음 → **체크박스만으론 부족, 서버 필터 필수**. [2차] [MIT Tech Review](https://www.technologyreview.com/2022/12/12/1064751/the-viral-ai-avatar-app-lensa-undressed-me-without-my-consent/)
- **스토어 규칙**:
  - 구글 플레이: AI 생성 앱은 **앱을 나가지 않고 불쾌한 결과를 신고하는 기능 필수**, 아동 착취·속임 콘텐츠 생성 방지 책임, 안전 시험 기록 권장. [확인] [플레이 AI 생성 콘텐츠 정책](https://support.google.com/googleplay/android-developer/answer/14094294) · [안드로이드 개발자 블로그 2024-06](https://android-developers.googleblog.com/2024/06/enabling-safe-ai-experiences.html)
  - 애플: 1.2 사용자 생성 콘텐츠 — 신고·차단·연락처, **AI 콘텐츠 생성 앱도 불쾌물 필터링 방법 필수**. [확인] [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/)
- **한국 법**: 성폭력처벌법 14조의2(2024-10 개정) — 의사에 반해 성적 수치심 유발 형태로 얼굴·신체 **편집·합성** = 유포 목적 없어도 제작 처벌, **소지·구입·저장·시청도 3년 이하**, 협박 14조의3 신설. [2차] [찾기쉬운 생활법령](https://www.easylaw.go.kr/CSA/template/hwp/csm/2958/2-1-3-2/parsed/content.view.html) · [법무부 공포 알림](https://www.moj.go.kr/bbs/moj/159/588549/artclView.do) → 정확한 조문은 국가법령정보센터 확인 필요.
- **거절 문구**: 각 회사 정확한 거절 문장은 공식 문서에서 못 찾음 [미확인]. 구글은 "위반 감지 시 이미지 삭제될 수 있음"만 명시.

---

## 6. Flutter 패키지 (MIT·Apache·BSD 만)

| 용도 | 패키지 | 라이선스 | 플랫폼·메모 | 근거 |
|---|---|---|---|---|
| 클립보드 이미지 읽기/쓰기(1순위 후보) | `super_clipboard` 0.9.1 | **MIT** | Android·iOS·macOS·Windows·Linux·Web. 내부 Rust(미리 빌드된 바이너리 자동 받음), Android **NDK 필요(~1GB)·minSdk 23**, 이미지 쓰기엔 매니페스트 content provider 추가. `reader.canProvide(Formats.png)` → `getFile`. 웹은 paste 이벤트로 허락창 없이 읽기 | [확인] [pub.dev](https://pub.dev/packages/super_clipboard) |
| 클립보드 이미지(가벼운 대안) | `pasteboard` 0.6.2 | **Apache-2.0** | Android·iOS 지원(안드로이드는 provider·provider_paths.xml 설정). `await Pasteboard.image` → 바이트 | [확인] [pub.dev](https://pub.dev/packages/pasteboard) |
| 글자 복사·붙여넣기 | Flutter 기본 `Clipboard` (services) | BSD-3(Flutter) | 추가 패키지 불필요 | — |
| 키보드에서 이미지·GIF 넣기 | 기본 `TextField.contentInsertionConfiguration` | BSD-3(Flutter) | 안드로이드 이미지 키보드(Gboard 등)용, `allowedMimeTypes` 지정 | [확인] [Flutter API](https://api.flutter.dev/flutter/widgets/EditableText/contentInsertionConfiguration.html) · [변경 안내](https://docs.flutter.dev/release/breaking-changes/insert-content-text-input-client) |
| iOS 기본 편집 메뉴 | 기본 `SystemContextMenu` / `IOSSystemContextMenuItemPaste` | BSD-3(Flutter) | iOS 가 직접 그리는 메뉴의 붙여넣기 = 플랫폼이 처리 → 허락창 회피 목적으로 도입됨(완전 회피 여부는 실기기 확인 필요) | [확인] [Flutter API](https://api.flutter.dev/flutter/widgets/IOSSystemContextMenuItemPaste/IOSSystemContextMenuItemPaste.html) · [2차] [PR 기록](https://chromium.googlesource.com/external/github.com/flutter/flutter/+/42b3d9eb7f363026c74ca0b1cd0d204fe5bb4651%5E%21) |
| 프롬프트·결과 공유 | `share_plus` | **BSD-3-Clause** | 시스템 공유 시트 | [확인] [pub.dev 점수 페이지](https://pub.dev/packages/share_plus/versions/12.0.2/score) |
| (참고) 붙여넣기 가로채기 | `flutter_paste_input` | 라이선스 미확인 → 쓰기 전 확인 | | [pub.dev](https://pub.dev/packages/flutter_paste_input) |

**주의**: 우리 앱 pubspec 엔 아직 클립보드·공유 패키지가 없음(`image_picker` 만 있음). `super_clipboard` 는 NDK·Rust 빌드가 붙어 무거움 → **모바일만이면 `pasteboard`(Apache-2.0)부터 시험**, iOS 허락창 문제 생기면 네이티브 UIPasteControl 을 플랫폼 뷰로 감싸는 방안.

---

## 7. 우리 앱 추천 설계 (뷰티 앱, 10~20대 여성)

### 7-1. AI 탭 입력창 = "한 줄 채팅 바" (아래 고정)
```
[ + ] [ 말로 써 주세요… 예) 피부 톤 밝게, 앞머리 내려줘 ] [ 📋 ] [ ▶ 바로 생성 💎3 ]
 칩줄: [자연스럽게] [화사하게] [보정 약하게] [배경 흐리게] [+스타일] [1:1 ▾] [1장 ▾]
```
- **[+]** = 사진(갤러리·카메라), 최대 N장 → 입력창 위에 썸네일(✕로 빼기). 첫 장 = 원본, 나머지 = 참조(Gemini·Hypic 방식).
- **칩** = 문장 조각을 입력창에 이어 붙이기(자동 실행 X). "빼고 싶은 것"도 칩으로 → 서버가 긍정문으로 변환(부정 프롬프트 칸 만들지 않음).
- **비율·장 수**는 칩 안 드롭다운(기본 원본 비율·1장). 여러 장이면 버튼 비용이 바로 바뀜(💎3 → 💎12).
- **대화형 이어 고치기**: 결과 아래 같은 바에 "조금 더 자연스럽게" → 직전 결과를 원본으로 다음 단계(ChatGPT·Gemini·구글 포토 방식). 한 장씩 되돌리기(히스토리 줄).
- 기존 **"말로 고치기"·지우개 브러시**와 합치기: 브러시로 영역 칠한 뒤 바에 입력 = 그 부분만(픽스아트 AI Replace·ChatGPT Edit 방식).

### 7-2. 붙여넣기
- **글자**: 입력창 길게 누르기 → OS 기본 메뉴 붙여넣기(허락창 안 뜸). 우리 [📋] 버튼은 글자용으로 쓰지 말 것.
- **사진**: 화면 열릴 때 **"있는지만" 확인**(iOS `hasImages`, 안드로이드 `getPrimaryClipDescription`) → 있으면 바 위에 작은 띠 "복사한 사진이 있어요 [붙여넣기]". 누를 때만 실제로 읽음 → iOS 는 이때 허락창 1번 뜰 수 있음을 띠 문구로 미리 알림("허용을 눌러 주세요"). 이상적으론 iOS 에서 UIPasteControl 네이티브 버튼.
- **키보드 이미지(Gboard 등)**: `contentInsertionConfiguration` 으로 image/png·jpeg 받기.
- **절대 하지 말 것**: 앱 켤 때마다 몰래 클립보드 읽기(iOS 허락창 남발·안드로이드 토스트 → 신뢰 하락).

### 7-3. 복사·리믹스·공유
- 결과/템플릿 카드마다: **[프롬프트 복사] [이걸로 만들기] [공유]**.
  - 프롬프트 복사 = 글자만 클립보드(안드로이드 13+ 는 우리 토스트 생략, 12L 이하만 "복사됐어요").
  - 이걸로 만들기 = Midjourney "Use Prompt" 처럼 입력창에 프롬프트·칩·비율을 채우고 **사진 칸은 비워 둠** → 내 사진 올리게.
  - 공유 = 딥링크(`앱주소/p/<코드>`)로 **프롬프트·템플릿 값만** 공유(`share_plus`). 남의 얼굴 사진·결과 원본은 링크에 안 실음. 링크 열면 "이걸로 만들기" 화면으로.
- 템플릿도 같은 구조로: 템플릿 = 저장된 "프롬프트 + 칩 + 비율 + 장 수" 값 → 사용자가 고쳐 쓸 수 있게(하드코딩 목록 X, 값 묶음).

### 7-4. 바로 생성 · 크레딧
- 버튼에 비용 상시 표시 **"바로 생성 💎3"**, 잔액도 바 위 작게.
- **확인창은 예외만**: 잔액 부족(→ 충전 시트), 여러 장·고화질로 평소보다 비쌀 때, 하루 처음 1회(선택).
- **서버에서 예약→성공 시 차감, 실패·거절 시 자동 환불** + "크레딧은 빠지지 않았어요" 문구(CapCut 방식).
- 템플릿 화면 "바로 생성" = 사진만 고르면 즉시 실행(추가 질문 없음).

### 7-5. 안전 (10~20대 여성 앱이라 특히 중요)
- 처음 사진 올릴 때 1회 동의: "**본인 사진이거나 사진 속 사람의 허락을 받았어요**" 체크 + 금지 안내(타인 합성·성적 편집 금지, 한국 법상 제작만으로도 처벌).
- 서버 필터 2단: ① 입력 글자(노출·몸매 과장·특정인 합성 낱말) ② 입력 사진(미성년 추정 + 노출, 다른 사람 얼굴 합성 요청) ③ 결과 사진 검사. 체크박스만 믿지 않기(Lensa 사례).
- **미성년 추정 얼굴엔 몸매·노출 관련 편집 자체를 막고**, 뷰티(피부·메이크업·헤어)는 허용.
- 거절 문구는 짧고 탓하지 않게: "이 요청은 만들 수 없어요. 다른 사람 사진 합성이나 노출 편집은 지원하지 않아요. [다른 방법 보기]" + 크레딧 환불 표시.
- 결과마다 **[신고]** 버튼(구글 플레이 필수, 애플 1.2), 신고는 서버 큐로.
- 생성 결과에 AI 생성 표시(메타데이터/작은 워터마크) 검토 — 구글은 SynthID, OpenAI 는 C2PA 사용(세부는 이번 조사에서 공식 확인 못 함).

---

## 8. 못 찾은 것·추가 확인 필요
- Meitu·Wink·Hypic·Picsart 의 **실제 화면**(칩 배치·크레딧 표시 위치)은 앱스토어 설명뿐 → 실기기로 캡처 비교 권장.
- 각 회사의 **정확한 거절 문장**은 공식 문서에 없음.
- `SystemContextMenu` 붙여넣기가 iOS 16+ 허락창을 완전히 피하는지는 실기기 시험 필요.
- `pasteboard` 의 iOS 이미지 읽기가 허락창을 띄우는지(코드로 읽으니 뜰 가능성 높음) 실기기 시험 필요.
- OpenAI 이미지 시스템 카드 본문(실제 인물·미성년 규칙)은 PDF 를 못 읽음.
