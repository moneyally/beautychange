# 다섯 기능을 자연스럽게 — 조사와 실험 (2026-12-25)

대상: ① 얼굴·목 피부톤 맞추기 ② 앨범 영상 보정 ③ 이 사진 색감 따라하기 ④ 내 사진 스티커 ⑤ 자동 수평.
방법: 웹 검색·공식 문서·저장소 라이선스 파일을 직접 열어 보고, ①③④⑤는 가상 인물 13장 + CC0 사진 82장에 실제로 돌려 눈으로 봤다. 앱 코드는 아직 안 바꿨다 (실험은 파이썬). 실제 폰 속도·발열은 미확인.

## 결론

| | 자연스러움을 가르는 것 | 고른 길 | 새로 드는 것 |
|---|---|---|---|
| ⑤ 수평 | 틀릴 바엔 안 나서기 | 선분 각도. 세로·가로가 같은 말을 할 때만 제안 | 없음 |
| ③ 색감 | 물건 색이 아니라 '입혀진 색감'만 옮기기 + 살 지키기 | 무채색에 가까운 화소로 색감을 재고 폭에 상한 | 없음 (있는 사람 마스크) |
| ④ 스티커 | 머리카락 끝에 섞인 배경색 빼기, 손에 든 물건까지 | 기기 기본 '피사체 따기' + 우리 가장자리 다듬기 + 고치기 붓 | 안드로이드 플러그인 하나 |
| ① 피부톤 | 목 그늘 남기기, 옷 안 물들이기 | 얼굴·몸 피부를 나누는 모델 + 색 거르기 | 모델 16.4MB (처음 쓸 때 받기) |
| ② 앨범 영상 | HDR 색, 깜빡임, 오래 걸림 | 있는 굽기에 HDR 변환·길이 제한을 더함. 얼굴 효과는 다음 단계 | 고르기·자르기 화면 |

만드는 순서 추천: ⑤ → ③ → ④ → ① → ②.

## ① 얼굴·목 피부톤 맞추기

- 전문가용 프로그램(Evoto)은 얼굴용·몸용·둘 사이 맞추기를 따로 두고, 기준색은 **밝은 곳이나 중간 밝기에서** 재고 그늘진 데는 피하라고 한다.
- 단순히 평균색을 옮기면 실제로 깨진다: 흰 목도리가 분홍이 되고(모델이 목도리를 '몸 피부'로 봄), 손이 하얗게 날아가고, 턱 밑 그늘이 사라진다.
- 우리 식 (OkLab):
  1. 얼굴·몸 피부 각각 **빛 받은 화소**(밝기 55~92% 구간)의 가운데 색을 기준으로.
  2. 얼굴 살색과 색 방향이 62° 넘게 다르거나 채도가 너무 낮은 자리는 뺀다 → 목도리·옷이 빠진다. 남은 피부가 적으면(0.4% 미만) 도구를 숨긴다.
  3. 색은 차이의 85%(상한 0.03), 밝기는 65%(상한 0.07)만. 밝기는 **더하지 않고 곱한다** → 그늘이 그늘로 남는다.
  4. 이미 얼굴만큼 밝은 데(플래시 받은 손)는 더 안 밝힌다. 손끝은 아직 살짝 분홍이라 만들 때 한 번 더 손본다.
- 모델 없이 색으로만 찾기는 **안 된다**: 살이라고 고른 것 중 진짜가 평균 39% (니트·머리로 샘). 얼굴·몸 피부·머리·옷을 나누는 MediaPipe SelfieMulticlass(Apache-2.0, 256², Pixel 6 에서 그래픽 칩 71ms·CPU 218ms)가 필요하다.
- 모델 파일이 16.4MB → 앱에 넣지 말고 처음 쓸 때 우리 서버에서 받아 기기에 둔다. 사진은 밖으로 안 나간다.
- 덤: 같은 모델이 머리카락도 나눠 준다 → **머리 염색을 AI 비용 없이 기기에서** 해 볼 수 있다 (자연스러움은 미확인).
- 여러 명이면 몸 피부를 가장 가까운 얼굴에 맞춘다 (미실험).

## ② 앨범 영상 보정

- 굽기는 이미 있다(ADR 0048: Android Media3 1.11.1, iOS AVFoundation). 우리 앱이 찍은 영상만 받는다.
- **지금 그대로 앨범 영상을 받으면 안 되는 것 (코드로 확인)**
  - `VideoHost.kt` 에 HDR 설정이 없다. 기본값은 'HDR 그대로'이고 우리 셰이더는 일반(SDR) 색만 안다 → `HDR_MODE_TONE_MAP_HDR_TO_SDR_USING_OPEN_GL`(API 29+, 가장 널리 됨)을 켜야 한다.
  - iOS 는 출력이 일반 색(BT.709)·30장으로 정해져 있다. 돌비비전 원본이 어떻게 보이는지는 실제 파일로 봐야 안다 (미확인).
- 고르기: Android 사진 고르기 창은 권한 없이 영상만 고를 수 있다. 창이 대신 HDR 을 바꿔 주는 기능은 Android 13+·1분 이하만 → 기대지 않고 우리가 바꾼다. iPhone 은 고르는 순간 변환·내려받기로 느릴 수 있다(애플 개발자 게시판) → 진행 표시와 취소가 꼭 있어야 한다.
- 1단계: 필터·뽀샤시·필름·피부 매끈 (얼굴을 안 따라가도 되는 것), 60초까지, 긴 변 1920, 30장. 앞뒤 자르기 포함.
- 2단계: 얼굴 효과. 장면마다 얼굴을 찾아야 해서 뜨거워진다 → 5장마다 한 번 찾고 사이는 부드럽게 잇기(One Euro 계열). 깜빡임 시험을 먼저 만든다.
- 다른 앱 영상 보정 후기는 이번 검색에서 쓸 만한 걸 못 찾았다.

## ③ 이 사진 색감 따라하기

- 흔한 공개 방식(평균·분산 맞추기, MKL)은 두 사진의 색 구성이 다르면 무너진다. 우리 실험에서도 장미 사진을 따라 하니 얼굴이 시커메지고 입술이 보라색이 됐다. Neural Preset 논문(CVPR 2023)도 같은 이유를 들고, 사람 평가에서 옛 방식 순위가 낮다.
- 우리 식:
  1. 밝기 세 구간마다 **회색에 가까운 40%** 화소의 색을 잰다 = 물건 색이 아니라 사진에 입혀진 색감. 흩어짐이 크면 그 구간은 덜 믿는다.
  2. 밝기는 분포를 60%만 따라가고 한 점이 ±0.13 넘게 안 움직인다. 색은 0.055 상한.
  3. 살은 색감 절반만, 어두워지는 건 0.03까지.
  4. 결과는 LUT 하나 + 살용 LUT 하나 → 지금 필터 길(두 장 + 마스크)에 그대로 얹힌다. 영상·여러 장 보정에도 된다.
- 남은 것: 민무늬 벽이 얼룩져 보임 → 밝기 곡선 기울기에 상한(1.6 정도). 막대 기본값은 70.
- 따라 할 사진은 기기에서 색만 재고 저장하지 않는다. '내 필터로 저장'은 색 값만.
- 못 하는 것: 하늘만·바다만 따로 바꾸기, 조명 방향.

## ④ 내 사진 스티커

- 지금 있는 사람 마스크만으로도 머리카락은 꽤 자연스럽다. 순서: 마스크를 원본 밝기에 맞춰 두 번 다듬기 → 작은 조각 버리기 → 가장자리에 섞인 배경색 빼기(블러 융합 식) → 흰 테두리(닫기 → 거리 → 살짝 번짐) → 옅은 그림자.
- **약점: 사람만 찾아서 손에 든 컵·빨대가 잘린다.** → 사진 속 '눈에 띄는 것'을 통째로 따는 기기 기능을 먼저:
  - iPhone: `VNGenerateForegroundInstanceMaskRequest` (iOS 17+, 여러 개 구분). 반려동물·음식도 된다.
  - Android: ML Kit subject segmentation (API 24+, 앱 크기 +200KB, 모델은 Play 서비스가 받음, Pixel 7 Pro 약 200ms). **시험판(beta)** 이고 붙어 있는 둘은 하나로 본다. 첫 사용 때 모델이 없으면 결과가 없다 → 사람 마스크로 대신.
  - 어느 쪽이든 **더하기·지우기 붓**이 있어야 한다 (지우기 붓 화면을 다시 씀).
- 사진 끝에 닿아 잘린 쪽엔 테두리를 안 두른다.
- 저장은 투명 PNG(지금 저장은 JPEG 뿐 → 새로). 쓰는 곳: 우리 꾸미기의 '내 스티커', 공유 창, 클립보드.
- 인스타 스토리에 스티커로 바로 보내기는 문서가 있지만(Android `ADD_TO_STORY`, iOS `instagram-stories://`) **Facebook 앱 ID 가 꼭 필요**하다 → 오너가 받아야 함. 카카오톡이 투명을 살리는지는 미확인.

## ⑤ 자동 수평

- 95장을 일부러 돌려 놓고 각도를 되찾게 했다. 선이 뚜렷하면 오차 0.1~0.3°, 애매하면 20°까지 틀린다 → 확신이 전부다.
- **세로선과 가로선이 1.2° 안에서 같은 말을 할 때**(또는 한쪽이 아주 뚜렷할 때)만 나서게 하니: 나선 경우 약 10%, 가운데 오차 0.07°, 가장 큰 오차 0.9°, 1° 넘게 틀린 것 0. 컴퓨터에서 장당 0.03초.
  (이건 '돌린 만큼 되찾기' 오차다. 원래 비스듬히 난 길·간판은 규칙을 통과해도 기울일 수 있다 — 야시장·네온 간판이 그랬다.)
- 그래서 **저절로 돌리지 않는다.** 돌리기 판의 [자동] 단추를 눌렀을 때만, 8° 안에서, 막대에 값이 보이게. 0.3° 안이면 '이미 반듯해요', 모르겠으면 '기준선을 못 찾았어요'. 셀카 대부분이 여기 해당한다.
- 우리 카메라로 찍은 사진은 찍을 때 폰 기울기를 같이 적어 두면 셀카도 된다 (기울기는 사진 파일에 안 남기고 앱 안에만).
- iPhone 의 `VNDetectHorizonRequest`(iOS 11+)는 정확도 자료를 못 찾았다. 두 폰 결과가 같도록 우리 식 하나를 쓴다.

## 라이선스 (파일을 직접 열어 확인)

| 쓸 수 있음 | 못 씀 |
|---|---|
| MediaPipe Apache-2.0 · GeoCalib Apache-2.0 · ED_Lib(선분) MIT · PyMatting MIT · BiRefNet MIT · ModFlows(maria-larchenko) MIT · color_transfer(jrosebr1) MIT | color-matcher GPL-3.0 · SA-LUT S-Lab(비상업) · PerspectiveFields Adobe 연구용 |

옛 LSD 원본 코드는 라이선스 문제로 OpenCV 에서 한 번 빠졌었다 → 옮겨 쓰지 말고 ED_Lib(MIT)을 참고하거나 직접 짠다. Photoroom 가장자리 코드·Neural Preset 은 라이선스 파일을 못 찾았다 → 코드는 안 베끼고 논문 식만. 위 ③⑤의 식은 우리가 짠 것이다.

## 출처

- Evoto 피부 보정: https://support.evoto.ai/skin-retouching/
- MediaPipe 이미지 나누기: https://developers.google.com/edge/mediapipe/solutions/vision/image_segmenter
- Media3 HDR: https://developer.android.com/media/media3/transformer/tone-mapping · 변환: https://developer.android.com/media/media3/transformer/transformations
- Android 사진 고르기: https://developer.android.com/training/data-storage/shared/photo-picker/standard
- iPhone 영상 고르기가 느린 까닭: https://developer.apple.com/forums/thread/652695
- Neural Preset: https://arxiv.org/abs/2303.13511 · MKL: https://github.com/Alibabade/color_transfer_MKL
- ML Kit 피사체: https://developers.google.com/ml-kit/vision/subject-segmentation/android
- Apple 피사체·수평: https://developer.apple.com/documentation/vision/vngenerateforegroundinstancemaskrequest · https://developer.apple.com/documentation/vision/vndetecthorizonrequest
- 인스타 스토리로 보내기: https://developers.facebook.com/documentation/instagram-platform/sharing-to-stories
- OpenCV 선분: https://docs.opencv.org/4.12.0/javadoc/org/opencv/imgproc/LineSegmentDetector.html
