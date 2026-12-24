"""the ground's textures laid out flat: at 0.52 yards a pixel, each texture's own (average) colour, blended as the game blends them; and which one is on top
ground_tex.py <name> <WDT> <x0> <y0> <x1> <y1> (after export.py)"""
import sys, os, struct, json
import geo, numpy as np
from PIL import Image
name, mid = sys.argv[1], int(sys.argv[2]); box = tuple(float(v) for v in sys.argv[3:7])
out = os.path.join(geo.WORK, 'x_' + name)
tiles = geo.wdt(mid)
b = geo.read(mid); mphd = [struct.unpack_from('<I', b, p)[0] for t, p, n in geo.chunks(b) if t == 'MPHD'][0]
big = bool(mphd & 0x84)
ts = geo.region(tiles, *box)
geo.need([t['tex0'] for _, _, t in ts] + [t['root'] for _, _, t in ts])
tex = {}
def texid(f):
    if f not in tex: tex[f] = len(tex)
    return tex[f]
gx1, gy1 = max((32 - ty) * geo.ADT for _, ty, _ in ts), max((32 - tx) * geo.ADT for tx, _, _ in ts)
gx0, gy0 = min((31 - ty) * geo.ADT for _, ty, _ in ts), min((31 - tx) * geo.ADT for tx, _, _ in ts)
nr, nc = int(round((gx1 - gx0) / geo.ADT)) * 1024, int(round((gy1 - gy0) / geo.ADT)) * 1024
W = {}
top = np.full((nr, nc), 255, np.uint8); best = np.zeros((nr, nc), np.uint8)
layers = []   # (row, col, tex, alpha 64x64)
for tx, ty, t in ts:
    b = geo.read(t['tex0'])
    if not b: continue
    mdid, cks = [], []
    for tag, p, n in geo.chunks(b):
        if tag == 'MDID': mdid = struct.unpack_from('<%dI' % (n // 4), b, p)
        elif tag == 'MCNK':
            ly, al = None, None
            for t2, q, m in geo.chunks(b, p, p + n):
                if t2 == 'MCLY': ly = [struct.unpack_from('<4I', b, q + 16 * i) for i in range(m // 16)]
                elif t2 == 'MCAL': al = (q, m)
            cks.append((ly, al))
    R0, C0 = int(round((gx1 - (32 - ty) * geo.ADT) / geo.ADT)) * 1024, int(round((gy1 - (32 - tx) * geo.ADT) / geo.ADT)) * 1024
    for i, (ly, al) in enumerate(cks):
        if not ly: continue
        r, c = R0 + (i // 16) * 64, C0 + (i % 16) * 64
        A = []
        for k, (tid, fl, off, eff) in enumerate(ly):
            if k == 0 or not fl & 0x100: A.append(None); continue
            q = al[0] + off
            if fl & 0x200:
                o = np.zeros(4096, np.uint8); w = 0
                while w < 4096:
                    h = b[q]; q += 1; n = h & 0x7F
                    if h & 0x80: o[w:w + n] = b[q]; q += 1
                    else: o[w:w + n] = np.frombuffer(b, 'u1', min(n, 4096 - w), q)[:max(0, 4096 - w)]; q += n
                    w += max(n, 1)
                a = o.reshape(64, 64)
            elif big: a = np.frombuffer(b, 'u1', 4096, q).reshape(64, 64)
            else:
                h = np.frombuffer(b, 'u1', 2048, q); a = np.stack([(h & 15) * 17, (h >> 4) * 17], 1).reshape(64, 64)
            A.append(a)
        s = np.zeros((64, 64), np.float32)
        for a in A[1:]:
            if a is not None: s += a
        A[0] = np.clip(255 - s, 0, 255).astype(np.uint8)
        for (tid, fl, off, eff), a in zip(ly, A):
            if a is None: continue
            layers.append((r, c, texid(mdid[tid] if tid < len(mdid) else 0), a))
geo.need(list(tex))
col = {}
info = []
os.makedirs(out + '/tex', exist_ok=True)
for f, i in tex.items():
    try:
        im = Image.open(f'{geo.FILES}/{f}').convert('RGB'); a = np.asarray(im.resize((64, 64), Image.BOX), np.float32)
        col[i] = a.mean((0, 1)); im.resize((48, 48), Image.BOX).save(f'{out}/tex/{i}.png')
    except Exception as e: col[i] = np.array([128, 128, 128], np.float32)
    info.append((i, f, [int(v) for v in col[i]]))
acc = np.zeros((nr, nc, 3), np.float32); wsum = np.zeros((nr, nc), np.float32)
cover = {}
for r, c, i, a in layers:
    af = a.astype(np.float32)
    acc[r:r + 64, c:c + 64] += af[..., None] * col[i]; wsum[r:r + 64, c:c + 64] += af
    m = a > best[r:r + 64, c:c + 64]
    best[r:r + 64, c:c + 64][m] = a[m]; top[r:r + 64, c:c + 64][m] = i
acc /= np.maximum(wsum, 1)[..., None]
# cut to the box
st = geo.ADT / 1024
r0, r1 = int(round((gx1 - box[2]) / st)), int(round((gx1 - box[0]) / st)); c0, c1 = int(round((gy1 - box[3]) / st)), int(round((gy1 - box[1]) / st))
acc, top = acc[max(r0, 0):r1, max(c0, 0):c1], top[max(r0, 0):r1, max(c0, 0):c1]
Image.fromarray(acc.clip(0, 255).astype(np.uint8)).save(out + '/albedo.png'); Image.fromarray(top).save(out + '/top.png')
for i, f, rgb in info: cover[i] = float((top == i).mean())
json.dump(dict(tex=info, cover=cover, x1=gx1 - max(r0, 0) * st, y1=gy1 - max(c0, 0) * st, st=st, big=big), open(out + '/ground_tex.json', 'w'))
print(name, acc.shape, 'textures', len(tex), 'big alpha', big, sorted(((round(v, 3), i) for i, v in cover.items()), reverse=True)[:14])
