#!/usr/bin/env python3
"""구운 영상이 계산한 그림과 같은지 견준다.  check.py <결과 폴더> <원본 clip.mp4>   (ffmpeg, numpy)

video_probe_test.dart 가 부탁한 일을 여기서 따로 계산한다 — 자르기·거울·색표·겹침·종이 자리·시각이 하나라도 어긋나면 걸린다.
"""
import json, subprocess, sys
import numpy as np

out, clip = sys.argv[1], sys.argv[2]


def probe(path):
    j = json.loads(subprocess.check_output(
        ["ffprobe", "-v", "error", "-show_streams", "-show_format", "-of", "json", path]))
    v = next(s for s in j["streams"] if s["codec_type"] == "video")
    return v, any(s["codec_type"] == "audio" for s in j["streams"]), float(j["format"]["duration"])


def frame(path, at):
    raw = subprocess.check_output(
        ["ffmpeg", "-v", "error", "-ss", f"{at}", "-i", path, "-frames:v", "1", "-f", "image2pipe",
         "-c:v", "ppm", "-pix_fmt", "rgb24", "-"])
    head, rest = raw.split(b"\n255\n", 1)
    w, h = map(int, head.split()[1:3])
    return np.frombuffer(rest, np.uint8).reshape(h, w, 3).astype(float)


bad = []


def same(name, a, b, limit):
    if a.shape != b.shape:
        bad.append(f"{name}: 크기 {a.shape} ≠ {b.shape}")
        return
    # 다시 묶으며 생기는 잔 차이는 뭉개고 견준다.
    k = 8
    h, w = a.shape[0] // k * k, a.shape[1] // k * k
    box = lambda x: x[:h, :w].reshape(h // k, k, w // k, k, 3).mean((1, 3))
    d = np.abs(box(a) - box(b))
    print(f"{name}: 평균 차이 {d.mean():.2f}, 가장 큰 칸 {d.max():.1f}")
    if d.mean() > limit:
        bad.append(f"{name}: 평균 차이 {d.mean():.2f} > {limit}")


src = frame(clip, 1.0)
v, audio, dur = probe(f"{out}/plain.mp4")
print("plain", v["codec_name"], v["width"], v["height"], "소리", audio, f"{dur:.2f}초", v.get("nb_frames"))
if v["codec_name"] != "h264" or not audio or abs(dur - 2) > 0.25:
    bad.append("plain: 코덱·소리·길이")
same("그대로 굽기", frame(f"{out}/plain.mp4", 1.0), src, 3.0)

v, audio, dur = probe(f"{out}/look.mp4")
print("look", v["width"], v["height"], "소리", audio, f"{dur:.2f}초")
if audio:
    bad.append("look: 소리를 빼 달라고 했는데 들어 있다")
got = frame(f"{out}/look.mp4", 1.0)
# 가운데 3:4 → 거울 → 빨강·파랑 바꾸는 색표 → 전체 밝기 0.8 → 종이(400×560) 안 (20,20) 자리에.
photo = src[80:560][:, ::-1][:, :, ::-1] * 0.8
want = np.full((560, 400, 3), 255.0)
want[20:500, 20:380] = photo
# 도장: 종이 전체 기준 (300,440) 60×40 초록.
want[440:480, 300:360] = (0, 255, 0)
# 움직이는 겹: 1초에 사진 너비 0.5 만큼 가는 흰 네모 (사진 기준 위에서 0.1, 크기 0.1). 1초 때 왼쪽 끝 = 0.5.
h, w = 480, 360
want[20 + int(h * 0.1):20 + int(h * 0.2), 20 + int(w * 0.5):20 + int(w * 0.6)] = 255
same("색표·거울·자르기·종이·도장·움직임", got, want, 5.0)

v, audio, dur = probe(f"{out}/cut.mp4")
print("cut", v["width"], v["height"], "소리", audio, f"{dur:.2f}초", v.get("nb_frames"))
if not audio or abs(dur - 1) > 0.15:
    bad.append("cut: 길이·소리")
same("자르기 (0.5초부터)", frame(f"{out}/cut.mp4", 0.5), src, 4.0)

v, audio, dur = probe(f"{out}/fast.mp4")
print("fast", v["width"], v["height"], "소리", audio, f"{dur:.2f}초", v.get("nb_frames"))
if not audio or abs(dur - 0.5) > 0.12:
    bad.append("fast: 길이·소리")
if int(v.get("nb_frames") or 0) > 18:
    bad.append("fast: 1초에 30장을 넘는다")
same("두 배 빠르게 (0.5초부터)", frame(f"{out}/fast.mp4", 0.25), src, 6.0)

v, audio, dur = probe(f"{out}/loop.mp4")
print("loop", v["width"], v["height"], "소리", audio, f"{dur:.2f}초", v.get("nb_frames"))
if audio or abs(dur - 0.8) > 0.11 or int(v.get("nb_frames") or 0) != 8:
    bad.append("loop: 길이·장수·소리")
# -ss 는 그 시각 뒤 첫 장이라 반 칸 앞을 부른다.
for i, k in enumerate((0, 1, 2, 3, 4, 3, 2, 1)):
    want = np.full((352, 208, 3), (60 + k * 30 - 16) * 255 / 219)
    want[96:160, k * 32:k * 32 + 48] = (255, 0, 0)
    same(f"왔다갔다 {i}번째 = 장면 {k}", frame(f"{out}/loop.mp4", max(0, i / 10 - 0.05)), want, 6.0)

if bad:
    print("실패:\n - " + "\n - ".join(bad))
    sys.exit(1)
print("모두 맞음")
