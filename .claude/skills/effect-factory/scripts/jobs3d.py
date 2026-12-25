import json, sys
from pose3d import load, pose
FX, out, spec = sys.argv[1:]; C, F = load(FX); W, H = 1152, 1728; V = [[a * .985, b, c - .03] for a, b, c in C.tolist()]
J = [dict(out=f'{out}/{s["id"]}.png', bg=f'{out}/{s["id"]}.png', hair=f'{FX}/d/{s["face"]}_hair.png', M=pose(C, json.load(open(f'{FX}/d/{s["face"]}.json'))['pts'], W, H), verts=V, faces=F, opt=s['opt']) for s in json.load(open(spec))]
json.dump(dict(W=W, H=H, jobs=J), open(f'{FX}/jobs.json', 'w'))
