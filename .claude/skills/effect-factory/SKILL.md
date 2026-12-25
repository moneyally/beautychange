---
name: effect-factory
description: 카메라 얼굴 효과(글리터·동물 귀·안경·선글라스·화면 효과…)를 공장처럼 여러 개 찍어내는 방법. 값 묶음을 적으면 견본 얼굴에 그려 한 장으로 모아 보여 준다. "효과 만들어", "글리터 더", "안경 추가", "이 사진 필터랑 똑같이", "AR 효과", "여러 개 찍어내", 참고 사진을 주며 맞춰 달라고 할 때 꼭 쓴다.
---

# 효과 공장

효과 이름을 아는 코드는 만들지 않는다. **재료(FORMAT.md)와 값**만 조합한다. 새 효과 = `packs/*.json` 한 줄.

## 찍어내기
```bash
export PATH=/opt/flutter/bin:$PATH
python3 .claude/skills/effect-factory/scripts/factory.py setup                      # 새 컨테이너에서 한 번 (2~3분)
python3 .claude/skills/effect-factory/scripts/factory.py make packs/glitter.json    # 30개 약 30초 → /tmp/fx_factory/out/glitter/sheet.png
```
`sheet.png` 를 **눈으로 보고** 고친 뒤 오너에게 보낸다. 안 본 그림을 됐다고 하지 않는다.

## 꾸러미 한 줄에 쓰는 값
| 값 | 뜻 |
|---|---|
| `glitter: [{cols, zone, density, big, seed}]` | 알갱이 색들 · 자리(all cheek nose tear under temple forehead lid half) · 촘촘함 |
| `dots: [{n,size,seed,a,col,zone,shape,…}]` | 모양 뿌리기 (dot star heart gem hex snow moon) |
| `ears / nose / whiskers` | 손그림 귀(panda cat bunny bear pup) · 코 · 수염. 색·크기·자리 전부 값 |
| `glasses` | `scripts/glasses_styles.json` 이름 또는 값 묶음 (3D, `glasses.js`) |
| `smooth, eye, tone` | 밑바탕: 피부 매끈, 눈 살짝(0.16 상한), 밝기 |
| `extra` | FORMAT.md 레이어를 그대로 |

## 참고 사진과 맞출 때 (순서대로, 건너뛰지 않는다)
1. 크게 잘라 본다. 알갱이 모양·번짐·비어 있는 자리(눈 둘레·입)·가장자리를 말로 적는다.
2. **잰다**: `factory.py measure 사진 x,y,w,h 눈사이픽셀`. 같은 자로 내 그림도 재서 개수·지름·밝기를 맞춘다.
3. 물건(안경 등)은 눈금 깔고 확대해 윤곽 점을 딴다. 눈대중으로 찍으면 모양이 틀어진다 (실제로 두 번 틀렸다).
4. 참고와 내 것을 **나란히** 놓고 본다. 맞기 전에는 됐다고 하지 않는다.
- 상표 무늬(로고·브랜드 장식)는 옮기지 않는다. 오너가 보낸 사진은 저장소에 넣지 않는다.

## 배운 것
- 흰 글리터 = `dodge` 섞기 + 동그란 알갱이: 내 얼굴 빛에 따라 밝은 데는 터지고 머리 위는 약해진다. 색 글리터는 dodge 하면 하얗게 날아간다 → 제 색으로 얹고 하얀 속점.
- 피부에 색 판을 깔지 않는다. 이마에 경계가 보이고 피부색 바꾸기가 된다.
- 안경은 그림이 아니라 3D: 두께·빛·그림자, 다리는 머리카락 뒤로, 앞면은 얼굴에 안 가려지게.
- 점 하나하나에 붙이지 않고 **머리 자세 하나**(`pose3d.py`)에 붙인다.
- 흔들림: 손떨림+급한 움직임 시험에서 벗어남이 눈 사이의 약 2%. 여기에 거르개를 더 얹으면 늦어져서 3배 나빠지고, 2장면 늦게 그리면 6배 나빠진다 → **찾은 그 장면에 그린다.**
- 아직 덜 된 것: 두꺼운 뿔테·호피 무늬·방패형 (장난감처럼 보여 뺐다).

## 들어 있는 것
`FORMAT.md` 재료 적는 법 · `examples/` 사람들이 쓸 법한 부탁 40개와 그 답 · `scripts/` · 그리는 엔진 `apps/mobile/test_shots/fx_lab/`.
도구: MediaPipe(Apache-2.0), three.js(MIT). 견본 얼굴은 우리 가상 인물.
