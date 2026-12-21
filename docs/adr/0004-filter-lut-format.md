# 0004. 필터 형식: 33³ LUT, 16비트 PNG, 런타임 피부 보호

- 상태: 채택 (2026-12-20). 피부 보호 식은 ADR 0021 로 바뀜 (되돌리기 → 변화 상한).

## 맥락

필터가 수십 개이고 카메라 실시간(30fps 이상)과 사진 저장에서 같은 결과가 나와야 한다.
필터가 피부색을 크게 틀면 "얼굴이 이상해진다"는 불만이 가장 많다.

## 결정

- 색 변환은 33×33×33 3D LUT 로 굽는다. 파일은 16비트 PNG 띠(가로 = r + b × 33, 세로 = g), 사면체 보간.
- 레시피(`design/filters/*.yaml`) 또는 `.cube`를 `bc_tool lut bake`로 굽고, `lut verify`가 승인 기준
  (`quality_gates.yaml filters`: 피부 색상 이동, 채도 변화, 하이라이트, 회색 틀어짐, 검정 들뜸)을 잰다.
  `lut pack`이 sha256 을 `filters.yaml`에 적는다.
- 피부 보호는 LUT 에 굽지 않고 런타임에 OkLCh 에서 피부 마스크 위 색상·채도를 원래 쪽으로 되돌린다
  (`skin_protect` 0~100). 같은 수식이 `recipe.dart`, edit_core, `filter.frag`에 있다.

## 결과

- 필터 하나 ≈ 수십 KB. 앱 크기 상한은 `install_size_mb_max`로 본다.
- 수식을 바꾸면 세 구현을 함께 바꾸고 모든 필터를 다시 검사한다.
