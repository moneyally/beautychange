"""얼굴 점 → 단단한 머리 자세(회전 + 한 배율). 안경·귀는 이 자세 하나에 붙는다 (점 하나하나에 붙이면 찌그러지고 떨린다)."""
import json, numpy as np
def load(FX):
    k = json.load(open(f'{FX}/canon.json')); C = np.array(k['v'], float); l, r = (C[33] + C[133]) / 2, (C[362] + C[263]) / 2; e = abs(r[0] - l[0])
    return np.c_[C[:, 0] / e, (C[:, 1] - l[1]) / e, (C[:, 2] - l[2]) / e], k['f']   # 단위 = 눈 사이, y 위로
def pose(C, pts, W, H):
    P = np.array(pts)[:468]; A = np.c_[C, np.ones(len(C))]
    mx, my = (np.linalg.lstsq(A, v, rcond=None)[0] for v in (P[:, 0] * W, H - P[:, 1] * H))
    U, S, Vt = np.linalg.svd(np.array([mx[:3], my[:3]]), full_matrices=False); s = S.mean(); R = U @ Vt; z = np.cross(R[0], R[1])
    return [[*(R[0] * s), mx[3]], [*(R[1] * s), my[3]], [*(z * s), 0]]
