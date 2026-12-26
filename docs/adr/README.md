# ADR (결정 기록)

| 번호 | 제목 |
|---|---|
| [0001](0001-ssot-and-codegen.md) | SSOT 파일과 bc_tool 생성기 |
| [0002](0002-edit-stack-render-plan.md) | 비파괴 편집: EditStack 과 RenderPlan |
| [0003](0003-silent-capture-default.md) | 무음 촬영을 기본으로 |
| [0004](0004-filter-lut-format.md) | 필터 형식: 33³ LUT, 16비트 PNG, 런타임 피부 보호 |
| [0005](0005-engine-plugin-pigeon.md) | 엔진 플러그인과 Pigeon 계약 |
| [0006](0006-face-effects.md) | 얼굴 효과(AR 스티커) 카탈로그 |
| [0007](0007-rust-engine-core.md) | 사진 엔진은 Rust 한 벌 (bc_engine) |
| [0008](0008-server-rust-postgres-monolith.md) | 서버는 Rust + PostgreSQL, 한 프로그램 안 모듈 |
| [0009](0009-ids-time-money.md) | ID · 시간 · 돈 규칙 |
| [0010](0010-api-contract-openapi.md) | 앱 ↔ 서버 약속은 OpenAPI 한 파일 |
| [0011](0011-storage-content-packs.md) | (0043 으로 바뀜) 파일은 S3 방식 저장소, 필터는 콘텐츠 팩 |
| [0012](0012-deploy-docker-iac.md) | 배포는 처음부터 Docker, 설정은 코드로 |
| [0013](0013-gallery-read-contract.md) | 카메라 사진 격자: 보관함 읽기 채널은 경로만 |
| [0014](0014-ai-templates.md) | AI 템플릿: 서버가 프롬프트, 원장 크레딧, 암호화·자동 삭제 |
| [0015](0015-camera-zoom-focus-layout.md) | 카메라: 인스타 배치 + 확대·탭 초점 채널 |
| [0016](0016-live-flutter-renderer.md) | 엔진 없는 빌드: Flutter 실시간 렌더러, 자르기 계산은 편집 코어 |
| [0017](0017-wide-screens.md) | 넓은 화면: 폰 배치를 가운데 720 폭, 격자는 칸 수만 |
| [0018](0018-on-device-face-reshape.md) | 얼굴형: 기기 안 ML Kit 윤곽 + 국소 휘기 셰이더 |
| [0019](0019-generous-free-no-save-wall.md) | 무료는 넉넉하게, 저장 순간 결제창 금지 |
| [0020](0020-device-tier-camera-beauty.md) | 카메라 보정 등급: 기기 정보를 엔진에 묻고 규칙은 앱 하나 |
| [0021](0021-skin-protect-cap.md) | 피부 보호: 원래 색으로 되돌리기 → 변화에 부드러운 상한 |
| [0022](0022-ai-result-report.md) | AI 결과 신고: 앱 안에서 신고, 신고한 장은 숨기고 운영자가 검토 |
| [0023](0023-live-camera-fallback.md) | 네이티브 카메라 엔진 전까지: camera 플러그인 + Flutter 셰이더로 실시간 필터·반짝이 |
| [0024](0024-ai-erase-mask.md) | AI 지우기: 보낼 사진 그대로 칠하고, 칠한 곳만 투명한 PNG 마스크를 서버로 |
| [0025](0025-revenuecat-webhook-credits.md) | 크레딧 구매·환불과 PRO 상태는 RevenueCat 웹훅으로 서버 원장에 |
| [0026](0026-accounts-apple-google-login.md) | 계정 = Apple·Google 로그인 (식별값만), 계정 삭제는 서버가 끝까지 |
| [0027](0027-identities-kakao-email-password.md) | 로그인 방법을 따로 담기 — 카카오, 이메일+비밀번호 |
| [0028](0028-on-device-database-drift.md) | 앱 안 DB = drift(SQLite), 출입증 = 보안 저장소 |
| [0029](0029-owner-decisions-2026-12-22.md) | 오너 결정 대기 항목을 추천안으로 정함 |
| [0030](0030-pro-period-credits.md) | PRO 기간 크레딧: 서버가 PRO 상태를 보고 기간마다 주고, 안 쓴 몫만 거둔다 |
| [0031](0031-curve-hsl-live-renderer.md) | 곡선·색상별 조정: 값 모양과 실시간 렌더러의 색 순서 |
| [0032](0032-film-leak-dust-procedural.md) | 필름 효과 빛 샘·먼지: 그림 파일 없이 코드로, 결과 칸 기준 자리 |
| [0033](0033-auto-tone-macro.md) | 자동 보정(macro): 분석 값으로 기본 조정 한 줄을 만든다 |
| [0034](0034-face-effects-live-drawing.md) | 얼굴 효과는 우리 코드가 얼굴 점 위에 그린다 (외부 AR SDK 안 씀) |
| [0035](0035-makeup-live-drawing.md) | 화장은 얼굴 점 위에 우리 코드가 그리고, 필터·톤 뒤에 얹는다 (가린 입술·입 속 제외) |
| [0036](0036-id-photo.md) | 증명사진: 용도마다 되는 것을 다르게, 전부 기기 안에서 |
| [0037](0037-per-face-edit.md) | 여러 명 사진: 고른 사람만 고친다 (얼굴 번호 = 얼굴 자리) |
| [0038](0038-promises-to-users.md) | 사용자에게 한 약속: 무료는 계속 무료·쓰던 것은 안 사라짐·고른 사람에게만 |
| [0039](0039-face-parts-warp.md) | 얼굴 부위 도구: 부품 두 개(타원 자리·세로 띠)에 값만 다르게 |
| [0040](0040-my-looks-presets.md) | 내 보정: 저장해 두고 다음 사진에 한 번에 (기기 안, 무제한, 무료) |
| [0041](0041-push-by-hand.md) | 손으로 밀기: 그물 하나에 획을 쌓고 사진은 원본에서 한 번만 다시 읽는다 (무료) |
| [0042](0042-decor-layers.md) | 꾸미기: 글자·스티커는 원본 사진에 붙은 층, 프레임은 사진 바깥, 모자이크는 되돌려 읽을 수 없게 |
| [0043](0043-phone-and-server-storage.md) | 저장은 폰과 우리 서버 두 곳, 바깥 저장 서비스(S3 등)는 쓰지 않는다. 견본 사진은 서버에서 |
| [0044](0044-age-15.md) | 올해 15살이 되는 사람부터. 보호자 동의 화면 없앰, 15~17살 첫 AI 는 보호자 동의 확인 단추 |
| [0045](0045-camera-bundles.md) | 카메라 하나 = 있는 도구 값의 묶음 (전부 무료, 손잡이는 진하기·입자 둘) |
| [0046](0046-draw-by-hand.md) | 그리기: 그림이 아니라 획을 저장한다 (펜·형광펜·크레용·네온, 무료) |
| [0047](0047-anonymous-events.md) | 이용 통계는 우리 서버에, 누구인지 모르게 (켤 때마다 바뀌는 번호만, 180일) |
| [0048](0048-hold-to-record.md) | 셔터를 꾹 누르면 동영상 (최대 60초, 보이던 느낌 그대로 기기에서 굽기) |
| [0049](0049-collage.md) | 콜라주: 틀은 '나눔 글' 한 줄, 미리보기·저장이 같은 그리기. 기기 안에서만, 전부 무료 |
| [0050](0050-legs-and-perspective.md) | 다리 길이·원근: 새로 굽지 않고 그릴 때 편다. 자리 바꾸기는 한 곳 |
| [0051](0051-person-and-background.md) | 배경 흐림·인물·배경 빛: 증명사진의 사람 지도를 같이 쓴다. 사람이 없으면 도구를 숨긴다 |
| [0052](0052-batch.md) | 여러 장 보정: 보정 한 벌을 모든 사진에, 저장은 한 장씩. 무료 |
| [0053](0053-horizon.md) | 회전 판(각도 자 0.1°)과 자동 수평: 믿을 만한 선이 있을 때만, 눌렀을 때만 |
| [0054](0054-color-look.md) | 사진 따라하기: 색감 숫자 17개만 재서 필터 자리에, 폭에 상한·살은 절반 |
| [0055](0055-photo-sticker.md) | 내 사진 스티커: 열면 오려져 있고, 아쉬우면 붓으로. 앱 폴더에 투명 PNG |
| [0056](0056-hair-neck.md) | 머리 염색·목 톤: 4.4MB 모델을 앱에 넣고 기기에서, 내 사진에 염색해 본 카드 |
| [0057](0057-album-video.md) | 앨범 영상 보정: 고르면 바로 재생, 필터 톡, 저장 때 한 번만 굽기 (1920·30장·60초) |
| [0058](0058-account-care.md) | 로그인 방법 묶기·기기 끊기·비밀번호 바꾸기, 신고 쌓인 템플릿 멈추기 |
| [0059](0059-my-effects.md) | 내 효과: 한 번에 저장, 원본 왼쪽에 내 얼굴 동그라미, 값만 담기 |
| [0060](0060-simple-look.md) | 심플하게: 둥근 단추·아이콘 탭·큰 글씨·같은 [저장], AI 탭은 대화 + 멈추기 |
| [0061](0061-video-more.md) | 영상 보정 넓히기: 피부 셋·글자·스티커·속도·비율, 굽기는 한 번 |
| [0062](0062-effect-engine.md) | 얼굴 효과 새 엔진: 얼굴 점 478개 + 값으로만 된 효과(글리터·입체 안경) |
| [0063](0063-shoot-ways.md) | 찍는 방식: ∞(장면을 모아 되돌아오는 영상)·네컷·손 떼고, 왼쪽 아이콘으로 |
| [0064](0064-live-eyes.md) | 카메라 눈 크기, 얼굴 효과가 매끈·눈 크기를 보이게 같이 켬 |
| [0065](0065-album-video-effects.md) | 앨범 영상에 얼굴 효과: 구간을 미리 훑어 얼굴을 찾아 둔다 |
| [0066](0066-effect-maker.md) | 내 효과 만들기: 앱에 든 효과를 조각으로 나눠 골라 섞는다 |

새 결정은 다음 번호로 파일을 만들고 이 표에 넣는다. 형식: 상태 · 맥락 · 결정 · 결과.
