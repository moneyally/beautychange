#!/usr/bin/env python3
"""사진 저장본(<이름>.png)과 동영상 셰이더 그림(<이름>_gl.png)을 견준다. 쓰는 법은 apps/mobile/test_shots/video_look_test.dart."""
import glob, os, sys
import numpy as np
from PIL import Image, ImageFilter

d = sys.argv[1]
moving = set(open(f"{d}/moving.txt").read().split())
soft = lambda x: np.asarray(x.filter(ImageFilter.GaussianBlur(2)), float)
rows = []
for j in glob.glob(f"{d}/*.json"):
    n = os.path.basename(j)[:-5]
    a, b = (Image.open(f"{d}/{n}{s}.png").convert("RGB") for s in ("", "_gl"))
    rows.append((np.abs(soft(a.resize(b.size)) - soft(b)).mean(), n))
rows.sort(reverse=True)
still = [r for r in rows if r[1] not in moving]
print(f"{len(rows)}개, 평균 차이 {np.mean([r[0] for r in still]):.2f} / 255 (움직이는 반짝이 {len(moving)}개 빼고)")
for v, n in rows[:8]:
    print(f"  {n} {v:.2f}" + ("  (반짝이)" if n in moving else ""))
# 종이 테두리가 있는 묶음은 바깥 크기를 짝수로 맞추며 1px 줄어 조금 더 차이 난다.
if any(v > (3.5 if n == "camera_instant" else 1.0) for v, n in still):
    sys.exit("너무 다른 것이 있다")
