# ADR 0017 — 넓은 화면(태블릿·폴드·아이패드 창): 폰 배치를 가운데 720 폭으로, 격자는 칸 수만

- 상태: 채택 (2026-12-21)
- 오너 요청: "아이폰·패드·갤럭시 등 각 화면 크기별로 반응형인가? 아님 하나로 설정하고 되게 하는 것도 괜찮아"

## 배경 (공식 문서 확인, 2026-12-21)

- Android 16(API 36)을 대상으로 하면 **최소 너비 600dp 이상 화면에서 `screenOrientation`·크기 제한을 무시**한다.
  600dp 미만(대부분 폰·폴더블 바깥 화면)은 그대로. (developer.android.com/develop/adaptive-apps/guides/app-orientation-aspect-ratio-resizability)
  우리는 target 37 → 태블릿·폴드 안쪽에서는 가로·아무 창 크기를 받아야 한다.
- iPadOS 26 은 `UIRequiresFullScreen` 을 무시하고 창 크기를 자유롭게 바꾼다, 모든 방향 지원이 곧 필수
  (Apple TN3192, developer.apple.com forums 792735). 지금 Info.plist 도 아이패드는 네 방향.
- Material 창 크기 구간: 좁음 < 600dp, 중간 600~840, 넓음 ≥ 840 (developer.android.com use-window-size-classes).
  Flutter 문서는 기기 종류(폰/태블릿) 판정 대신 창 크기(`MediaQuery.sizeOf`·`LayoutBuilder`)로 정하라고 한다
  (docs.flutter.dev/ui/adaptive-responsive/best-practices).

## 결정

- 화면마다 태블릿 전용 배치를 따로 만들지 않는다 (오너: '하나로 설정'). 목록 화면(탭 화면 전체·처음 화면·결제·AI 화면)은
  `PageWidth` 로 **가운데 `BcSize.contentMax`(720) 폭**에 모으고 양옆은 바탕색(어두운 화면은 어두운 바탕).
- 격자는 칸 크기 상한만 둔다(`gridCardMax`·`gridThumbMax`·`gridPickMax`·`gridIconMax`): 폰에서는 지금 칸 수 그대로,
  넓으면 칸 수만 늘어난다. 칸 수 = 올림(너비 ÷ (칸 최대 + 간격)) — Flutter `SliverGridDelegateWithMaxCrossAxisExtent` 와 같은 식.
- 홈 도구 칸: 높이 고정(`homeToolCell` × 글자 배율), 폰 4칸·600dp↑ 5칸. 배너는 600dp↑ 에서 21:9.
- 카메라·편집기 사진 칸은 화면을 꽉 채운다. 편집기 아래 도구 줄·조절판만 720 폭 가운데.
- 폰(600dp 미만)은 세로 고정 그대로 둔다.

## 결과

- 시험 기기 8종(iosref.com 논리 점 크기): 작은 폰·큰 글씨 360×640, 아이폰 SE 375×667, 큰 폰 440×956,
  아이패드 미니 744×1133 세로·가로, 아이패드 13 1032×1376 세로·가로(+큰 글씨) — 전 화면·전 버튼 오류 0 (`screen_sweep_test`).
- 미확인: 실제 태블릿·폴드에서의 모습, 아이패드 가로에서 카메라 화면 배치(세로용 배치가 그대로 늘어남), 폴드 안쪽 실제 dp.
