---
name: effect-factory
description: 카메라 얼굴 효과(글리터·동물 귀·안경·선글라스·화면 효과…)를 공장처럼 여러 개 찍어내는 방법. 값 묶음을 적으면 견본 얼굴에 그려 한 장으로 모아 보여 준다. "효과 만들어", "글리터 더", "안경 추가", "이 사진 필터랑 똑같이", "AR 효과", "여러 개 찍어내", 참고 사진을 주며 맞춰 달라고 할 때 꼭 쓴다.
---

# 효과 공장

효과 이름을 아는 코드는 만들지 않는다. **재료(FORMAT.md)와 값**만 조합한다. 새 효과 = `packs/*.json` 한 줄.

## 만드는 순서 (건너뛰지 않는다, 오너 규칙 2026-12-25)
1. 값을 적고 찍는다.
2. **얼굴이 크게 보이게** 잘라서 본다. 작은 모음 그림으로는 흠이 안 보인다.
3. **일부러 트집을 잡는다. 15살 여자애가 친구한테 보여 줄 수 있나?** 가면 테두리, 때처럼 보이는 회색, 물감 튄 점, 색종이 같은 렌즈, 눈 가림, 머리카락·손 위에 떠 있는 것, 색만 다른 같은 룩.
4. 흠을 말로 적고 고친 뒤 다시 찍는다. 두세 번은 돈다. 끝까지 별로인 것은 **뺀다** (개수 채우기 금지).
5. 그다음에만 오너에게 보낸다. 뺀 것과 아직 별로인 것도 같이 말한다.

## 찍어내기
```bash
export PATH=/opt/flutter/bin:$PATH
F=.claude/skills/effect-factory
python3 $F/scripts/factory.py setup                  # 새 컨테이너에서 한 번 (2~3분)
python3 $F/scripts/looks.py                          # 룩 값 → packs/*.json
python3 $F/scripts/factory.py make packs/glitter.json  # 26개 약 40초 → /tmp/fx_factory/out/glitter/sheet.png
```
새 룩은 `scripts/looks.py` 에 한 덩어리로 적는다. 안경은 `scripts/glasses_styles.json` 에 값 한 줄.

## 앱에 넣기 (ADR 0062)
```bash
python3 $F/scripts/to_app.py                         # 룩·안경 값 → design/effects/<id>.json
# ssot/face_effects.yaml 에 한 줄(id·group·glitter·tier·label) + ARB 이름 → 
(cd tool && dart run bin/bc_tool.dart gen && dart run bin/bc_tool.dart check)
cd apps/mobile && flutter test test_shots/face_fx_preview_test.dart test_shots/face_fx_sheet_test.dart   # 앱이 그린 그림을 눈으로
```
앱 코드는 고칠 것이 없다. 앱에서만 다르게 보이는 것(코 자리 등)은 `to_app.py` 의 `tune` 에 적는다 — `design/effects` 를 손으로 고치면 다음에 덮인다.
- `skin` = 효과가 같이 켜는 피부 매끈(글리터 45·안경 30, 60 넘으면 검사가 막는다). `eyes` = 같이 켜는 눈 크기(보통 35, 40 까지, 어두운 선글라스는 없음 — ADR 0064). 둘 다 카메라 보정 막대에 보이고 사람이 바꾸면 그 값이 이긴다.
- 떨어지는 것(`air`)은 36바퀴 뒤 처음과 같아야 한다 (안 그러면 되풀이할 때 툭 끊긴다).
- 금테는 색을 짙게 해서 곱한다 (`fx_glasses.dart _deep`). 그대로 곱하면 카키색으로 죽는다.

## 부품 (시험대 엔진 `apps/mobile/test_shots/fx_lab/`)
| 부품 | 뜻 | 자주 쓰는 값 |
|---|---|---|
| `scatter` | 각도가 제각각인 작은 거울 조각을 뿌린다. 대부분 은은하고 빛 맞은 몇 개만 터진다 | `per`(눈 사이² 당 개수) `size` `cols` `shape`(flake chip hex dot heart star petal foil bokeh moon) `iri`(무지개) `low`(가장 어두운 조각, .8 아래면 때처럼 보임) `cross`(별빛 비율) `clump`(뭉침) |
| └ 자리 `where` `not` | 얼굴 점 번호를 잇는 선 `line`+굵기 `r`, 안쪽 `poly`, 전체 `all`. 왼쪽만 적으면 오른쪽도 | 애교살 `[112,26,22,23,24,110,25]` 광대 `[36,50,117,111,143,156]` |
| └ 얼굴 밖 | `path`(모양 안) `line`(모양 테두리) `hair`(머리카락) `air`(공기) | 귀·링·날개·눈 |
| `gems` | 깎은 보석·진주를 선 위에 고르게 | `kind` gem pearl drop heart marquise, `n` `size` `off` |
| `draw` `color` `grid` … | FORMAT.md | |
| `glasses` | 3D 안경 (`glasses.js`). 렌즈 = 뒤가 비치는 색(곱하기) + 비친 창(밝은 것만) + 테 | `pts`(모양 점) `sq` `rim` `thick` `tint` `tint2` `tintA` `fade` `shine` `tort` `studs` `clear` |

## 참고 사진과 맞출 때 (순서대로, 건너뛰지 않는다)
1. 크게 잘라 본다. 알갱이 모양·번짐·비어 있는 자리(눈 둘레·입)·가장자리를 말로 적는다.
2. **잰다**: `factory.py measure 사진 x,y,w,h 눈사이픽셀`. 같은 자로 내 그림도 재서 개수·지름·밝기를 맞춘다.
3. 물건(안경 등)은 눈금 깔고 확대해 윤곽 점을 딴다. 눈대중으로 찍으면 모양이 틀어진다 (실제로 두 번 틀렸다).
4. 참고와 내 것을 **나란히** 놓고 본다. 맞기 전에는 됐다고 하지 않는다.
- 상표 무늬(로고·브랜드 장식)는 옮기지 않는다. 오너가 보낸 사진은 저장소에 넣지 않는다.

## 배운 것
- 글리터는 점이 아니라 거울 조각이다. 하얀 점을 뿌리면 물감 튄 것처럼 보인다 (30개를 다시 만든 이유).
- 가장자리는 얼굴이 옆으로 돌아가는 정도 + 얼굴 둘레 선으로 저절로 사라지게 한다. 안 그러면 이마에서 뚝 잘려 가면이 된다.
- 알갱이는 얼굴 살 마스크 위에만: 앞머리·손·마스크 위에 떠 있으면 바로 가짜 티가 난다.
- 자리는 네모·동그라미가 아니라 **화장하는 선**(애교살·광대·아이홀)을 따라간다.
- 코처럼 얼굴에 붙는 그림은 `on:"skin"`, 귀·링은 `on:"head"`. 거꾸로 하면 옆얼굴에서 어긋난다.
- 색 렌즈에 그림자를 같이 깔면 칙칙해진다 → 그림자는 테만. 렌즈가 평평하면 색종이다 → 볼록하게.
- 피부에 색 판을 깔지 않는다. 이마에 경계가 보이고 피부색 바꾸기가 된다.
- 안경은 그림이 아니라 3D: 두께·빛·그림자, 다리는 머리카락 뒤로, 앞면은 얼굴에 안 가려지게.
- 점 하나하나에 붙이지 않고 **머리 자세 하나**(`pose3d.py`)에 붙인다.
- 흔들림: 손떨림+급한 움직임 시험에서 벗어남이 눈 사이의 약 2%. 여기에 거르개를 더 얹으면 늦어져서 3배 나빠지고, 2장면 늦게 그리면 6배 나빠진다 → **찾은 그 장면에 그린다.**
- 투명 뿔테는 `clear`(0~1)로: 정면은 비치고 꺾인 데만 제 색. 흰색을 반투명으로 칠하면 물안경이 된다. `clear` 는 앱 엔진에만 있어서 시험대에서는 막힌 테로 보인다 → 눈 확인은 `apps/mobile/test_shots/mesh_fx_shot_test.dart`.
- 알 모양 `pts` 는 −1~1 이고 `w`·`h` 로 키운다. 납작하고 바깥이 올라간 모양(날개)에는 두꺼운 테보다 테 없는 알이 낫다.
- 뺀 것: 스포티(방패형). 네 번 고쳐도 별로였다.
- 반테·반테 선글라스 모양은 오너가 좋다고 했다. 값과 빛을 건드리지 않는다.

## 들어 있는 것
`FORMAT.md` 재료 적는 법 · `examples/` 사람들이 쓸 법한 부탁 40개와 그 답 · `scripts/` · 그리는 엔진 `apps/mobile/test_shots/fx_lab/`.
도구: MediaPipe(Apache-2.0), three.js(MIT). 견본 얼굴은 우리 가상 인물.
