#!/usr/bin/env python3
"""앱 아이콘 만들기 — 원본은 이 파일의 도형 값 (design/brand/README.md).

오너가 고른 GPT 그림(손거울 + 렌즈, 2026-12-21)을 같은 생김새로 깔끔한 도형으로 다시 그렸다
(AI 그림의 울퉁불퉁한 가장자리·받침대 홈·배경 얼룩을 없앰). 4배로 그린 뒤 줄여서 가장자리를 매끈하게.

    python3 design/brand/make_icons.py        # 저장소 맨 위에서

만드는 것:
  design/brand/icon_master_1024.png, icon_store_512.png, icon_original_reference.png(받은 그대로, 참고용)
  iOS  apps/mobile/ios/Runner/Assets.xcassets/AppIcon.appiconset/*.png (Contents.json 의 크기대로)
  Android  mipmap-*/ic_launcher.png(옛 방식), ic_launcher_foreground.png·ic_launcher_monochrome.png(적응형),
           mipmap-anydpi-v26/ic_launcher.xml, values/ic_launcher_background.xml
  앱 켤 때 첫 화면  iOS LaunchImage@*.png, Android drawable-*/launch_mark.png (바탕색은 bc_tool 이 토큰에서 만든다)
"""
import argparse
import json
import math
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[2]
APP = ROOT / "apps" / "mobile"

# 색 (ssot/design_tokens.json light.accent 블러시 로즈, light.canvas 따뜻한 흰색)
ROSE = (0xD6, 0x3A, 0x62)
WHITE = (255, 255, 255)
CANVAS = (0xFF, 0xF8, 0xF5)

# 지금 앱에 들어가는 안. "a" = 손거울+렌즈(로즈 바탕), "b" = 셔터+물결(흰 바탕).
DESIGN = "a"
COLORS = {"a": (ROSE, WHITE), "b": (CANVAS, ROSE)}  # (배경, 도형)
BG, FG = COLORS[DESIGN]

# 도형 — 아이콘 한 변 1024 기준 좌표.
RING_C = (512, 462)      # 거울(렌즈) 고리 가운데
RING_OUT = 236           # 고리 바깥 반지름
RING_IN = 177            # 고리 안 반지름 (두께 59)
SHINE_C, SHINE_R = (446, 405), 56   # 큰 빛 반사
DOT_C, DOT_R = (514, 482), 19       # 작은 빛 반사
NECK = (444, 676, 580, 716)          # 고리와 받침을 잇는 목 (x0, y0, x1, y1)
BASE = (303, 709, 721, 805)          # 받침 (둥근 막대)

LAUNCH_DP = 88  # 켤 때 가운데 아이콘 한 변 (dp·pt)
SS = 4  # 4배로 그린 뒤 줄인다


def _symbol(draw: ImageDraw.ImageDraw, k: float, ox: float, oy: float, color) -> None:
    """아이콘 좌표 u → 픽셀 (ox + u*k, oy + u*k)."""
    def p(x, y):
        return ox + x * k, oy + y * k

    def circle(c, r, fill):
        x, y = p(*c)
        draw.ellipse([x - r * k, y - r * k, x + r * k, y + r * k], fill=fill)

    circle(RING_C, RING_OUT, color)
    x0, y0 = p(NECK[0], NECK[1])
    x1, y1 = p(NECK[2], NECK[3])
    draw.rectangle([x0, y0, x1, y1], fill=color)
    bx0, by0 = p(BASE[0], BASE[1])
    bx1, by1 = p(BASE[2], BASE[3])
    draw.rounded_rectangle([bx0, by0, bx1, by1], radius=(by1 - by0) / 2, fill=color)


# ── B 안: 셔터 + 물결 꼬리 (1024 기준) ──
B_C, B_R = (470, 506), 268   # 셔터 원 가운데·반지름
B_HOLE = 100                  # 가운데 육각 구멍 안지름의 반
B_GAP = 22                    # 날개 사이 틈
B_ROUND = 5                   # 모서리 둥글기


def _bez(p0, p1, p2, p3, n=40):
    out = []
    for i in range(n + 1):
        t = i / n
        a, b, c, e = (1 - t) ** 3, 3 * (1 - t) ** 2 * t, 3 * (1 - t) * t * t, t ** 3
        out.append((a * p0[0] + b * p1[0] + c * p2[0] + e * p3[0], a * p0[1] + b * p1[1] + c * p2[1] + e * p3[1]))
    return out


def _mask_b(big: int, k: float, ox: float, oy: float) -> Image.Image:
    """셔터 모양 (흰 = 도형). 원 + 꼬리를 칠하고 육각 구멍·여섯 틈을 판 뒤 모서리를 둥글게."""
    m = Image.new("L", (big, big), 0)
    d = ImageDraw.Draw(m)
    cx, cy, R, rk, g = ox + B_C[0] * k, oy + B_C[1] * k, B_R * k, B_HOLE * k, B_GAP * k

    def on(deg):
        t = math.radians(deg)
        return cx + R * math.cos(t), cy + R * math.sin(t)

    def rel(x, y):
        return cx + R * x, cy + R * y

    d.ellipse([cx - R, cy - R, cx + R, cy + R], fill=255)
    tip = rel(1.38, 0.26)
    tail = _bez(on(8), rel(1.04, 0.42), rel(1.22, 0.44), tip) + _bez(tip, rel(1.26, 0.62), rel(1.02, 0.80), on(42))
    d.polygon(tail + [(cx, cy)], fill=255)
    c30 = math.cos(math.radians(30))
    d.polygon([
        (cx + rk / c30 * math.cos(math.radians(i * 60 + 60)), cy + rk / c30 * math.sin(math.radians(i * 60 + 60)))
        for i in range(6)
    ], fill=0)
    for i in range(6):
        phi = math.radians(i * 60 + 30)
        # 틈의 안쪽 가장자리가 구멍 변의 연장선이 되게 반 폭만큼 안으로 (날개 끝 턱 없음).
        tx, ty = cx + (rk - g / 2) * math.cos(phi), cy + (rk - g / 2) * math.sin(phi)
        dx, dy = -math.sin(phi), math.cos(phi)
        t0 = rk * math.tan(math.radians(30)) - g * 0.6
        d.line([(tx + dx * t0, ty + dy * t0), (tx + dx * R * 2.2, ty + dy * R * 2.2)], fill=0, width=round(g))
    return m.filter(ImageFilter.GaussianBlur(B_ROUND * k)).point(lambda v: 255 if v > 127 else 0)


def full_icon(size: int) -> Image.Image:
    """정사각 아이콘 (배경 꽉 참, 투명 없음 — 스토어가 모서리를 둥글게 깎는다)."""
    big = size * SS
    im = Image.new("RGB", (big, big), BG)
    d = ImageDraw.Draw(im)
    k = big / 1024
    if DESIGN == "b":
        im.paste(FG, (0, 0), _mask_b(big, k, 0, 0))
        return im.resize((size, size), Image.LANCZOS)
    _symbol(d, k, 0, 0, FG)
    # 고리 안쪽을 배경색으로 비우고 빛 반사 두 개.
    cx, cy = RING_C[0] * k, RING_C[1] * k
    d.ellipse([cx - RING_IN * k, cy - RING_IN * k, cx + RING_IN * k, cy + RING_IN * k], fill=BG)
    for (x, y), r in ((SHINE_C, SHINE_R), (DOT_C, DOT_R)):
        d.ellipse([(x - r) * k, (y - r) * k, (x + r) * k, (y + r) * k], fill=FG)
    return im.resize((size, size), Image.LANCZOS)


def foreground(size: int, color=FG) -> Image.Image:
    """안드로이드 적응형 앞 그림: 108dp 캔버스 중 보이는 가운데 72dp 에 아이콘 한 장을 맞춘다
    (가장 먼 점이 안전 원 33dp 안 — 약 24dp)."""
    big = size * SS
    im = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    view = big * 72 / 108
    k = view / 1024
    off = (big - view) / 2
    if DESIGN == "b":
        im.paste(color + (255,), (0, 0), _mask_b(big, k, off, off))
        return im.resize((size, size), Image.LANCZOS)
    _symbol(d, k, off, off, color + (255,))
    cx, cy = off + RING_C[0] * k, off + RING_C[1] * k
    d.ellipse([cx - RING_IN * k, cy - RING_IN * k, cx + RING_IN * k, cy + RING_IN * k], fill=(0, 0, 0, 0))
    for (x, y), r in ((SHINE_C, SHINE_R), (DOT_C, DOT_R)):
        d.ellipse([off + (x - r) * k, off + (y - r) * k, off + (x + r) * k, off + (y + r) * k], fill=color + (255,))
    return im.resize((size, size), Image.LANCZOS)


def launch_mark(size: int) -> Image.Image:
    """켤 때 가운데 놓는 아이콘 (모서리 둥글게, 바탕 투명). 홈 왼쪽 위 아이콘과 같은 생김새."""
    big = size * SS
    mask = Image.new("L", (big, big), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, big - 1, big - 1], radius=big * 0.225, fill=255)
    im = full_icon(size).convert("RGBA")
    im.putalpha(mask.resize((size, size), Image.LANCZOS))
    return im


def main() -> None:
    global DESIGN, BG, FG
    ap = argparse.ArgumentParser()
    ap.add_argument("--preview", action="store_true", help="두 안 미리보기만 (앱 파일은 안 바꿈)")
    args = ap.parse_args()
    brand = ROOT / "design" / "brand"
    if args.preview:
        chosen = DESIGN
        for name in COLORS:
            DESIGN = name
            BG, FG = COLORS[name]
            full_icon(1024).save(brand / f"icon_{name}_preview_1024.png")
        DESIGN = chosen
        BG, FG = COLORS[chosen]
        print("미리보기 만듦")
        return
    full_icon(1024).save(brand / "icon_master_1024.png")
    full_icon(512).save(brand / "icon_store_512.png")

    iconset = APP / "ios" / "Runner" / "Assets.xcassets" / "AppIcon.appiconset"
    for img in json.loads((iconset / "Contents.json").read_text())["images"]:
        if "filename" not in img:
            continue
        pt = float(img["size"].split("x")[0])
        px = round(pt * int(img["scale"].rstrip("x")))
        full_icon(px).save(iconset / img["filename"])

    res = APP / "android" / "app" / "src" / "main" / "res"
    for dpi, scale in {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}.items():
        d = res / f"mipmap-{dpi}"
        d.mkdir(exist_ok=True)
        full_icon(round(48 * scale)).save(d / "ic_launcher.png")
        foreground(round(108 * scale)).save(d / "ic_launcher_foreground.png")
        foreground(round(108 * scale)).save(d / "ic_launcher_monochrome.png")  # 테마 아이콘은 모양(알파)만 쓴다
    for dpi, scale in {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}.items():
        d = res / f"drawable-{dpi}"
        d.mkdir(exist_ok=True)
        launch_mark(round(LAUNCH_DP * scale)).save(d / "launch_mark.png")
    launch = APP / "ios" / "Runner" / "Assets.xcassets" / "LaunchImage.imageset"
    for scale, name in ((1, "LaunchImage.png"), (2, "LaunchImage@2x.png"), (3, "LaunchImage@3x.png")):
        launch_mark(LAUNCH_DP * scale).save(launch / name)
    any_dpi = res / "mipmap-anydpi-v26"
    any_dpi.mkdir(exist_ok=True)
    (any_dpi / "ic_launcher.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        "<!-- design/brand/make_icons.py 가 만든다. 직접 고치지 않는다. -->\n"
        '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
        '    <background android:drawable="@color/ic_launcher_background"/>\n'
        '    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>\n'
        '    <monochrome android:drawable="@mipmap/ic_launcher_monochrome"/>\n'
        "</adaptive-icon>\n"
    )
    (res / "values" / "ic_launcher_background.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        "<!-- design/brand/make_icons.py 가 만든다. 직접 고치지 않는다. -->\n"
        "<resources>\n"
        f'    <color name="ic_launcher_background">#{BG[0]:02X}{BG[1]:02X}{BG[2]:02X}</color>\n'
        "</resources>\n"
    )
    print("아이콘 만듦")


if __name__ == "__main__":
    main()
