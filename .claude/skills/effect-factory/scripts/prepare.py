"""견본 얼굴(가상 인물)에서 점 478개와 부위 가르기를 뽑아 둔다."""
import json, os, sys
import mediapipe as mp, numpy as np
from PIL import Image
from mediapipe.tasks.python import vision, BaseOptions
FX, SRC, *N = sys.argv[1:]; os.makedirs(f'{FX}/d', exist_ok=True)
V, VT, F = [], [], []
for l in open(f'{FX}/canon.obj'):
    p = l.split()
    if not p: continue
    if p[0] == 'v': V.append([float(x) for x in p[1:4]])
    if p[0] == 'vt': VT.append([float(x) for x in p[1:3]])
    if p[0] == 'f': F.append([[int(a) for a in q.split('/')[:2]] for q in p[1:4]])
uv = [[0, 0]] * len(V)
for f in F:
    for v, t in f: uv[v - 1] = [VT[t - 1][0], 1 - VT[t - 1][1]]
json.dump({'v': V, 'uv': uv, 'f': [[q[0] - 1 for q in f] for f in F]}, open(f'{FX}/canon.json', 'w'))
fl = vision.FaceLandmarker.create_from_options(vision.FaceLandmarkerOptions(base_options=BaseOptions(model_asset_path=f'{FX}/face_landmarker.task'), min_face_detection_confidence=.3))
sg = vision.ImageSegmenter.create_from_options(vision.ImageSegmenterOptions(base_options=BaseOptions(model_asset_path=f'{FX}/seg.tflite'), output_confidence_masks=True, output_category_mask=False))
def save(a, size, path):
    z = Image.new('RGBA', size, (255, 255, 255, 0)); z.putalpha(Image.fromarray((np.clip(a, 0, 1) * 255).astype('uint8')).resize(size)); z.save(path)
for n in N:
    im = Image.open(f'{SRC}/{n}.webp').convert('RGB'); m = mp.Image(image_format=mp.ImageFormat.SRGB, data=np.array(im)); r = fl.detect(m)
    if not r.face_landmarks: print('얼굴 못 찾음', n); continue
    im.save(f'{FX}/d/{n}.png'); ms = [np.squeeze(np.array(x.numpy_view())) for x in sg.segment(m).confidence_masks]
    for k, a in zip(('bg', 'hair', 'body', 'face', 'clothes'), ms): save(a, im.size, f'{FX}/d/{n}_{k}.png')
    save(1 - ms[0], im.size, f'{FX}/d/{n}_person.png')
    json.dump({'pts': [[q.x, q.y, q.z] for q in r.face_landmarks[0]]}, open(f'{FX}/d/{n}.json', 'w')); print('준비', n)
os._exit(0)
