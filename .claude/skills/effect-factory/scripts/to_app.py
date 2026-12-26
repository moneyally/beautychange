"""공장의 룩(looks.py)·안경(glasses_styles.json) → 앱에 들어가는 효과 값 `design/effects/<id>.json`.
그다음 `ssot/face_effects.yaml` 에 한 줄(이름·묶음·무료/PRO)을 넣고 `bc_tool gen`. 앱 코드는 고칠 것이 없다.
  python to_app.py            전부 다시 쓴다"""
import json, math, os, re
import looks as K, parts as P
HERE = os.path.dirname(os.path.abspath(__file__)); OUT = os.path.join(HERE, '../../../../design/effects')
GL = json.load(open(os.path.join(HERE, 'glasses_styles.json')))
def lin(v, a, b):
    for i in range(1, len(a)):
        if v <= a[i]: return b[i-1] + (v - a[i-1]) / (a[i] - a[i-1]) * (b[i] - b[i-1])
    return b[-1]
# 시험대의 얼굴 자리(보기 좋은 자) → 진짜 펼친 얼굴 그림 자리
ux = lambda x: round(lin(x, [0, .24, .32, .5, .68, .76, 1], [0, .277, .35, .5, .65, .723, 1]), 4)
uy = lambda y: round(lin(y, [0, .17, .38, .52, .7, .93, 1], [0, .107, .381, .527, .694, .954, 1]), 4)
def conv(ls):
    """시험대 층 → 앱 층. 피부·눈·색 바탕(base)과 머리카락에 뿌리는 것은 앱에서 따로 다룬다."""
    o, seen = [], set()
    for l in ls:
        if 'scatter' in l:
            if not l['scatter'].get('hair'): o.append({'scatter': l['scatter']})
        elif 'gems' in l: o.append({'gems': l['gems']})
        elif 'draw' in l:
            d = dict(l['draw']); on = l.get('on', d.get('on'))
            if on == 'skin' and isinstance(d.get('fill'), dict) and l.get('blend') == 'multiply':
                x = min(l['x'], 1 - l['x']); k = (x, l['y'], l['size'])
                if k in seen: continue
                seen.add(k); o.append({'tint': dict(col=d['fill']['radial'][0][3:], x=ux(x), y=uy(l['y']), size=l['size'], sy=l.get('sy', 1), alpha=l.get('alpha', 1))})
            else:
                a = {**d, **{k: l[k] for k in ('on', 'x', 'y', 'z', 'rot', 'size', 'sx', 'sy', 'alpha', 'blur', 'blend', 'flap') if k in l}}
                if on == 'skin': a['x'], a['y'] = ux(a['x']), uy(a['y'])
                o.append({'art': a})
    return o
look = lambda n: conv(K.L[n][1])
glasses = lambda n, **k: [{'glasses': {**GL[n], **k}}] if n else [{'glasses': k}]
star = [[(1 if i % 2 == 0 else .56) * math.cos(math.pi / 2 + i * math.pi / 5) * .98, (1 if i % 2 == 0 else .56) * math.sin(math.pi / 2 + i * math.pi / 5)] for i in range(10)]
star = [[round(a, 4), round(b, 4)] for a, b in star]
flower = [[round(math.cos(t) * r, 4), round(math.sin(t) * r, 4)] for i in range(50) for t in [i / 50 * 2 * math.pi] for r in [.84 + .16 * math.cos(5 * (t - math.pi / 2))]]
BEAR = 'M-0.5 0.34 C-0.72 -0.3 -0.3 -0.62 0 -0.62 C0.3 -0.62 0.72 -0.3 0.5 0.34 C0.24 0.2 -0.24 0.2 -0.5 0.34 Z'
BEARI = 'M-0.31 0.14 C-0.44 -0.2 -0.18 -0.4 0 -0.4 C0.18 -0.4 0.44 -0.2 0.31 0.14 C0.15 0.07 -0.15 0.07 -0.31 0.14 Z'
NOSE = 'M-0.46 -0.2 C-0.3 -0.42 0.3 -0.42 0.46 -0.2 C0.5 0.05 0.2 0.36 0 0.4 C-0.2 0.36 -0.5 0.05 -0.46 -0.2 Z'
nose = lambda col, size=.05: [{'art': dict(path=NOSE, fill=col, on='skin', x=.5, y=uy(.482), size=size)}, {'art': dict(path='M-0.2 -0.2 C-0.1 -0.28 0.08 -0.28 0.14 -0.22 C0.06 -0.14 -0.1 -0.12 -0.2 -0.2 Z', fill='#8CFFFFFF', on='skin', x=.5, y=uy(.482), size=size)}]
fine = lambda *a, **k: conv([K.fine(*a, **k)])
CHEEK = [{'line': [50, 117], 'r': .3}]
E = {
  'panda_glitter': look('판다 글리터'), 'cat_glitter': look('고양이 글리터'), 'bunny_glitter': look('토끼 글리터'),
  'panda_glasses': look('판다 글리터') + glasses('반테'),
  'bear': conv(K.gear(BEAR, BEARI, .98, -1.55, .36, .84, line='#FFF1DE', g='#E7A968', icol=('E7A968', 'FFD9AE', 'FFFFFF')) + K.blush('FF9A8A', .35)) + nose('#4A3024') + fine(CHEEK, ['FFE3C8', 'FFFFFF'], 2600),
  'silver_dew': look('은빛 이슬'), 'hologram': look('홀로그램'), 'cotton_candy': look('솜사탕'), 'gold_leaf': look('금박'),
  'aegyo': look('애교살'), 'rose_aegyo': look('장미 애교살'), 'tears': look('눈물 반짝'), 'eye_corner': look('눈꼬리 반짝'), 'eyehole': look('아이홀'),
  'cheekbone': look('광대'), 'mermaid': look('인어'), 'lip_glitter': look('입술 반짝'),
  'cubic_line': look('큐빅 라인'), 'pearl_tears': look('진주 눈물'), 'gem_stars': look('보석 별자리'), 'heart_cheeks': look('하트 볼'),
  'star_freckles': look('별 주근깨'), 'blossom_cheeks': look('벚꽃 볼'), 'forehead_gem': look('이마 보석'),
  'angel_ring': look('천사 링'), 'butterflies': look('나비'), 'snow_night': look('눈 오는 밤'),
  'heart_rain': conv(K.blush('FF8FA6', .35)) + conv([K.S(air=True, per=5.5, size=.13, shape='heart', upright=True, cols=['FF7FA8', 'FFA9C6', 'FFD0DF'], low=.95, shine=1, body=.95, glint=.35, vary=1.4, cross=0, halo=0, seed=4), K.S(air=True, per=12, size=.022, shape='dot', cols=['FFE3EC', 'FFFFFF'], low=1, shine=1, body=.8, glint=0, seed=9)]),
  'browline': glasses('반테'), 'browline_sun': glasses('반테 선글라스'), 'geek': glasses('긱시크 뿔테'), 'silver_rim': glasses('은테'), 'tortoise': glasses('호피 뿔테'),
  'aviator': glasses('보잉'), 'oval_sun': glasses('작은 타원'), 'heart_sun': glasses('하트'), 'pink_rimless': glasses('분홍 무테'), 'violet_rimless': glasses('보라 무테'),
  'cubic_cat': glasses('큐빅 캣아이'), 'yellow_tint': glasses('노랑 틴트'),
  'star_sun': glasses(None, pts=star, w=1.1, h=1.06, gap=1.3, rim=.0135, metal='#f0c78e', tint='#6a4bd8', tint2='#ff9fd0', tintA=.8, fade=.2, shine=.45, z=.3, y=-.02),
  'flower_sun': glasses(None, kind='acetate', pts=flower, w=.92, h=.92, gap=1.32, thick=.05, browUp=0, depth=.03, body='#fff3f6', bodyEnv=.7, tint='#ff7fa8', tint2='#ffc9da', tintA=.72, fade=.25, shine=.42, z=.3, y=-.03, armH=.042),
}
def smooth(d):
    """각진 선 → 둥근 선 (사진에서 따온 모양의 자잘한 각을 편다)."""
    v = [tuple(map(float, q)) for q in re.findall(r'(-?[\d.]+) (-?[\d.]+)', d)]
    n = len(v); mid = lambda a, b: ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2); f = lambda t: '%g %g' % (round(t[0], 4), round(t[1], 4))
    return 'M' + f(mid(v[-1], v[0])) + ''.join(' Q' + f(v[i]) + ' ' + f(mid(v[i], v[(i + 1) % n])) for i in range(n)) + ' Z'
def tune(k, layers):
    """앱 얼굴에서 눈으로 보고 고친 것: 동물 코는 코끝 바로 위로 내리고 둥글게."""
    dy = {'panda_glitter': .0249, 'panda_glasses': .0249, 'bear': .0276}.get(k, 0)
    for l in layers:
        a = l.get('art')
        if dy and a and a.get('on') == 'skin':
            a['y'] = round(a['y'] + dy, 4)
            if ' L' in a['path']: a['path'] = smooth(a['path'])
    return layers
# 효과가 같이 켜는 피부 매끈 (매끈, 결): 얼굴에 바르는 것은 45, 안경만이면 30. 사람이 매끈을 직접 정하면 그 값이 이긴다.
def skin(layers):
    only = all('glasses' in l for l in layers)
    return {'smooth': 30 if only else 45, 'texture': 45}
DARK = {'aviator', 'browline_sun', 'flower_sun', 'heart_sun', 'oval_sun', 'star_sun'}  # 렌즈가 어두워 눈이 안 보인다
eyes = lambda k: {} if k in DARK else {'eyes': 35}
if __name__ == '__main__':
    os.makedirs(OUT, exist_ok=True)
    for f in os.listdir(OUT):
        if f.endswith('.json') and f[:-5] not in E: print('남는 파일', f)
    for k, v in E.items(): open(f'{OUT}/{k}.json', 'w').write(json.dumps({'skin': skin(v), **eyes(k), 'layers': tune(k, v)}, ensure_ascii=False, separators=(',', ':')) + '\n')
    print(len(E), '개')
