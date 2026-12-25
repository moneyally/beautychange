"""효과 공장. 값 묶음(packs/*.json) → 레시피 → 견본 얼굴에 그림 → 한 장 모음.

  python factory.py setup                     처음 한 번 (작업 폴더에 도구·견본 얼굴 자료)
  python factory.py make packs/glitter.json   한 꾸러미 찍어내기 → $FX_DIR/out/<꾸러미>/ 와 sheet.png
  python factory.py measure 사진.png x,y,w,h 눈사이픽셀   알갱이 개수·크기·밝기 재기 (참고 사진과 숫자로 맞출 때)
작업 폴더는 FX_DIR (기본 /tmp/fx_factory). 저장소에는 결과 그림을 넣지 않는다.
"""
import json, os, subprocess, sys, shutil, glob
from concurrent.futures import ThreadPoolExecutor
HERE = os.path.dirname(os.path.abspath(__file__)); REPO = os.path.abspath(os.path.join(HERE, '../../../..'))
APP = os.path.join(REPO, 'apps/mobile'); FX = os.environ.get('FX_DIR', '/tmp/fx_factory'); PY = os.path.join(FX, 'v/bin/python')
FACES = ['glow_closeup', 'studio_profile', 'snow_day', 'cafe_snap', 'spring_film', 'flash_night_selfie', 'vintage_cafe_selfie']


def crop(face, wide):
    """얼굴이 크게 보이게 자를 자리 (귀·링이 있으면 머리 위까지)."""
    p = json.load(open(f'{FX}/d/{face}.json'))['pts']; xs = [q[0] * 1152 for q in p]; ys = [q[1] * 1728 for q in p]
    h = max(ys) - min(ys); cx = (max(xs) + min(xs)) / 2; cy = (max(ys) + min(ys)) / 2; H = h * (2.1 if wide else 1.4); W = H * .86; k = min(1, 1152 / W); W *= k; H *= k
    x = min(max(0, cx - W / 2), 1152 - W); y = min(max(0, cy - H * (.64 if wide else .55)), 1728 - H); return [int(x), int(y), int(x + W), int(y + H)]
sys.path.insert(0, HERE)


def setup():
    os.makedirs(FX, exist_ok=True)
    if not os.path.exists(PY):
        subprocess.run([sys.executable, '-m', 'venv', os.path.join(FX, 'v')], check=True)
        subprocess.run([PY, '-m', 'pip', '-q', 'install', 'mediapipe', 'pillow', 'numpy', 'scipy'], check=True)
    base = 'https://storage.googleapis.com/mediapipe-models/'
    for u, n in ((base + 'face_landmarker/face_landmarker/float16/1/face_landmarker.task', 'face_landmarker.task'),
                 (base + 'image_segmenter/selfie_multiclass_256x256/float32/latest/selfie_multiclass_256x256.tflite', 'seg.tflite'),
                 ('https://raw.githubusercontent.com/google-ai-edge/mediapipe/master/mediapipe/modules/face_geometry/data/canonical_face_model.obj', 'canon.obj')):
        if not os.path.exists(os.path.join(FX, n)): subprocess.run(['curl', '-fsS', '-o', os.path.join(FX, n), u], check=True)
    if not os.path.exists(os.path.join(FX, 'node_modules/three')): subprocess.run(['npm', 'i', '--silent', '--prefix', FX, 'three'], check=True)
    subprocess.run([PY, os.path.join(HERE, 'prepare.py'), FX, os.path.join(APP, 'assets/ai_covers'), *FACES], check=True)


def make(path):
    pack = json.load(open(path if os.path.exists(path) else os.path.join(HERE, '..', path))); name = pack['name']; out = os.path.join(FX, 'out', name)
    shutil.rmtree(out, ignore_errors=True); rd = os.path.join(FX, 'recipes', name); shutil.rmtree(rd, ignore_errors=True); os.makedirs(rd); os.makedirs(out)
    es = pack['effects']; jobs = 2
    for i, e in enumerate(es): json.dump({'name': e['name'], 'photo': e['face'], 'frames': [.4], 'layers': e['layers']}, open(f'{rd}/{i:03d}.json', 'w'), ensure_ascii=False)
    env = {**os.environ, 'W': '1152', 'FX_DIR': FX, 'RECIPES': rd, 'OUT': out, 'OF': str(jobs)}
    def run(p): return subprocess.run(['flutter', 'test', '--no-pub', 'test_shots/fx_lab/fx_lab_test.dart'], cwd=APP, env={**env, 'PART': str(p)}, capture_output=True, text=True)
    for r in ThreadPoolExecutor(jobs).map(run, range(jobs)):
        bad = [l for l in r.stdout.splitlines() if '오류' in l or '모르는' in l or 'EXCEPTION' in l or 'Exception' in l]
        if bad or r.returncode: print('\n'.join(bad[:12]) or r.stdout[-1500:])
    three = [(i, e) for i, e in enumerate(es) if e.get('glasses')]
    if three:
        styles = json.load(open(os.path.join(HERE, 'glasses_styles.json')))
        spec = [dict(id=f'{i:03d}', face=e['face'], opt={**styles.get(e['glasses'], {}), **e.get('glassesOpt', {})} if isinstance(e['glasses'], str) else e['glasses']) for i, e in three]
        json.dump(spec, open(f'{rd}/glasses.txt', 'w'))
        subprocess.run([PY, os.path.join(HERE, 'jobs3d.py'), FX, out, f'{rd}/glasses.txt'], check=True)
        r = subprocess.run(['node', os.path.join(HERE, 'shot.js'), FX, os.path.join(FX, 'jobs.json')], capture_output=True, text=True); print('\n'.join(l for l in r.stdout.splitlines() if '오류' in l))
    json.dump([dict(id=f'{i:03d}', name=e['name'], crop=crop(e['face'], e.get('wide'))) for i, e in enumerate(es)], open(f'{out}/names.json', 'w'))
    subprocess.run([PY, os.path.join(HERE, 'sheet.py'), out, os.path.join(APP, 'assets/fonts/Pretendard-Bold.otf')], check=True)
    print(f'{len(es)}개 → {out}/sheet.png')


if __name__ == '__main__':
    c = sys.argv[1] if len(sys.argv) > 1 else ''
    if c == 'setup': setup()
    elif c == 'make': make(sys.argv[2])
    elif c == 'measure': subprocess.run([PY, os.path.join(HERE, 'measure.py'), *sys.argv[2:]], check=True)
    else: print(__doc__)
