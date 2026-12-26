/// 실시간 카메라가 지금 어떻게 도는지 세는 숫자 (기기 안에서만, 사진·얼굴 자리는 없다).
/// 써 보기용 앱이 화면 구석에 보여 준다 — 진짜 폰에서만 나는 느림·얼굴 못 찾음을 눈으로 읽게.
class LiveReport {
  /// 카메라가 준 장면 수.
  int frames = 0;

  /// 장면을 주는 카메라 ('폰' = 폰 코드, ADR 0072 · '플러그인') 와 마지막 장면 크기.
  String? source;
  String frameSize = '';

  /// 얼굴 찾기를 끝낸 수와 걸린 시간 합 (ms).
  int looks = 0;
  int lookMs = 0;

  /// 마지막으로 찾은 얼굴 수. 아직 안 찾았으면 -1.
  int faces = -1;

  /// 얼굴 점 모델이 안 켜져 다른 찾기로 바꾼 까닭.
  String? meshTrouble;

  /// 얼굴 찾기가 낸 마지막 오류.
  String? trouble;
}

final liveReport = LiveReport();
