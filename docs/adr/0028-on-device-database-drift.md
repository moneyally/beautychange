# 0028. 앱 안 DB = drift(SQLite), 출입증 = 보안 저장소

- 상태: 채택 (2026-12-22). 설계서 14.1 의 'Drift 로 옮기기'.

## 결정

기기에서 자라는 목록의 원본을 앱 안 DB 하나로 옮긴다. 출시 전이라 옛 저장(JSON 파일·기기 설정)은 옮겨 담지 않고 지운다.

| 무엇 | 전 | 지금 |
|---|---|---|
| 편집 프로젝트 | `Documents/projects/{id}.json` + `.trash/` | `projects` 표 (`deleted_at` = 휴지통, 30일 뒤 정리) |
| AI 보관함 | 기기 설정 `ai.history.v1` (JSON 한 덩어리) | `ai_jobs` + `ai_job_images` (외래 키로 같이 지움) |
| 템플릿 별·최근 | 기기 설정 `templates.fav.v1` / `.recent.v1` | `template_marks` (별 단 시각·쓴 시각) |
| 서버 출입증 | 기기 설정 `ai.device_token.v1` (평문) | 보안 저장소 (iOS 키체인 `first_unlock_this_device`, Android 키스토어 암호화) |
| 작은 설정·표시 | 기기 설정 | 그대로 (`app_settings.v1`, 동의·로그인 종류 표시 등) |
| 사진 파일 | 앱 폴더 | 그대로 (DB 엔 경로만) |

- 패키지: `drift` 2.36 / `drift_flutter` 0.3.1 / `drift_dev` 2.36 / `build_runner` 2.17.2 (MIT·BSD).
  `build_runner` 2.17.1 은 analyzer 14.8 과 안 맞아 생성이 멈췄다(2.17.2 변경 기록에 고침).
- DB 파일은 앱 지원 폴더(`beautychange.sqlite`, 파일 앱에 안 보임). 시각은 UTC 밀리초 정수.
- 화면이 쓰는 보관함·별 목록은 앱을 켤 때 DB 에서 한 번 읽어 두고(첫 화면에 빈 목록이 번쩍이지 않게), 바뀔 때마다 DB 에 바로 쓴다.
- 사진 경로는 **앱 폴더 기준으로만** 적는다 (`sources/…`, `ai_results/…`, `AppDirs.toStored`·`fromStored`, 2026-12-26). 아이폰은 앱을
  업데이트하면 앱 폴더 경로의 앞부분이 바뀌어서, 통째로 적으면 파일이 남아 있어도 못 연다. 예전에 통째로 적은 줄은 폴더 이름부터 뒤만 써서 읽는다.
- 켤 때 DB 가 깨져 있으면(SQLite 11·26) 지우지 않고 `broken_…` 로 옮겨 두고 새로 만든 뒤 알린다. 그 밖의 오류면 파일을 그대로 두고 빈 목록으로 켠다 (`app/app_data.dart`).
- SQLite: 폰은 `sqlite3` 패키지가 같이 넣는 것, Linux 시험은 시스템 libsqlite3 (`hooks.user_defines.sqlite3.source`, 원격 환경에선 미리 만든 파일 내려받기가 막혀 있음).
- 출입증: iOS 키체인은 앱을 지워도 남는다 → 기기 설정(앱과 같이 지워짐)에 '설치 표시'가 없으면 출입증부터 지운다.
- 휴지통 화면을 새로 넣었다: 삭제 확인 문구가 '30일 안에 되살릴 수 있어요'라고 약속하는데 되살리는 곳이 없었다.
- 생성 코드 `*.g.dart` 는 커밋한다 (분석 제외 목록에 이미 있음). 다시 만들기: `cd apps/mobile && dart run build_runner build`.

## 스키마를 바꿀 때

`schemaVersion` 을 올리고 `MigrationStrategy.onUpgrade` 에 단계를 넣는다
(`dart run drift_dev make-migrations` 로 단계·시험 생성, https://drift.simonbinder.eu/migrations/).
출시 뒤에는 표·칸 이름을 바꾸지 않는다.

## 미확인

- 실제 폰(iOS·Android)에서 DB 열기·보안 저장소 읽기 — 이 환경은 폰 빌드가 안 된다.
- Android 자동 백업으로 다른 기기에 복원될 때: 보안 저장소 값은 복호화가 안 돼 지워지고(`resetOnError`) 새 출입증을 받는다 — 기기에서 확인 필요.

## 근거

https://drift.simonbinder.eu/setup/ · https://pub.dev/packages/drift_flutter · https://github.com/simolus3/sqlite3.dart/blob/main/sqlite3/doc/hook.md ·
https://pub.dev/packages/flutter_secure_storage · Apple 포럼(키체인은 앱 삭제 뒤에도 남음) https://developer.apple.com/forums/thread/36442
