# 브랜드 — 앱 아이콘

- 두 안 (오너가 GPT 로 만든 그림, 2026-12-21):
  - **A 손거울 + 렌즈** (로즈 바탕·흰 도형) `icon_original_reference.png` → **확정** (오너 2026-12-21), 앱에 들어감
  - **B 셔터 + 물결** (흰 바탕·로즈 도형) `icon_b_original_reference.png`
  - 바꾸려면 `make_icons.py` 의 `DESIGN = "b"` 후 실행. 두 안 미리보기: `--preview` → `icon_a/b_preview_1024.png`.
- 원본은 `make_icons.py` 안의 도형 값(1024 기준 좌표)과 색(`ssot/design_tokens.json` light.accent `#D63A62`).
  받은 그림의 울퉁불퉁한 가장자리·받침대 가운데 네모 홈·배경 얼룩은 AI 그림 흔적이라 빼고 같은 비율로 다시 그렸다.
- 고치면: `python3 design/brand/make_icons.py` → iOS AppIcon 세트, 안드로이드 옛 아이콘·적응형(앞·배경·테마 단색),
  `icon_master_1024.png`, 스토어용 `icon_store_512.png` 가 한 번에 바뀐다. 만든 파일은 직접 고치지 않는다.
- 안드로이드 적응형: 108dp 캔버스의 보이는 가운데 72dp 에 아이콘 한 장을 맞춘다 (가장 먼 점 약 24dp, 안전 원 33dp 안).
- 미확인: 실제 기기 홈 화면·설정의 테마 아이콘 모양.
