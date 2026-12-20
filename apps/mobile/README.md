# apps/mobile

뷰티체인지 Flutter 앱. 규칙은 저장소 루트 [CLAUDE.md](../../CLAUDE.md)를 따른다.

```
lib/
  app/        라우터(go_router), 앱 위젯, 부트스트랩
  core/       디자인 토큰·테마, 상태 Provider, 권한 흐름, 결제, 분석, 설정, 저장소 폴더, 생성 코드(*.g.dart)
  features/   onboarding · home · camera · editor · paywall · projects · templates · my
  l10n/       app_ko.arb(템플릿) · app_en.arb
test/         위젯 테스트 (가짜 엔진·결제·저장소: test/support/test_app.dart)
```

- `*.g.dart`는 `bc_tool gen`이 만든다. 직접 고치지 않는다.
- 화면 문구는 ARB 에만 쓴다.
