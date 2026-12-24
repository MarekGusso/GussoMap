"""what stands in the caves and buildings: each model's shape, and where each one is
props.py <name> <WDT> <x0> <y0> <x1> <y1> [only these buildings: their FileDataIDs, by commas] [adt: the ground's too] (after export.py)"""
import sys, os, struct, json
import geo, wmo, numpy as np
from PIL import Image
name, mid = sys.argv[1], int(sys.argv[2]); box = tuple(float(v) for v in sys.argv[3:7]); only = [int(v) for v in sys.argv[7].split(',')] if len(sys.argv) > 7 and sys.argv[7] else None
adt = len(sys.argv) > 8 and sys.argv[8] == 'adt'
out = os.path.join(geo.WORK, 'x_' + name)
tiles = geo.wdt(mid)
ps = wmo.placements(tiles, box, ('obj0', 'obj1'))
ps = [p for p in ps if p['hi'][0] > box[0] and p['lo'][0] < box[2] and p['hi'][1] > box[1] and p['lo'][1] < box[3] and (only is None or p['fid'] in only)]
geo.need([p['fid'] for p in ps])
inst = []     # (model, 3x3, offset, where: wmo)
for p in ps:
    b = geo.read(p['fid'])
    if not b: continue
    c = {}
    for tag, q, n in geo.chunks(b): c[tag] = (q, n)
    if 'MODD' not in c or 'MODI' not in c: continue
    ids = struct.unpack_from('<%dI' % (c['MODI'][1] // 4), b, c['MODI'][0])
    sets = [struct.unpack_from('<II', b, c['MODS'][0] + 32 * i + 20) for i in range(c['MODS'][1] // 32)] if 'MODS' in c else [(0, c['MODD'][1] // 40)]
    use = [sets[0]] + ([sets[p['dset']]] if 0 < p['dset'] < len(sets) else [])
    R, O = wmo.matrix(p)
    print(p['fid'], 'sets', len(sets), 'dset', p['dset'], 'doodads', c['MODD'][1] // 40, 'used', use)
    for a, n in use:
        for i in range(a, min(a + n, c['MODD'][1] // 40)):
            q = c['MODD'][0] + 40 * i; nm = struct.unpack_from('<I', b, q)[0] & 0xFFFFFF
            pos = np.array(struct.unpack_from('<3f', b, q + 4)); x, y, z, w = struct.unpack_from('<4f', b, q + 16); sc = struct.unpack_from('<f', b, q + 32)[0]
            Q = np.array([[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)], [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)], [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]])
            if nm < len(ids): inst.append((ids[nm], R @ Q * sc, R @ pos + O, p['fid']))
if adt:
    seen = set()
    for _, _, t in geo.region(tiles, *box):
        for o in ('obj0', 'obj1'):
            for d in wmo.mddf(t[o]):
                if d['uid'] in seen: continue
                seen.add(d['uid'])
                if box[0] < d['pos'][0] < box[2] and box[1] < d['pos'][1] < box[3]:
                    M, O = wmo.matrix(d); inst.append((d['fid'], M, O, 0))
ids = sorted({i[0] for i in inst}); geo.need(ids)
models, skins = {}, {}
for f in ids:
    b = geo.read(f)
    if not b: continue
    h = None; sf = None; tx = []
    if b[:4] == b'MD20': h = 0
    pos = 0
    while h is None or pos < len(b):
        if h == 0: break
        if pos + 8 > len(b): break
        tag, n = b[pos:pos + 4], struct.unpack_from('<I', b, pos + 4)[0]
        if tag == b'MD21': h = pos + 8
        elif tag == b'SFID': sf = struct.unpack_from('<I', b, pos + 8)[0]
        elif tag == b'TXID': tx = struct.unpack_from('<%dI' % (n // 4), b, pos + 8)
        pos += 8 + n
    if h is None: continue
    nv, ov = struct.unpack_from('<II', b, h + 0x3C)
    v = np.frombuffer(b, np.dtype([('p', '<3f4'), ('w', 'u1', 4), ('b', 'u1', 4), ('n', '<3f4'), ('t', '<4f4')]), nv, h + ov) if nv else None
    models[f] = dict(v=v, sf=sf, tx=tx, box=struct.unpack_from('<6f', b, h + 0xA0)); 
    if sf: skins[f] = sf
geo.need(list(skins.values())); geo.need([t for m in models.values() for t in m['tx'][:3]])
V, T, off, meta = [], [], {}, {}
nv = nt = 0
for f, m in models.items():
    s = geo.read(m['sf']) if m['sf'] else None; tri = np.zeros((0, 3), np.int32)
    if s and s[:4] == b'SKIN' and m['v'] is not None:
        ni, oi, nt_, ot = struct.unpack_from('<4I', s, 4); idx = np.frombuffer(s, '<u2', ni, oi); tri = idx[np.frombuffer(s, '<u2', nt_, ot)].astype(np.int32).reshape(-1, 3)
    vv = m['v']['p'].astype(np.float32) if m['v'] is not None else np.zeros((0, 3), np.float32)
    col = None
    for t in m['tx'][:3]:
        p = f'{geo.FILES}/{t}'
        if t and os.path.exists(p):
            try:
                a = np.asarray(Image.open(p).convert('RGBA').resize((32, 32), Image.BOX), np.float32); w = a[..., 3:] / 255 + 1e-3; col = [int(x) for x in (a[..., :3] * w).sum((0, 1)) / w.sum()]; break
            except Exception: pass
    meta[f] = dict(v0=nv, nv=len(vv), t0=nt, nt=len(tri), box=[round(x, 2) for x in m['box']], col=col, tx=list(m['tx'][:3])); V.append(vv); T.append(tri); nv += len(vv); nt += len(tri)
np.savez_compressed(out + '/models.npz', v=np.concatenate(V) if V else np.zeros((0, 3), np.float32), t=np.concatenate(T) if T else np.zeros((0, 3), np.int32),
    im=np.array([i[0] for i in inst], np.int64), iR=np.array([i[1] for i in inst], np.float32), iO=np.array([i[2] for i in inst], np.float32), iw=np.array([i[3] for i in inst], np.int64))
json.dump(meta, open(out + '/models.json', 'w'))
print(name, 'things', len(inst), 'models', len(models), 'verts', nv, 'tris', nt, 'with colour', sum(1 for m in meta.values() if m['col']))
