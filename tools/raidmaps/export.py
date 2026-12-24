"""a raid's ground, water, buildings and caves (every triangle in the world), and what stands about, into x_<name>/
export.py <name> <the map's WDT: its FileDataID> <x0> <y0> <x1> <y1>  (a box of the world: x north, y west)"""
import sys, os, json, struct
import geo, wmo, numpy as np
name, mid = sys.argv[1], int(sys.argv[2]); box = tuple(float(v) for v in sys.argv[3:7])
out = os.path.join(geo.WORK, 'x_' + name); os.makedirs(out, exist_ok=True)
tiles = geo.wdt(mid)
g = geo.ground(tiles, box, 4)
wat = []
for tx, ty, iy, ix, lt, zmin, zmax, xo, yo, ex in g['water']:
    X1 = (32 - ty) * geo.ADT - iy * geo.CH; Y1 = (32 - tx) * geo.ADT - ix * geo.CH
    for r in range(ex.shape[0]):
        for c in range(ex.shape[1]):
            if ex[r, c]: wat.append((X1 - (yo + r) * geo.CH / 8, Y1 - (xo + c) * geo.CH / 8, zmax, lt))
np.savez_compressed(out + '/ground.npz', L=g['L'], C=g['C'], hole=g['hole'], area=g['area'], x1=g['x1'], y1=g['y1'], st=g['st'], water=np.array(wat, np.float32).reshape(-1, 4), box=box)
# buildings: every triangle in the world
ps = wmo.placements(tiles, box, ('obj0', 'obj1'))
ps = [p for p in ps if p['hi'][0] > box[0] and p['lo'][0] < box[2] and p['hi'][1] > box[1] and p['lo'][1] < box[3]]
geo.need([p['fid'] for p in ps])
roots = {}
for f in {p['fid'] for p in ps}:
    r = wmo.root(f)
    if r: roots[f] = r
geo.need([gf for r in roots.values() for gf in r['gfid'][:len(r['groups'])]])
V, T, F, M, G, info = [], [], [], [], [], []
nv = 0
liq = []
for k, p in enumerate(ps):
    r = roots.get(p['fid'])
    if not r: continue
    R, O = wmo.matrix(p)
    for i in range(len(r['groups'])):
        gg = wmo.group(r['gfid'][i]) if i < len(r['gfid']) else None
        if gg is None or not len(gg['t']): continue
        v = gg['v'] @ R.T + O
        gi = len(info)
        info.append(dict(wmo=p['fid'], uid=p['uid'], group=i, name=r['gname'][i], flags=int(r['groups'][i][0]), lo=[float(x) for x in v.min(0)], hi=[float(x) for x in v.max(0)], wid=r['id']))
        V.append(v.astype(np.float32)); T.append(gg['t'] + nv); nv += len(v)
        n = len(gg['t'])
        F.append(gg['f'][:n] if len(gg['f']) >= n else np.zeros(n, np.int32)); M.append(gg['m'][:n] if len(gg['m']) >= n else np.zeros(n, np.int32)); G.append(np.full(n, gi, np.int32))
        if gg['liq']:
            b0, h, fl = gg['liq']
            for a in range(fl.shape[0]):
                for b in range(fl.shape[1]):
                    if fl[a, b] & 0x0F != 0x0F:
                        c = np.array([[b0[0] + (b + db) * 4.1666625, b0[1] + (a + da) * 4.1666625, h[a, b]] for da, db in ((0, 0), (0, 1), (1, 1), (1, 0))]) @ R.T + O
                        liq.append(c.reshape(-1))
np.savez_compressed(out + '/wmo.npz', v=np.concatenate(V) if V else np.zeros((0, 3), np.float32), t=np.concatenate(T).astype(np.int32) if T else np.zeros((0, 3), np.int32), f=np.concatenate(F).astype(np.uint16) if F else [], m=np.concatenate(M).astype(np.uint16) if M else [], g=np.concatenate(G).astype(np.int16) if G else [], liq=np.array(liq, np.float32).reshape(-1, 12))
json.dump(dict(groups=info, box=box), open(out + '/info.json', 'w'))
# props (trees, rocks ...): where, how big (their model's box)
ts = geo.region(tiles, *box)
ds, seen = [], set()
for _, _, t in ts:
    for o in ('obj0', 'obj1'):
        for d in wmo.mddf(t[o]):
            if d['uid'] in seen: continue
            seen.add(d['uid'])
            if box[0] < d['pos'][0] < box[2] and box[1] < d['pos'][1] < box[3]: ds.append(d)
ids = sorted({d['fid'] for d in ds})
geo.need(ids)
size = {}
for f in ids:
    b = geo.read(f)
    if not b: continue
    p = 8 if b[:4] == b'MD21' else 0
    try: size[f] = [round(v, 2) for v in struct.unpack_from('<6f', b, p + 0xA0)]
    except Exception: pass
json.dump(dict(size=size, props=[(d['fid'], round(d['pos'][0], 1), round(d['pos'][1], 1), round(d['pos'][2], 1), round(d['rot'][1], 1), round(d['scale'], 2)) for d in ds]), open(out + '/props.json', 'w'))
print(name, 'groups', len(info), 'tris', sum(len(t) for t in T), 'props', len(ds), 'models', len(ids), 'liq', len(liq), 'water cells', len(wat))
