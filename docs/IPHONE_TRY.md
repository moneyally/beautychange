# 내 아이폰에 바로 깔아 써 보기 (맥 없이, 0원)

가게(App Store)에 올리기 전에 써 보는 길이다. 앱 파일은 GitHub Actions `ios_app` 이 굽고(서명 없음), 깔 때 자기 애플 계정으로 서명한다.

- 앱 파일: Actions → `ios_app` → 맨 아래 `beautychange-ipa` (14일 보관, 깃허브 로그인 필요). 다시 굽기 = [Run workflow].
- 써 보기용 시작점은 `apps/mobile/lib/main_try.dart`: PRO 가 열려 있다. 서버 주소·결제 키가 없어서 AI·로그인·구매는 안 보인다.
- 무료 애플 계정이면 7일마다 다시 깔아야 하고 한 폰에 3개까지다 (https://sideloadly.io/faq).
- 아이폰 iOS 18 이상.

정식으로 나눠 주려면 애플 개발자 계정(1년 $99)과 TestFlight 가 필요하다.
