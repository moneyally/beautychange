# list.json 의 사진을 긴 변 448 로 줄여 img/ 에
import concurrent.futures
import io
import json
import os
import urllib.request

from PIL import Image

os.makedirs('img', exist_ok=True)
photos = json.load(open('list.json'))


def fetch(i):
    path = f'img/{i:05d}.jpg'
    if os.path.exists(path):
        return True
    try:
        ask = urllib.request.Request(photos[i][0], headers={'User-Agent': 'image-fetch/1.0'})
        im = Image.open(io.BytesIO(urllib.request.urlopen(ask, timeout=20).read())).convert('RGB')
        im.thumbnail((448, 448), Image.BICUBIC)
        im.save(path, quality=88)
        return True
    except Exception:
        return False


with concurrent.futures.ThreadPoolExecutor(24) as pool:
    done = list(pool.map(fetch, range(len(photos))))
print(f'받음 {sum(done)} / {len(done)}')
