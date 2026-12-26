# 내 폰에 바로 깔아 써 보기 (맥 없이, 0원)

## 아이폰

가게(App Store)에 올리기 전에 써 보는 길이다. 앱 파일은 GitHub Actions `ios_app` 이 굽고(서명 없음), 깔 때 자기 애플 계정으로 서명한다.

- 앱 파일: Actions → `ios_app` → 맨 아래 `beautychange-ipa` (14일 보관, 깃허브 로그인 필요). 다시 굽기 = [Run workflow].
- 써 보기용 시작점은 `apps/mobile/lib/main_try.dart`: PRO 가 열려 있고 결제 키가 없다. 써 보기 서버(아래)를 본다.
- 무료 애플 계정이면 7일마다 다시 깔아야 하고 한 폰에 3개까지다 (https://sideloadly.io/faq).
- 아이폰 iOS 18 이상.

정식으로 나눠 주려면 애플 개발자 계정(1년 $99)과 TestFlight 가 필요하다.

## 갤럭시

```bash
cd apps/mobile && flutter build apk --release --split-per-abi --target-platform android-arm64 -t lib/main_try.dart --dart-define=BC_API_URL=https://bc.178-104-55-232.sslip.io
```

`app-arm64-v8a-release.apk` 를 폰에서 누르면 깔린다. 구운 기계의 시험 열쇠로 서명해서, 다른 기계에서 구운 것으로 덮어 깔려면 먼저 지워야 한다.
`--split-per-abi` 를 빼면 다른 칩용 부품이 섞여 50MB 커진다.

## 써 보기 서버 (2026-12-26)

- 주소 `https://bc.178-104-55-232.sslip.io`. 다른 서비스와 같은 기계지만 폴더(`/opt/beautychange`)·사용자·데이터베이스(PostgreSQL 18)·포트가 다 따로이고 메모리·CPU 상한이 있다.
- 까는 법 `server/deploy/install.sh` — 다시 돌리면 프로그램만 갈아 끼운다. 비밀값은 그 서버의 `/opt/beautychange/env` 에만.
- 기록 `journalctl -u bc-api`, 끄기 `systemctl disable --now bc-api bc-db`.
- 백업은 아직 없다. 써 보는 동안만 쓰고, 출시할 때는 우리 도메인과 백업이 있는 자리로 옮긴다.
