"""기준 얼굴(canon.json) → 앱의 lib/features/camera/fx/mesh_data.dart. 한 번 만들어 두면 다시 돌릴 일이 거의 없다.
쓰는 법: python mesh_data.py /tmp/fx_factory/canon.json apps/mobile/lib/features/camera/fx/mesh_data.dart"""
import json, sys
src, out = sys.argv[1:]
k = json.load(open(src)); v = k['v']; mid = lambda a, b: [(v[a][i] + v[b][i]) / 2 for i in range(3)]
L, R = mid(33, 133), mid(362, 263); e = R[0] - L[0]; assert e > 0
c = [x for p in v for x in (p[0] / e, -(p[1] - L[1]) / e, (p[2] - L[2]) / e)]; n = len(v)
mate = [min(range(n), key=lambda j: (c[j*3] + c[i*3])**2 + (c[j*3+1] - c[i*3+1])**2 + (c[j*3+2] - c[i*3+2])**2) for i in range(n)]
assert all(mate[mate[i]] == i for i in range(n))
mate += [473, 476, 475, 474, 477, 468, 471, 470, 469, 472]  # 눈동자
fmt = lambda a: ','.join(('%.4f' % x).rstrip('0').rstrip('.') if isinstance(x, float) else str(x) for x in a)
old = open(out).read().split('\n')
new = {'meshCanon': fmt(c), 'meshUv': fmt([x for p in k['uv'] for x in p]), 'meshTriangles': fmt([x for t in k['f'] for x in t]), 'meshMate': fmt(mate)}
import re; s = '\n'.join(old)
for name, body in new.items(): s = re.sub(r'(const %s = <\w+>)\[[^\]]*\]' % name, lambda m: f'{m[1]}[{body}]', s)
open(out, 'w').write(s)
