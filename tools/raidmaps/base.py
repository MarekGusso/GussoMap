"""a box of the world as a picture: views, triangles and heights on them (rast.c, built the first time)"""
import numpy as np, ctypes, json, cv2, os, subprocess
from PIL import Image
_dir = os.path.dirname(os.path.abspath(__file__)); _so = os.path.join(os.getcwd(), 'rast.so')
if not os.path.exists(_so): subprocess.run(['gcc', '-O3', '-march=native', '-shared', '-fPIC', '-o', _so, os.path.join(_dir, 'rast.c'), '-lm'], check=True)
lib = ctypes.CDLL(_so)
P = np.ctypeslib.ndpointer
lib.rast.argtypes = [P(np.float32, flags='C'), P(np.int32, flags='C'), P(np.int32, flags='C'), ctypes.c_int, P(np.float32, flags='C'), P(np.int32, flags='C'), ctypes.c_int, ctypes.c_int, ctypes.c_int]
lib.flood.argtypes = [P(np.float32, flags='C'), P(np.uint8, flags='C'), P(np.uint8, flags='C'), P(np.int32, flags='C'), ctypes.c_long, ctypes.c_int, ctypes.c_int, ctypes.c_float, ctypes.c_float]
lib.flood.restype = ctypes.c_long
class View:
    """a box of the world (x north, y west) on W x H pixels, north up, west left"""
    def __init__(s, x0, y0, x1, y1, W):
        s.x0, s.y0, s.x1, s.y1, s.W = x0, y0, x1, y1, W
        s.k = W / (y1 - y0); s.H = int(round((x1 - x0) * s.k))
    def px(s, x, y): return (s.y1 - np.asarray(y)) * s.k, (s.x1 - np.asarray(x)) * s.k
    def world(s, px, py): return s.x1 - np.asarray(py) / s.k, s.y1 - np.asarray(px) / s.k
def rast(view, v, t, ids=None, mode=0, z=None, id_=None):
    u, w = view.px(v[:, 0], v[:, 1])
    q = np.stack([u, w, v[:, 2]], 1).astype(np.float32).copy()
    t = np.ascontiguousarray(t, np.int32)
    ids = np.arange(len(t), dtype=np.int32) if ids is None else np.ascontiguousarray(ids, np.int32)
    if z is None: z, id_ = np.full((view.H, view.W), -1e9, np.float32), np.full((view.H, view.W), -1, np.int32)
    lib.rast(q, t, ids, len(t), z, id_, view.W, view.H, mode)
    return z, id_
def flood(z, ok, seeds, up, dn):
    seen = np.zeros(z.shape, np.uint8); st = np.zeros(z.size + 16, np.int32); n = 0
    for r, c in seeds:
        r, c = int(r), int(c)
        if 0 <= r < z.shape[0] and 0 <= c < z.shape[1] and ok[r, c] and not seen[r, c]: seen[r, c] = 1; st[n] = r * z.shape[1] + c; n += 1
    lib.flood(np.ascontiguousarray(z, np.float32), np.ascontiguousarray(ok, np.uint8), seen, st, n, z.shape[1], z.shape[0], up, dn)
    return seen.astype(bool)
def terrain(view, g):
    """the ground's height on the view (holes: nan), from the vertex lattice and the middles"""
    L, C, st = g['L'], g['C'], float(g['st'])
    nr, nc = L.shape
    X = float(g['x1']) - np.arange(nr) * st; Y = float(g['y1']) - np.arange(nc) * st
    vx, vy = np.meshgrid(X, Y, indexing='ij'); v1 = np.stack([vx, vy, L], -1).reshape(-1, 3)
    cx, cy = np.meshgrid(X[:-1] - st / 2, Y[:-1] - st / 2, indexing='ij'); v2 = np.stack([cx, cy, C], -1).reshape(-1, 3)
    r, c = np.meshgrid(np.arange(nr - 1), np.arange(nc - 1), indexing='ij')
    ok = ~g['hole'] & np.isfinite(L[:-1, :-1]) & np.isfinite(C) & np.isfinite(L[1:, 1:]) & np.isfinite(L[1:, :-1]) & np.isfinite(L[:-1, 1:])
    r, c = r[ok], c[ok]
    a, b, d, e, m = r * nc + c, r * nc + c + 1, (r + 1) * nc + c, (r + 1) * nc + c + 1, nr * nc + r * (nc - 1) + c
    t = np.concatenate([np.stack(k, 1) for k in ((a, b, m), (b, e, m), (e, d, m), (d, a, m))])
    v = np.nan_to_num(np.concatenate([v1, v2]), nan=0).astype(np.float32)
    z, i = rast(view, v, t)
    z[i < 0] = np.nan
    return z
