# 앱 그림 주문서 (GPT 이미지용)

오너가 ChatGPT(이미지 만들기)에 하나씩 붙여 넣어 만든다. 다 되면 파일 이름 그대로 이 대화에 올리면
Claude 가 크기 맞추기·압축(webp)·앱에 연결·아이콘 세트(iOS·Android)까지 한다.

규칙
- **글자·로고·워터마크는 그림에 넣지 않는다.** 글자는 앱이 위에 얹는다 (번역·문구 규칙 때문).
- 사람은 **실존 인물이 아닌 20대 성인**만. 연예인 닮게 X, 브랜드 옷·로고 X.
- 다른 앱(메이투 등)의 로고·색 조합·캐릭터를 따라 하지 않는다. 배치(사진 카드·큰 버튼)만 참고.
- 'AI 티' 막기: 피부 결이 보이게, 지나치게 매끈·반짝·대칭 X, 손가락·귀걸이·글자 깨짐 다시 뽑기.
- 같은 묶음은 한 대화에서 이어서 만들면 톤이 맞는다. 맨 처음에 아래 **공통 말**을 한 번 보내 두면 좋다.

## 0. 공통 말 (대화 처음에 한 번)

```
I'm making images for a Korean beauty camera app called "Beautychange". Keep every image in one consistent look:
real photography, not illustration. Natural skin with visible pores and texture, no plastic smoothing, no over-sharpening.
Soft, believable light. Warm off-white and blush-rose (#D63A62) accents where color is needed, otherwise true-to-life color.
People are fictional adults in their 20s (East Asian), not lookalikes of any celebrity.
Never put any text, letters, numbers, logos, watermarks or UI in the image. No brand logos on clothes.
Avoid the typical AI look: no glossy skin, no perfect symmetry, no extra fingers, no warped jewelry.
Make it look like a real phone photo, not a render: one clear light source so one side of the face is a little darker,
slight noise in shadows, matte skin with visible pores and a little natural redness, lips without gloss,
slightly asymmetric face and smile, a few clearly defined flyaway hairs, consistent fabric texture.
Hands fully visible with five correct fingers each, or kept out of frame. No extended selfie arm. Shoulders covered.
Ordinary pretty, not idol-like: relaxed genuine expression, no pout, no doll face.
```

### 받은 그림 고르는 법 (하나라도 걸리면 다시 뽑기)

1. 손가락 수·손목·팔꿈치가 맞나 (셀카 팔이 옷 덩어리면 탈락)
2. 볼·코에 모공·결이 보이나 (전체가 똑같이 반짝이면 탈락)
3. 빛이 한쪽에서 오나 (얼굴만 고르게 밝으면 탈락)
4. 옷 무늬·머리카락 끝이 녹지 않았나
5. 어깨·가슴 노출, 아이돌 같은 무표정·입 내밀기 없나 (스토어·만 14세 이상 기준)

## 1. 앱 아이콘 — `icon_master.png` (1024×1024)

두 안 중 마음에 드는 것 하나. 둘 다 뽑아 봐도 된다.

**A안 — 손거울 + 렌즈**
```
App icon, 1024x1024, square, full-bleed background (no rounded corners, no transparency — the store rounds it).
Solid blush-rose background (#D63A62) with a very subtle top-to-bottom tonal shift, no strong gradient.
In the center, a single bold white symbol: a round compact mirror seen from the front whose mirror is also a camera lens —
a thick white ring, inside it a smaller off-center white circle like a highlight, and a tiny white dot.
Flat, geometric, perfectly centered, generous empty margin (the symbol fills about 55% of the width).
No letters, no sparkles, no stars, no faces, no 3D, no shadows, no gloss. Clean vector look.
```

**B안 — 셔터 + 뒤바뀌는 곡선**
```
App icon, 1024x1024, square, full-bleed, no transparency, no rounded corners.
Warm off-white background (#FFF8F6). In the center, a bold blush-rose (#D63A62) camera shutter made of 6 rounded blades,
where one blade curves outward into a soft wave, suggesting "change". Flat vector shapes, 2 colors only,
symbol about 55% of the width, centered, plenty of margin. No letters, no sparkles, no gradient, no shadow, no 3D.
```

> 받은 뒤 할 일(Claude): 안드로이드 적응형 아이콘(앞 그림·배경 분리, 가운데 66% 안전 영역), iOS AppIcon 세트,
> 스토어 512 아이콘, 알림용 흰 단색 아이콘을 여기서 만든다.

## 2. AI 템플릿 표지 — `tpl_<id>.png` (세로 1024×1536)

카드에 2:3 그대로 쓴다 → **사람 얼굴은 가운데 위쪽**, 위아래 여백 조금. 템플릿 결과가 실제로 이렇게 나온다는 '예시'다.

받음(2026-12-21, 앱에 붙음): studio_profile · yearbook_y2k · cinematic_night · cafe_snap · film_couple · photo_booth.
**남은 것 17장: cherry_blossom · christmas_knit + 2026-12-21 추가 15장(아래 표 맨 끝).** 받은 6장과 같은 대화에서 이어 만들면 톤이 맞는다.
표지를 바꾸면 `ssot/ai_templates.yaml` 그 템플릿의 scene(프롬프트)도 표지 장면에 맞춘다 — 예시와 결과가 달라 보이면 안 된다.

| 파일 | 붙여 넣을 말 |
|---|---|
| `tpl_studio_profile.png` | `Portrait 1024x1536. A chest-up studio profile photo of a woman in her 20s with a relaxed natural expression, seamless warm light-gray paper backdrop, soft key light from the left, clean high-end studio look, natural skin texture, true-to-life color. Face in the upper middle of the frame.` |
| `tpl_yearbook_y2k.png` | `Portrait 1024x1536. An early-2000s school yearbook portrait of a young man in his early 20s, slight smile, shoulders square to the camera, plain mottled blue studio backdrop, flat school-photo lighting, film scan with mild grain and a slightly warm cast. Face in the upper middle.` |
| `tpl_cinematic_night.png` | `Portrait 1024x1536. A woman in her 20s standing on a rain-wet downtown street at night, looking slightly off camera, blurred neon shop lights behind her (no readable signs), cinematic color grade, gentle film grain, moody but natural skin tones.` |
| `tpl_cafe_snap.png` | `Portrait 1024x1536. A candid snapshot of a woman in her 20s sitting at a small table by a window in a bright minimal cafe, light wood, white walls, a latte on the table, airy faded pastel tones like a lifestyle magazine, natural daylight.` |
| `tpl_film_couple.png` | `Portrait 1024x1536. A young adult couple in their 20s walking side by side and laughing on a quiet tree-lined street at golden hour, 35mm color film snapshot, soft grain, warm highlights, both faces visible in the upper half.` |
| `tpl_photo_booth.png` | `Portrait 1024x1536. Two female friends in their 20s posing together with playful expressions in a self photo booth with a plain light pink backdrop, crisp slightly high-contrast photo booth print look, single frame (not a strip), no text.` |
| `tpl_cherry_blossom.png` | `Portrait 1024x1536. A woman in her 20s under cherry blossom trees, turning slightly toward the camera, park path covered with pink petals, blossoms filling the background, bright soft pastel spring light.` |
| `tpl_christmas_knit.png` | `Portrait 1024x1536. A candid photo of an ordinary Korean woman in her mid-20s at home on a December evening, sitting on a sofa in a cream crew-neck knit sweater (shoulders covered), holding a warm mug with both hands, small genuine smile, looking slightly past the camera, a decorated Christmas tree with warm string lights softly out of focus behind her. Shot by a friend on an iPhone back camera, natural lamp light from one side, slight noise in the shadows, not retouched. Both hands and all ten fingers clearly visible around the mug. Face in the upper middle.` |
| `tpl_window_selfie.png` | `Portrait 1024x1536. A chest-up phone selfie of a Korean woman in her early 20s by a window with sheer white curtains, soft smile, looking into the camera, soft side daylight, airy bright everyday tones, natural skin texture, phone not visible. Face in the upper middle.` |
| `tpl_glow_closeup.png` | `Portrait 1024x1536. A close-up beauty portrait of a Korean woman in her early 20s, one hand lightly touching her cheek, head slightly tilted, plain warm beige backdrop, warm diffused front light with a soft glow on skin highlights, real skin texture, luminous beauty editorial. All five fingers natural.` |
| `tpl_sunset_selfie.png` | `Portrait 1024x1536. A selfie of a Korean woman in her 20s on a riverside walkway at golden hour, hair moving in the breeze, relaxed smile, warm backlight glowing around the hair, soft lens flare, dreamy golden tones, phone not visible.` |
| `tpl_natural_profile.png` | `Portrait 1024x1536. A front-facing head-and-shoulders profile photo of a Korean woman in her 20s, relaxed shoulders, slight closed-mouth smile, clean white studio background, soft even light, honest natural look, realistic skin.` |
| `tpl_black_chic.png` | `Portrait 1024x1536. A chic chest-up portrait of a Korean woman in her 20s on a deep black backdrop, single hard side light, faint rim light on the hair, calm confident expression, high contrast, natural skin tones, plain black top.` |
| `tpl_morning_home.png` | `Portrait 1024x1536. A candid lifestyle photo of a Korean woman in her 20s sitting on a bed with white bedding holding a cup, looking toward the camera, early morning sun through blinds making soft stripes, a few plants, warm gentle grain.` |
| `tpl_couple_four_cut.png` | `Portrait 1024x1536. A four-frame photo booth strip (frames stacked vertically) of the same young adult Korean couple in their 20s: smiling side by side, finger hearts, her leaning on his shoulder laughing, peace signs. Plain light gray backdrop, direct booth flash, both faces fully visible in every frame, no text.` |
| `tpl_couple_night_walk.png` | `Portrait 1024x1536. A young adult Korean couple in their 20s walking hand in hand by a city river at night, both turning toward the camera with a smile, bridge lights and soft bokeh behind (no readable text), warm street lamps, soft film grain, waist-up.` |
| `tpl_friends_four_cut.png` | `Portrait 1024x1536. A four-frame photo booth strip (frames stacked vertically) of the same two Korean women friends in their 20s: peace signs, one winking, cheeks together, hearts above their heads. Soft pink backdrop, direct booth flash, both faces fully visible, no text.` |
| `tpl_friends_picnic.png` | `Portrait 1024x1536. Two Korean women friends in their 20s sitting on a picnic mat on a riverside park lawn, laughing toward the camera, snacks on the mat, city skyline far behind, soft late-afternoon light, bright casual snapshot.` |
| `tpl_summer_beach.png` | `Portrait 1024x1536. A Korean woman in her 20s on a beach smiling, hair moving in the sea breeze, clear turquoise sea, white sand, bright blue sky, bright summer sun, wearing a casual white linen shirt, chest-up, fresh vivid color.` |
| `tpl_autumn_leaves.png` | `Portrait 1024x1536. A Korean woman in her 20s walking on a park lane covered with red and yellow autumn leaves, glancing back toward the camera, warm low sun through the trees, warm film tones, leaves blurred in the foreground, waist-up, beige coat.` |
| `tpl_snow_day.png` | `Portrait 1024x1536. A Korean woman in her 20s on a quiet snowy street catching falling snowflakes with a bright smile, soft overcast winter light, cool clean tones with warm skin, cozy padded coat and knit scarf, chest-up, snowflakes in soft focus.` |
| `tpl_princess_garden.png` | `Portrait 1024x1536. A Korean woman in her 20s standing gracefully in a romantic rose garden with a stone arch, gentle smile, elegant pastel pink ball gown with modest long sleeves, soft dreamy daylight with light haze, storybook pastel color, waist-up.` |
| `tpl_retro_90s.png` | `Portrait 1024x1536. A Korean woman in her 20s in a narrow city alley at dusk with old shop lights (no readable text), looking into the camera, mixed warm tungsten and green fluorescent light, 1990s film photo with strong grain and faded saturated color, slight camera tilt, chest-up.` |

## 3. 홈 맨 위 큰 그림 — `home_hero.png` (가로 1536×1024)

```
Landscape 1536x1024. Bright lifestyle photo: a woman in her 20s taking a selfie with her phone near a window,
soft morning light, warm off-white room, a few blush-rose accents (a mug, a scarf). The phone screen faces away from the viewer.
Leave the left 40% calm and uncluttered (soft wall) so text can sit there. No text, no logos.
```

## 4. 처음 화면(온보딩) 위쪽 — `onboarding_hero.png` (세로 1024×1536)

```
Portrait 1024x1536. Close-up beauty portrait of a woman in her 20s, natural makeup, soft glowing skin with real texture,
looking into the camera with a calm smile. Background fades smoothly into a deep near-black at the bottom 40%
(so white text can sit on it). Gentle blush-rose rim light on one side. No text.
```

## 5. 결제 화면 위쪽 — `paywall_hero.png` (가로 1536×1024)

```
Landscape 1536x1024. Before-and-after feel without a split line: the same woman in her 20s photographed twice side by side,
left slightly dull flat phone photo, right the same shot with natural retouching (even skin tone, brighter eyes, warm color) —
still clearly the same face, no reshaping. Clean warm off-white studio. No text, no arrows, no labels.
```

## 6. 빠른 도구 아이콘 (선택) — `tool_<이름>.png` (1024×1024, 나중에 Claude 가 단색으로 바꿈)

지금은 기본 아이콘을 쓴다. 메이투처럼 우리만의 선 아이콘이 필요하면 한 번에 묶어서:
```
A set of 8 matching line icons on a white background, arranged in a 4x2 grid, 1024x1024 total.
Thin even stroke (2px at 48px size), rounded caps, single color #1C1A1F, no fill, no shading, no text.
Icons: 1) face with soft skin dots (skin retouch) 2) face outline with small inward arrows (face shape)
3) body silhouette with arrows (body) 4) lipstick (makeup) 5) three overlapping circles (filter)
6) slider knobs (adjust) 7) crop corners (edit) 8) a small magic wand without sparkles (AI).
```
