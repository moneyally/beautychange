# 0069 — 사진과 작업은 시스템 백업에 넣지 않는다

상태: 정함 (2026-12-26, 보안 감사). 방침 제1조 2항을 코드가 지키게 한 것이라 새 약속은 아니다. **실제 폰에서 백업해 보는 확인은 아직.**

## 맥락

- 방침 제1조 2항: "사진이 단말기 밖으로 전송되는 경우는 이용자가 AI 기능 이용에 동의한 경우에 한합니다." ADR 0043 표도 '여기만'이다.
- 그런데 안드로이드는 적지 않으면 자동 백업이 켜져 있어 `getFilesDir()`(원본 사본·AI 결과·저장본·앱 DB)와 앱 설정이 구글 드라이브로 올라간다. 아이폰도 Application Support 가 iCloud 백업에 들어간다.

## 결정

1. **안드로이드**: `allowBackup="false"` + `dataExtractionRules` 로 클라우드 백업과 기기 이동 모두 전부 뺀다.
   - 12 이상은 폰 회사에 따라 `allowBackup="false"` 만으로는 새 폰으로 옮기기가 안 꺼진다. 규칙 파일에 칸이 없으면 그 길은 전부 켜진다.
   - 11 이하는 `allowBackup="false"` 하나로 다 꺼져서 `fullBackupContent` 는 두지 않는다(백업이 켜져 있을 때 고르는 규칙이다).
2. **아이폰**: 앱을 켤 때마다(DB 를 열기 전) Application Support 폴더에 `isExcludedFromBackup` 을 건다. 원본·AI 결과·저장본·스티커·DB 가 모두 이 아래라 폴더 하나면 되고, Dart 채널은 만들지 않는다.
3. `bc_tool check` 가 셋(매니페스트·규칙 파일·AppDelegate)을 본다.

## 결과

- **폰을 바꾸거나 앱을 다시 깔면 앱 안 작업·AI 보관함·내 보정·내 효과·내 스티커는 안 옮겨진다.** 앨범에 저장한 사진과 계정의 크레딧·PRO 는 남는다. ADR 0043 이 이미 정한 모습이다. 옮기기를 원하면 앱 안 '내보내기'를 따로 만든다.
- 아이폰의 앱 설정(태어난 해·즐겨찾기 등 값만, 사진 없음)은 `Library/Preferences` 라 그대로 백업된다. 되살린 폰은 목록만 있고 그림이 없는 내 스티커를 켤 때 치운다.
- ADR 0028 의 '안드로이드 자동 백업으로 복원될 때' 걱정은 없어진다.

## 미확인

- 실제 폰: `adb shell bmgr backupnow` 로 안드로이드가 빠지는지, 삼성 스마트 스위치로 옮길 때도 빠지는지.
- 아이폰: 폴더에 건 표시가 안의 파일 전부에 먹는지, 폰끼리 바로 옮기기(빠른 시작)에서도 빠지는지. 애플은 이 표시를 '시스템에 주는 안내'라고 적는다.
- 안드로이드 16 QPR2 의 아이폰으로 옮기기(`cross-platform-transfer`)는 애플 팀 ID 를 적어야 하는 칸이라 두지 않았다. 적지 않으면 상대 앱과 짝이 안 맞는 것으로 보이나 확인은 못 했다.

## 근거

https://developer.android.com/identity/data/autobackup · https://developer.android.com/about/versions/12/backup-restore#functionality-changes ·
https://developer.apple.com/documentation/foundation/urlresourcevalues/isexcludedfrombackup

## 남은 일 — 다른 앱에서 사진 받기

갤러리의 '공유 → 뷰티체인지'(ACTION_SEND)는 받겠다고만 적혀 있고 읽는 코드가 없어, 고르면 사진 없이 홈만 떴다. 되는 척하지 않게 선언을 뺐다.
만들 때: 받은 사진을 앱 폴더로 옮겨 편집기로 열기 · 이미 켜진 앱으로 받기(지금 `taskAffinity=""` 라 상대 앱 안에 한 벌 더 뜰 수 있다) · 아이폰 공유 확장. `bc_tool check` 가 읽는 코드 없이 선언만 돌아오는 것을 막는다.
