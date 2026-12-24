"""buildings and caves: placements (MODF), their geometry in the world"""
import geo, struct, math, numpy as np
MID = 32 * geo.ADT

def modf(fid):
    b = geo.read(fid)
    out = []
    if not b: return out
    for tag, p, n in geo.chunks(b):
        if tag == 'MODF':
            for i in range(n // 64):
                q = p + i * 64
                name, uid = struct.unpack_from('<II', b, q)
                pos = struct.unpack_from('<3f', b, q + 8); rot = struct.unpack_from('<3f', b, q + 20)
                emin = struct.unpack_from('<3f', b, q + 32); emax = struct.unpack_from('<3f', b, q + 44)
                flags, dset, nset, scale = struct.unpack_from('<4H', b, q + 56)
                out.append(dict(fid=name, uid=uid, pos=(MID - pos[2], MID - pos[0], pos[1]), rot=rot,
                    lo=(MID - emax[2], MID - emax[0], emin[1]), hi=(MID - emin[2], MID - emin[0], emax[1]), flags=flags, dset=dset,
                    scale=scale / 1024 if flags & 4 or scale else 1.0))
    return out

def mddf(fid):
    b = geo.read(fid)
    out = []
    if not b: return out
    for tag, p, n in geo.chunks(b):
        if tag == 'MDDF':
            for i in range(n // 36):
                q = p + i * 36
                name, uid = struct.unpack_from('<II', b, q)
                pos = struct.unpack_from('<3f', b, q + 8); rot = struct.unpack_from('<3f', b, q + 20)
                scale, flags = struct.unpack_from('<2H', b, q + 32)
                out.append(dict(fid=name, uid=uid, pos=(MID - pos[2], MID - pos[0], pos[1]), rot=rot, scale=scale / 1024, flags=flags))
    return out

def matrix(p):
    rx, ry, rz = (math.radians(v) for v in p['rot'])
    # Rz(ry + 180) Ry(rx) Rx(rz)
    a = ry + math.pi
    ca, sa, cb, sb, cc, sc = math.cos(a), math.sin(a), math.cos(rx), math.sin(rx), math.cos(rz), math.sin(rz)
    Rz = np.array([[ca, -sa, 0], [sa, ca, 0], [0, 0, 1]]); Ry = np.array([[cb, 0, sb], [0, 1, 0], [-sb, 0, cb]])
    Rx = np.array([[1, 0, 0], [0, cc, -sc], [0, sc, cc]])
    return Rz @ Ry @ Rx * p['scale'], np.array(p['pos'])

def root(fid):
    b = geo.read(fid)
    r = dict(groups=[], gfid=[], names='', mats=[])
    if not b: return None
    for tag, p, n in geo.chunks(b):
        if tag == 'MOHD':
            r['id'] = struct.unpack_from('<I', b, p + 32)[0]; r['n'] = struct.unpack_from('<I', b, p + 4)[0]
        elif tag == 'GFID': r['gfid'] = list(struct.unpack_from('<%dI' % (n // 4), b, p))
        elif tag == 'MOGN': r['mogn'] = b[p:p + n]
        elif tag == 'MOGI':
            for i in range(n // 32):
                f, *bb = struct.unpack_from('<I6f', b, p + i * 32); nm = struct.unpack_from('<i', b, p + i * 32 + 28)[0]
                r['groups'].append((f, bb, nm))
        elif tag == 'MOMT':
            for i in range(n // 64):
                fl, sh, bl, t1 = struct.unpack_from('<4I', b, p + i * 64)
                r['mats'].append((fl, sh, bl, t1))
    def nm(o):
        g = r.get('mogn', b'')
        if o < 0 or o >= len(g): return ''
        e = g.find(b'\0', o); return g[o:e].decode('latin1')
    r['gname'] = [nm(g[2]) for g in r['groups']]
    return r

def group(fid):
    """vertices, triangles, per triangle flags and material; liquid"""
    b = geo.read(fid)
    if not b: return None
    g = dict(v=np.zeros((0, 3), np.float32), t=np.zeros((0, 3), np.int32), f=np.zeros(0, np.int32), m=np.zeros(0, np.int32), liq=None, flags=0)
    for tag, p, n in geo.chunks(b):
        if tag != 'MOGP': continue
        g['flags'] = struct.unpack_from('<I', b, p + 8)[0]
        for t2, q, m in geo.chunks(b, p + 68, p + n):
            if t2 == 'MOVT': g['v'] = np.frombuffer(b, '<f4', m // 4, q).reshape(-1, 3)
            elif t2 == 'MOVI': g['t'] = np.frombuffer(b, '<u2', m // 2, q).reshape(-1, 3).astype(np.int32)
            elif t2 == 'MOVX': g['t'] = np.frombuffer(b, '<u4', m // 4, q).reshape(-1, 3).astype(np.int32)
            elif t2 == 'MOPY':
                a = np.frombuffer(b, 'u1', m, q).reshape(-1, 2); g['f'], g['m'] = a[:, 0].astype(np.int32), a[:, 1].astype(np.int32)
            elif t2 == 'MPY2':
                a = np.frombuffer(b, '<u2', m // 2, q).reshape(-1, 2); g['f'], g['m'] = a[:, 0].astype(np.int32), a[:, 1].astype(np.int32)
            elif t2 == 'MLIQ':
                xv, yv, xt, yt = struct.unpack_from('<4i', b, q); base = struct.unpack_from('<3f', b, q + 16)
                vv = np.frombuffer(b, np.dtype([('a', '<i4'), ('h', '<f4')]), xv * yv, q + 30)['h'].reshape(yv, xv)
                fl = np.frombuffer(b, 'u1', xt * yt, q + 30 + 8 * xv * yv).reshape(yt, xt)
                g['liq'] = (base, vv, fl)
    return g

def placements(tiles, box, obj=('obj0',)):
    ts = geo.region(tiles, *box)
    geo.need([t[o] for _, _, t in ts for o in obj])
    seen, out = set(), []
    for _, _, t in ts:
        for o in obj:
            for p in modf(t[o]):
                if p['uid'] in seen: continue
                seen.add(p['uid']); out.append(p)
    return out
