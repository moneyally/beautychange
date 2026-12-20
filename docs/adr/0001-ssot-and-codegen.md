# 0001. SSOT 파일과 bc_tool 생성기

- 상태: 채택 (2026-12-20)

## 맥락

도구·필터·권한·문구·이벤트·상품 같은 사실이 Dart, Kotlin, Swift, AndroidManifest, Info.plist, ARB 에
흩어지면 한쪽만 고쳐져 어긋난다. 특히 권한 문구와 스토어 상품 id 가 어긋나면 심사 반려나 결제 실패로 이어진다.

## 결정

- 사람이 고치는 원본은 `ssot/*.yaml`, `ssot/design_tokens.json`, `design/filters/`, `app_ko.arb` 뿐이다.
- `tool/`(bc_tool)이 원본을 읽어 `*.g.dart`, 매니페스트·plist 의 `bc_tool:*` 구간, `InfoPlist.strings`,
  `strings.xml`을 만든다. 생성물은 저장소에 넣는다(빌드에 생성 단계가 없어도 앱이 돈다).
- `bc_tool check`는 스키마, ARB 키 존재·자리 표시자, 문구 금지어·길이, 이벤트 금지 속성, 권한 `never` 목록,
  색 대비, 생성물 최신 여부, LUT 존재·해시를 검사한다. `--release`는 경고도 오류로 본다.

## 결과

- 새 도구·필터·권한을 넣는 일은 YAML 한 곳 + ARB 문구 + `gen` 이다.
- 생성기 자체가 코드가 되므로 `tool/test`로 생성 결과를 검사한다.
