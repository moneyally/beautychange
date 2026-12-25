import json, sys
from PIL import Image, ImageDraw, ImageFont
out, font = sys.argv[1:]; N = json.load(open(f'{out}/names.json')); f = ImageFont.truetype(font, 25); w, h, c = 400, 448, 6
o = Image.new('RGB', (c * (w + 8), ((len(N) + c - 1) // c) * (h + 42)), 'white'); d = ImageDraw.Draw(o)
for i, n in enumerate(N):
    im = Image.open(f'{out}/{n["id"]}.png').convert('RGB'); im = (im.crop(n['crop']) if n['crop'] else im).resize((w, h), Image.LANCZOS); x, y = (i % c) * (w + 8), (i // c) * (h + 42); o.paste(im, (x, y)); d.text((x + 4, y + h + 6), n['name'], font=f, fill='#111114')
o.save(f'{out}/sheet.png')
