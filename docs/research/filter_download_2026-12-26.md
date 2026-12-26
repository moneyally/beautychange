# 필터를 앱 설치 뒤 서버에서 받기 — 조사 (2026-12-26)

조사만 했다. 코드는 안 바꿨다. 대상: Flutter 앱(Android minSdk 29 / iOS 18), 필터 = 33³ LUT 16비트 PNG(지금 앱 안 137장, 중앙값 약 130KB, 최대 160KB, 합계 16MB) + 값 JSON(강도·피부 보호·그레인 등). 받는 것에 실행 코드는 없다. 셰이더는 앱 안에 있다.

## 결론 먼저

1. **스토어 정책상 된다.** 애플 2.5.2 와 구글 Device and Network Abuse 는 둘 다 *실행 코드*를 받는 것만 막는다. LUT 그림·JSON 값은 실행 코드가 아니다. 다만 애플 4.2.3(ii)(첫 실행에 받아야 동작하면 크기를 알리고 물어볼 것)과 2.3.1(a)(새 기능은 심사에서 볼 수 있어야 함)을 지켜야 한다 → **앱 안에 기본 필터 묶음을 넣고, 받는 것은 덧붙이기로.**
2. **평범한 HTTPS + 앱 폴더 캐시가 맞다.** 애플 Managed/Apple-hosted Background Assets 는 iOS 26 이상(우리는 18)이고, 낮은 단계 Background Assets 는 확장(extension)을 따로 만들어야 한다. On-Demand Resources 는 폐기 중. 구글 Play Asset Delivery 는 팩이 앱 버전에 묶여 앱 업데이트 없이 필터를 낼 수 없다. 둘 다 이 목적에 안 맞는다.
3. **견본 사진(ADR 0043) 길을 그대로 쓰면 된다**: 목록 ETag/304 + 해시 이름 파일(immutable) + 받은 뒤 sha256 확인 + 전부 받은 뒤 목록 교체. 여기에 **서명된 목록(Ed25519) + 단조 증가 버전 + 앱 최소 버전**을 더한다.
4. **가장 큰 위험은 정책이 아니라 우리 코드다.** 필터 목록이 컴파일된 `builtInFilters` 하나뿐이고, LUT 는 `rootBundle` 자산 경로로만 읽는다. 저장된 작업이 기기에 없는 필터 id 를 쓰면 미리보기는 **조용히 원본을 보여 주고**, 내보내기는 오류로 끝난다. 아래 '깨지는 곳' 참고.

---

## 1. 스토어 정책

### 애플 App Review Guidelines (현재 본문, 2026-12-26 확인. 페이지에 개정 날짜 표기 없음)

출처: https://developer.apple.com/app-store/review/guidelines/

- **2.5.2** — "Apps should be self-contained in their bundles, and may not read or write data outside the designated container area, nor may they download, install, or execute code which introduces or changes features or functionality of the app, including other apps."
  - 막는 것은 *code* 를 받아 *실행*하는 것. LUT PNG·값 JSON 은 앱 안 셰이더가 읽는 데이터라 여기에 안 걸린다. 단 JSON 이 '새 기능을 켜는 스위치'가 되면 안 된다(아래 2.5.19).
- **4.7** — "Apps may offer certain software that is not embedded in the binary, specifically HTML5 and JavaScript mini apps and mini games, streaming games, chatbots, and plug-ins. … You are responsible for all such software offered in your app …" (4.7.1~4.7.5: 개인정보·신고·3.1 결제·네이티브 API 노출 금지·목록 제공·연령 제한)
  - 4.7 은 미니앱·게임·챗봇·플러그인 같은 *소프트웨어*에 대한 조항이다. 색 표 데이터는 해당 없음. 받는 JSON 에 스크립트·식(expression)을 넣기 시작하면 4.7 영역으로 들어갈 수 있으니 **값만** 둔다.
- **4.2.3(ii)** — "If your app needs to download additional resources in order to function on initial launch, disclose the size of the download and prompt users before doing so."
  - 앱 안 기본 필터만으로 동작하면 해당 없음. 기본 묶음을 넣는 이유 중 하나.
- **2.3.1(a)** — "All new features, functionality, and product changes must be described with specificity in the Notes for Review section of App Store Connect (generic descriptions will be rejected) and accessible for review."
- **2.5.19** — "Don't include any hidden, dormant, or undocumented features in your app; your app's functionality should be clear to end users and App Review."
  - 새 필터 = 기존 기능(필터 고르기)의 새 *내용*이다. 새 화면·새 도구를 서버 JSON 으로 켜는 식은 피한다.
- **2.1(a)** — "… include demo account info (and turn on your back-end service!) if your app includes a login. … Ensure the demo mode exhibits your app's full features and functionality."
  - 심사 중 서버가 꺼져 있거나 받기에 실패해도 앱이 기본 필터로 완전히 동작해야 한다.

### 구글 Play — Device and Network Abuse

출처: https://support.google.com/googleplay/android-developer/answer/9888379?hl=en

- "an app may not download executable code (such as dex, JAR, .so files) from a source other than Google Play."
- "This restriction does not apply to code that runs in a virtual machine or an interpreter …"
- 위반 예: "Apps or third party code (for example, SDKs) that download executable code, such as dex files …"
- LUT PNG·JSON 은 dex/JAR/.so 가 아니다 → 해당 없음. (검색 결과 요약에 '이 정책이 곧 바뀐다'는 안내가 언급됐지만 지금 페이지에서는 확인 못 함 → **미확인**, 출시 전 다시 볼 것.)

### 결론: **된다.** 조건 셋 — ① 받는 것은 데이터만(스크립트·식 없음) ② 앱 안 기본 필터로 오프라인·첫 실행 완전 동작 ③ 심사 노트에 "필터 색 표를 서버에서 추가로 받는다"고 적는다.

---

## 2. 애플 ODR / Background Assets vs 평범한 HTTPS, 구글 PAD vs 평범한 받기

### 애플

| 방법 | 상태 (2026-12) | 우리에게 |
|---|---|---|
| On-Demand Resources | "deprecated on Apple platforms as of iOS 27 … Starting in early 2027, App Store Connect will no longer accept uploads containing On-Demand Resources from new apps or apps that have never used this feature." ([출처](https://developer.apple.com/help/app-store-connect/reference/on-demand-resources-size-limits/)) | **못 씀** (새 앱은 2027 초부터 거절) |
| Managed / Apple-hosted Background Assets (`BAAssetPackManager`) | iOS 26.0 부터 ([문서 메타데이터](https://developer.apple.com/documentation/backgroundassets/baassetpackmanager)). App Store Connect 에 팩을 올려 관리 | **iOS 18 최소 지원이라 못 씀.** 26 이상만 쓰면 두 갈래 코드 |
| 낮은 단계 Background Assets (자체 서버) | iOS 16 부터. "Alternatively, you can manage and host asset downloads yourself using the low-level Background Assets APIs." ([출처](https://developer.apple.com/documentation/backgroundassets)) | 앱 확장(Background Download extension)·네이티브 Swift 필요. 장점은 앱을 켜기 전에 받기. 수백 KB 팩엔 과함 |
| 평범한 HTTPS (`URLSession`/Dart `http`) + 앱 폴더 | 제한 없음 | **추천.** 이미 견본 사진이 이 길 |

Background Assets 문서도 "Background Assets allows you to update assets without having to submit a new app build." 라고 하는데, 이건 평범한 HTTPS 로도 된다. 필터 하나 수백 KB·몇 개씩이면 앱이 켜져 있을 때 받아도 1초 안쪽이다.

### 구글

Play Asset Delivery ([출처](https://developer.android.com/guide/playcore/asset-delivery)):
- install-time / fast-follow / on-demand 세 방식, "asset packs, which are composed of assets … but no executable code".
- 팩은 앱 번들에 같이 올리고, 앱이 업데이트될 때 갱신된다: "When the app is updated, install-time asset packs are updated as part of the base app update" / fast-follow·on-demand 도 "All previously-downloaded asset packs are invalidated" 후 패치. → **새 필터를 내려면 앱을 새로 올려야 한다.** 목적(심사 없이 필터 추가)에 안 맞음.
- 팩 위치는 바뀔 수 있음: "The app can't assume the existence of these files or their locations because these files may be deleted by the user or moved …".
- Play 로 깐 앱에서만 동작(다른 스토어·사이드로드 없음). 원래 200MB↑ 게임용.

### 결론: 평범한 HTTPS + 앱 폴더 캐시가 맞고, 스토어도 허용한다. 공식 '자산 배달' 기능은 둘 다 우리 조건(작은 팩·잦은 추가·iOS 18)에 안 맞는다.

---

## 3. 무결성·버전·오프라인·되돌리기

### 받은 파일 확인

- **파일마다 sha256 + 크기** (견본과 같음). 파일 이름 = 내용 해시 → 한 번 받으면 다시 안 받고, 캐시 무효화 문제가 없다(서버는 `immutable`).
- **목록은 서명한다 (Ed25519).** HTTPS 는 '전송 중'만 지킨다. 서버가 털리거나 운영자 실수로 엉뚱한 목록이 올라가면 앱은 sha256 만 맞으면 다 믿는다. 서명 키를 서버 밖(오너 PC/CI 비밀값)에 두고 `bc_tool` 이 목록을 서명, 앱에는 공개키만 박는다. Dart 는 표준 라이브러리에 Ed25519 가 없어 패키지 필요(`cryptography` — https://pub.dev/documentation/cryptography/latest/ ; 서버 쪽은 Rust `ed25519-dalek` 류. 둘 다 **미검토**, 도입 시 Context7/pub.dev 로 버전 확인).
  - 키 둘(지금 키 + 예비 키)을 앱에 넣어 키 교체 때 앱 업데이트 없이 넘어간다.
- **되감기·멈춤 공격 막기** (TUF 의 rollback/freeze 개념, https://theupdateframework.io/security/): 목록에 `version`(단조 증가 정수)과 `expires` 를 넣고 앱은 마지막으로 받아들인 version 을 저장, 그보다 낮으면 버린다. `expires` 가 지나면 '새 필터 없음'으로만 보고 받아 둔 것은 계속 쓴다(색 표 데이터라 위험이 낮아 엄격히 끊지 않는다).
  - 실제 사례: go-tuf 가 버전 확인을 빼먹어 기본값 0 이 늘 통과한 버그(CVE-2022-29173, https://nvd.nist.gov/vuln/detail/CVE-2022-29173) → 버전 비교는 시험으로 잡는다.
- **인증서 고정(pinning)은 안 한다.** 애플: "pinning certificates is not required … deploy pinning configurations with caution, and only if absolutely necessary" (https://developer.apple.com/news/?id=g9ejcf8y). 안드로이드: "you should always include a backup key … Otherwise, you must push out an update to the app to restore connectivity." (https://developer.android.com/privacy-and-security/security-config). 목록 서명이 TLS 와 상관없이 내용을 지키므로 고정의 이득이 작고, 인증서 교체 때 앱 전체가 서버와 끊길 위험만 커진다. (참고: target 37 이면 Android 17 부터 Certificate Transparency 가 기본으로 켜진다 — 같은 문서.)

### 목록 모양 (제안)

```json
{
  "version": 42, "expires": "2027-02-01T00:00:00Z",
  "filters": [
    { "id": "film_ash", "rev": "1.0", "min_app": "1.3.0", "schema": 1,
      "lut": { "sha256": "…", "bytes": 132799 },
      "front_lut": null,
      "params": { "intensity": {"rear": 75}, "skin_protect": 90, "effects": {"grain": 20} },
      "state": "live" }
  ],
  "sig": [{ "key": "k1", "ed25519": "base64…" }]
}
```

- `id@rev` 는 지금 `FilterDef.ref` 와 같은 뜻. **id 는 영원히 같은 뜻**(CLAUDE.md 3장: id 바꾸지 않음). 색이 바뀌면 rev 를 올리고 새 sha256.
- `min_app` / `schema`: 앱이 모르는 값(새 효과 이름)이 든 필터는 그 앱에선 숨긴다 → 새 효과 셰이더가 들어간 앱부터 보인다. 2.5.2/2.5.19 와도 맞음(새 기능은 앱 업데이트로만).
- `state`: `live`(고르기에 보임) / `hidden`(새로 고르지 못함, 이미 쓴 작업은 계속 그림). **`deleted` 는 두지 않는다** — 저장된 작업이 쓰는 필터가 사라지면 안 된다.

### 오프라인·첫 실행

- 앱 안 기본 필터(지금 137장 중 일부 또는 전부)는 계속 번들에 둔다. 첫 실행·오프라인·서버 장애·심사 중 모두 이것만으로 완전 동작.
- 받은 필터는 견본처럼 **전부 받고 확인한 뒤** 목록을 바꾼다(중간에 끊기면 옛 목록 그대로). 견본은 '다음 실행부터' 보여 주는데, 필터는 고르기 줄에 바로 넣어도 되지만 **보고 있는 줄이 갑자기 바뀌지 않게** 다음에 줄을 열 때 반영하는 쪽이 낫다.
- 셀룰러 데이터: 필터 몇 개 = 수백 KB~수 MB 라 묻지 않아도 되는 크기(4.2.3 은 '첫 실행에 꼭 필요한 받기'에만 해당).

### 잘못 낸 필터 되돌리기

- 목록 서명 + 단조 버전 때문에 '옛 목록으로 돌리기'는 안 된다. 대신 **version 을 올린 새 목록**에서 그 필터의 `lut.sha256` 을 이전 것으로 되돌리거나(`rev` 는 새로 올림), `state: hidden` 으로 바꾼다.
- 서버는 한 번 낸 LUT 파일을 **지우지 않는다**(해시 이름이라 저장된 작업이 언제든 다시 받을 수 있어야 함). 견본 서버 코드는 아무도 안 쓰는 해시를 지우는데(`samples.rs` admin_delete 의 `SELECT EXISTS … sha256`), 필터는 이 정리를 하면 안 된다.
- 앱은 받은 목록 바로 앞 것 한 벌을 남겨 두면, 새 목록 파싱이 깨졌을 때 앞 것으로 계속 동작한다.

---

## 4. Flutter 앱의 파일 캐시 위치

- `path_provider` `getApplicationSupportDirectory` — "Path to a directory where the application may place application support files. … Use this for files you don't want exposed to the user." iOS = `NSApplicationSupportDirectory`, Android = `PathUtils.getFilesDir`. (https://pub.dev/documentation/path_provider/latest/path_provider/getApplicationSupportDirectory.html)
- `getApplicationCacheDirectory` (iOS Library/Caches, Android cacheDir)는 OS 가 지울 수 있다. 필터 LUT 를 여기 두면 저장된 작업이 갑자기 필터 없이 열릴 수 있어 **안 맞다**.
- 애플 "Optimizing Your App's Data for iCloud Backup" (https://developer.apple.com/documentation/foundation/optimizing-your-app-s-data-for-icloud-backup):
  - "The system periodically purges these directories [`/tmp`, `/Library/Caches`], so iCloud Backup excludes them by default. … Don't use these directories to exclude nonpurgeable data from iCloud Backup."
  - "Nonpurgeable data is data the user creates, or data the app requires to function as the user expects. Some nonpurgeable data isn't appropriate for backup. For example, if your app downloads high-definition movies for offline viewing, exclude those files because they're typically large in size and the user can download them again on a restored device, if necessary."
  - "If your app creates nonpurgeable data that isn't appropriate for backup, you can indicate which files and directories the system can exclude by setting their `isExcludedFromBackup` resource value to `true` … make sure you set an excluded file's resource values each time you save it."
  - "The `isExcludedFromBackup` resource value exists only to provide guidance to the system … it's not a mechanism to guarantee those items never appear in a backup or on a restored device."
- `isExcludedFromBackup` 문서 (https://developer.apple.com/documentation/foundation/urlresourcevalues/isexcludedfrombackup): "This property is only useful for excluding cache and other application support files which are not needed in a backup."
- **우리 앱은 이미 맞게 돼 있다.** `AppDirs.root` = `getApplicationSupportDirectory()` 이고, ADR 0069 로 iOS 는 `AppDelegate.keepOutOfBackup()` 이 Application Support 전체에 켤 때마다 `isExcludedFromBackup` 을 건다. 안드로이드는 `allowBackup=false` + `dataExtractionRules` 로 다 뺐다. → 받은 필터를 `<root>/luts/` 에 두면 '지우지 않고, 백업 안 되고, 다시 받을 수 있는' 애플 권장 모습 그대로다. 되살린 폰에선 앱 안 기본 필터 + 다시 받기.

---

## 5. 알려진 함정

- **받아야만 보이는 기능** — 2.3.1(a) "accessible for review", 2.1(a) 백엔드 켜 두기. 심사 때 서버 목록이 비어 있거나 받기가 실패하면 '설명한 기능이 없다'로 거절될 수 있다. 기본 필터로 완전 동작 + 심사 노트에 "필터 색 표(그림·값)를 앱 업데이트 없이 추가로 받는다, 실행 코드 없음" 한 줄.
- **숨은 스위치 오해** — 2.5.19. 서버 JSON 으로 새 화면·새 도구를 켜면 '숨은 기능'으로 볼 수 있다. 필터 목록은 '내용'만, 새 효과 종류는 `min_app` 으로 앱 업데이트와 묶는다.
- **심사 뒤 내용 바꾸기** — 받은 필터도 앱에 보이는 내용이라 우리 책임이다. 다른 앱 필터 이름 금지(CLAUDE.md 8장)·`lut verify` 승인 기준을 서버에 올리기 전에 똑같이 통과시킨다(ADR 0011 에 이미 적힌 결정).
- **한국 심사 사례** — 한국어 사례 검색은 이번에 따로 못 했다(**미확인**). 위 애플 공통 규칙 외에 국내 스토어(원스토어 등)는 이번 범위 밖.
- 구글 정책 페이지의 '변경 예정' 안내 내용 — **미확인**.

---

## 6. 지금 저장소 — 견본 사진은 어떻게 받나 (재사용할 길)

ADR: `docs/adr/0043-phone-and-server-storage.md` (견본·저장 위치), `docs/adr/0011-storage-content-packs.md` (필터 콘텐츠 팩 원래 계획 — 0043 이 "필터를 서버에서 받게 되면 견본과 같은 길로 만든다"고 적음), `docs/adr/0004-filter-lut-format.md`, `docs/adr/0069-no-system-backup.md`. 견본을 언급하는 다른 ADR: 0021, 0045, 0059, 0062, 0066.

서버 `server/crates/bc_api/src/samples.rs` (라우트 `lib.rs:72-76`):
- `GET /v1/samples` → `{"items":[{id, sha256, width, height, tags, filters, person}]}`, ETag = 본문 sha256, `Cache-Control: public, max-age=300`, `If-None-Match` 맞으면 304.
- `GET /v1/media/{sha256}.webp` → 64자 소문자 hex 만 받음(아니면 저장소를 보지도 않음), `max-age=31536000, immutable`, `nosniff`. 저장 키 `media/{sha}.webp` (`BC_STORAGE_DIR` 디스크).
- `PUT/DELETE /v1/admin/samples/{id}` 운영자 토큰(`AdminAuth`), 한 장 300KB 상한, EXIF/XMP 든 WebP 거절. 원본 `ssot/samples.yaml` → `bc_tool samples push`.
- **서명 없음** — 무결성은 HTTPS + 파일 sha256 만.

앱 `apps/mobile/lib/features/samples/sample_store.dart`, `ai_api.dart:431-441`, `app.dart:24`:
- 폴더 `<getApplicationSupportDirectory>/samples/`: `{sha256}.webp` + `list.json`.
- `sampleSyncProvider` 가 앱 켤 때 한 번: `api.samples()` → 빈 목록이면 아무것도 안 지움 → `update()` 가 없는 파일만 하나씩 받고, `sha256.convert(bytes) != s.sha256` 이면 FormatException 으로 멈춤, `.part` 에 쓰고 `rename`(원자적), **전부 받은 뒤** `list.json` 을 `.part`→rename. 오류는 삼키고 다음 실행 때 이어서.
- `load()` 는 파일이 있는 항목만 돌려주고, 목록에 없는 옛 파일은 이때 지움(받는 중엔 안 지움 — 보는 화면 보호). 화면엔 다음 실행부터.
- 앱은 304 를 안 쓴다: `samples()` 는 `_send('GET', …)` 만 하고, `apps/mobile/lib` 에 `If-None-Match`/ETag 를 다루는 코드가 없다(grep 확인). 서버의 ETag 는 지금 앱에선 놀고 있다 — 필터 목록에선 붙이면 좋다.
- 앱 안 기본 견본은 `samples.g.dart`(ssot), 받은 것은 `filter_thumbs.dart` 가 `sampleStoreProvider` 로 섞어 씀.

**필터에 그대로 가져올 것**: 목록+ETag, 해시 이름 immutable 파일, 받은 뒤 sha256, `.part`→rename, 전부 받은 뒤 목록 교체, 빈 목록이면 지우지 않기, 앱 안 기본값 + 받은 것 합치기, 운영자 PUT + `bc_tool … push`.
**필터에서 바꿀 것**: ① 목록 서명·version·expires·min_app ② 파일 정리(`load()` 의 '목록에 없으면 지움')를 **저장된 작업이 쓰는 LUT 는 남기도록** ③ 서버도 낸 LUT 를 지우지 않음 ④ 파일 확장자 `.png`, 크기 상한 ~200KB(지금 최대 160KB), 16비트 PNG·33³ 모양 검사(서버 `PUT` 과 앱 디코드 양쪽) ⑤ 기기에 없는 필터를 sha256 으로 다시 받는 길(저장된 작업 열 때).

---

## 7. 지금 필터를 읽는 곳과 '기기에 없는 필터 id' 가 깨뜨리는 것

필터 목록은 생성 상수 `builtInFilters`(`packages/edit_core/lib/src/gen/filters.g.dart`, 원본 `ssot/filters.yaml` 147줄) 하나다. 앱·코어 17곳이 이것을 직접 돈다(`grep -rln builtInFilters`: render_plan, editor_controller, photo_choices, live_math, live_photo, filter_thumbs, templates_page, launch_film, home_page, onboarding_page, camera_controller, live_camera_engine, video_page …).

LUT 경로는 `FilterDef.lutAsset()` = `'assets/luts/${lut}_v$version.png'` (`filter_def.dart:80`) → **번들 자산 경로뿐**. 읽기는 `LutCache.table()` 이 `(bundle ?? rootBundle).load(asset)` (`live_photo.dart:46-55`).

해시: `RenderPlan.hash` (`render_plan.dart:244-262`, v3) 는 `luts: {id: [version, sha256]}` 를 넣는다 — `_lookup(catalog, s)` 가 `catalog[s.params['filter']]` 로 찾고, catalog 기본값은 `_builtInFilters`. `RenderPlan.build(filters: …)`(`render_plan.dart:71`)로 다른 목록을 넣을 수 있는 자리는 이미 있다.

저장된 작업의 `filter.lut` op `params.filter` 가 기기 목록에 없으면:

| 곳 | 지금 동작 |
|---|---|
| `LutCache.table` (`live_photo.dart:46-47`) | `ArgumentError('모르는 필터: …')` |
| 편집 미리보기 `_ensureFilter` (`live_photo.dart:1298-1331`) | 오류를 삼키고 **원본을 그대로 보여 줌** ("오류 화면 없이") → 사용자는 필터가 말없이 사라진 것으로 봄 |
| 머리색 등 덧칠 (`live_photo.dart:1076-1096`) | 삼키고 원래 그대로 |
| 효과 값 (`live_math.dart:674-690`) | `def == null` → 필터에 딸린 그레인·비네트·할레이션·반짝이 0 |
| 내보내기 (`dart_exporter.dart:128-129`) | `luts.table` 이 던짐 → **저장 실패** (사용자에게 어떻게 보이는지 미확인) |
| `RenderPlan.hash` | `luts` 맵에서 그 필터가 빠짐 → 필터가 있을 때와 다른 해시. 나중에 받으면 해시가 또 바뀜 (같은 사진이 '저장 안 됨'으로 보일 수 있음) |
| 카메라 `filterIdOfAsset` (`live_camera_engine.dart:283-289`) | `builtInFilters` 의 자산 경로와 비교 → 받은 필터는 null → 효과 꺼짐, `look_bake.dart:36` 도 같은 함수 |
| `editor_controller.dart:437`, 카메라 묶음(`cameras.yaml` 의 filterId), 일괄(`batch_look.dart`), 콜라주 | `builtInFilters.where(...).firstOrNull` → null 처리 경로마다 다름 (하나씩 확인 필요) |

**받기를 붙이려면 먼저 할 일 (제안)**
1. `FilterCatalog` Provider 하나 = 앱 안 기본 + 받은 목록. 17곳의 `builtInFilters` 직접 참조를 이 Provider 로 바꾼다(SSOT 생성물은 '기본 묶음'으로 남김).
2. LUT 읽기를 '자산 경로' 대신 `(id, rev, sha256)` → 번들이면 rootBundle, 받은 것이면 `<root>/luts/{sha256}.png` 파일. 카메라 `filterIdOfAsset` 처럼 경로 문자열로 id 를 거꾸로 찾는 곳을 없앤다.
3. 저장된 작업이 모르는 필터를 만나면: 조용히 원본 X → '필터를 받는 중' 상태로 sha256 으로 받기 시도, 오프라인이면 무엇이 안 됐는지 + 할 일을 문구로(20장 규칙), 내보내기는 막고 이유를 보여 줌.
4. `RenderPlan.hash` 는 지금처럼 `[rev, sha256]` 를 넣되, 목록에 없을 때도 op 에 적힌 sha256 을 쓰도록 **op 에 LUT sha256 을 같이 저장**하는 것을 검토(EditStack `schemaVersion` 마이그레이션 필요 — CLAUDE.md 3장). 그래야 해시가 '받았나 안 받았나'에 따라 흔들리지 않는다.
5. 파일 정리: 받은 LUT 는 저장된 작업(앱 DB)이 하나라도 쓰면 지우지 않는다.

이건 되돌리기 어려운 결정(저장 형식·서버 계약)이라 ADR 0011 을 이어받는 새 ADR 이 필요하다.

---

## 출처 모음

- Apple App Review Guidelines: https://developer.apple.com/app-store/review/guidelines/
- Apple ODR 폐기: https://developer.apple.com/help/app-store-connect/reference/on-demand-resources-size-limits/
- Apple Background Assets: https://developer.apple.com/documentation/backgroundassets · BAAssetPackManager(iOS 26): https://developer.apple.com/documentation/backgroundassets/baassetpackmanager · WWDC25 세션: https://developer.apple.com/videos/play/wwdc2025/325
- Apple iCloud 백업 최적화: https://developer.apple.com/documentation/foundation/optimizing-your-app-s-data-for-icloud-backup · isExcludedFromBackup: https://developer.apple.com/documentation/foundation/urlresourcevalues/isexcludedfrombackup
- Apple Identity Pinning: https://developer.apple.com/news/?id=g9ejcf8y
- Google Play Device and Network Abuse: https://support.google.com/googleplay/android-developer/answer/9888379?hl=en
- Play Asset Delivery: https://developer.android.com/guide/playcore/asset-delivery
- Android Network Security Config: https://developer.android.com/privacy-and-security/security-config
- path_provider: https://pub.dev/documentation/path_provider/latest/path_provider/getApplicationSupportDirectory.html · https://pub.dev/documentation/path_provider/latest/path_provider/getApplicationCacheDirectory.html
- TUF 보안 모델: https://theupdateframework.io/security/ · CVE-2022-29173: https://nvd.nist.gov/vuln/detail/CVE-2022-29173
- Dart Ed25519: https://pub.dev/documentation/cryptography/latest/ (미검토)
