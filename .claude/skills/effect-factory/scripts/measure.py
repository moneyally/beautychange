"""반짝이 알갱이를 잰다: 눈 사이 길이²(=250칸²) 안에 몇 개, 지름, 얼마나 밝은지. 참고 사진과 내 그림을 같은 자로 재서 맞춘다."""
import sys, numpy as np
from PIL import Image
from scipy import ndimage as nd
path, box, E = sys.argv[1], [int(v) for v in sys.argv[2].split(',')], float(sys.argv[3])
im = np.asarray(Image.open(path).convert('RGB')) / 255.; x, y, w, h = box; a = im[y:y + h, x:x + w]; a = np.stack([nd.zoom(a[..., c], 250 / E, order=1) for c in range(3)], -1)
L = a @ [.299, .587, .114]; d = L - nd.median_filter(L, 31); A = L.size / 250 ** 2; print(f'바탕 밝기 {np.median(L):.2f}')
for t in (.06, .15, .3):
    lab, n = nd.label(d > t); g = nd.sum(np.ones_like(L), lab, range(1, n + 1)) if n else np.array([]); g = g[g >= 3]; q = np.percentile(2 * np.sqrt(g / np.pi), [25, 50, 75, 95]).round(1) if len(g) else [0]
    print(f'둘레보다 {t} 밝은 알갱이: {len(g) / A:.0f}개, 지름 {list(map(float, q))}, 넓이 {(d > t).mean() * 100:.1f}%')
