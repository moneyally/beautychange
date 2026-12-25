"""구운 PNG → 여백을 잘라 WebP 로 앱에 넣고, 목록에 넣을 크기를 찍는다: python3 pack.py <PNG 폴더> <assets/stickers>"""
import json, os, sys
from PIL import Image
src, out = sys.argv[1:3]
here = os.path.dirname(os.path.abspath(__file__))
for f in ('fluent.json', 'doodles.json'):
    for k in json.load(open(os.path.join(here, f))):
        if k == '_':
            continue
        im = Image.open(os.path.join(src, k + '.png')).convert('RGBA')
        box = im.getchannel('A').point(lambda v: 255 if v > 6 else 0).getbbox()
        im = im.crop((max(0, box[0] - 4), max(0, box[1] - 4), min(im.width, box[2] + 4), min(im.height, box[3] + 4)))
        im.save(os.path.join(out, k + '.webp'), quality=86, method=6)
        print(k, im.width, im.height)
