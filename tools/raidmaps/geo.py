#!/usr/bin/env python3
"""the ground of a map: heights, water, holes, placements - from the game's own files (WDT, ADT root/obj0/tex0), taken
from the install as they're needed (../casc_local.py). WOW_DATA: the game's Data folder; WOW_BUILD: the build's uid
(wowf); WOW_KEYS: a file of keys, if some of the files are kept encrypted; the files, and what's made of them, in the
folder you're in"""
import struct, os, sys, subprocess, math
import numpy as np
CASC = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'casc_local.py')
DATA, BUILD, KEYS = os.environ.get('WOW_DATA', 'Data'), os.environ.get('WOW_BUILD', 'wowf'), os.environ.get('WOW_KEYS')
WORK = os.getcwd()
FILES = os.path.join(WORK, 'f')
ADT = 1600 / 3
CH = ADT / 16

def need(ids):
    ids = sorted({int(i) for i in ids if i and not os.path.exists(f'{FILES}/{int(i)}')})
    if not ids: return
    os.makedirs(FILES, exist_ok=True)
    lst = os.path.join(WORK, '_list.txt')
    open(lst, 'w').write('\n'.join(map(str, ids)))
    r = subprocess.run([sys.executable, CASC, 'extract', DATA, BUILD, FILES, *(['--keys', KEYS] if KEYS else []), '@' + lst], capture_output=True, text=True)
    miss = [i for i in ids if not os.path.exists(f'{FILES}/{i}')]
    if miss: print('missing', len(miss), miss[:8], r.stderr[-300:], file=sys.stderr)

def read(fid):
    p = f'{FILES}/{int(fid)}'
    return open(p, 'rb').read() if os.path.exists(p) else None

def chunks(b, pos=0, end=None):
    end = len(b) if end is None else end
    while pos + 8 <= end:
        tag = b[pos:pos + 4][::-1].decode('latin1')
        size = struct.unpack_from('<I', b, pos + 4)[0]
        yield tag, pos + 8, size
        pos += 8 + size

def wdt(fid):
    need([fid])
    b = read(fid)
    main = maid = None
    for tag, p, n in chunks(b):
        if tag == 'MAIN': main = p
        if tag == 'MAID': maid = p
    tiles = {}
    for i in range(4096):
        if struct.unpack_from('<I', b, main + i * 8)[0] & 1:
            f = struct.unpack_from('<8I', b, maid + i * 32)
            tiles[(i % 64, i // 64)] = dict(root=f[0], obj0=f[1], obj1=f[2], tex0=f[3], lod=f[4], mapt=f[5], mini=f[7])
    return tiles

def tile_of(x, y):
    return int(32 - y / ADT), int(32 - x / ADT)

def adt_root(fid):
    """per chunk (iy, ix): pos, heights 145, holes 8x8, area; water layers"""
    b = read(fid)
    out, water = {}, []
    for tag, p, n in chunks(b):
        if tag == 'MCNK':
            flags, ix, iy = struct.unpack_from('<III', b, p)
            holes64 = struct.unpack_from('<Q', b, p + 0x14)[0]
            area = struct.unpack_from('<I', b, p + 0x34)[0]
            low = struct.unpack_from('<H', b, p + 0x3C)[0]
            pos = struct.unpack_from('<3f', b, p + 0x68)
            h = None
            for t2, q, m in chunks(b, p + 128, p + n):
                if t2 == 'MCVT': h = np.frombuffer(b, '<f4', 145, q) + pos[2]
            hole = np.zeros((8, 8), bool)
            if flags & 0x10000:
                for r in range(8):
                    for c in range(8): hole[r, c] = bool(holes64 >> (r * 8 + c) & 1)
            else:
                for r in range(4):
                    for c in range(4):
                        if low >> (r * 4 + c) & 1: hole[r * 2:r * 2 + 2, c * 2:c * 2 + 2] = True
            out[(iy, ix)] = (pos, h, hole, area)
        elif tag == 'MH2O':
            for i in range(256):
                oi, cnt, oa = struct.unpack_from('<III', b, p + i * 12)
                for k in range(cnt):
                    lt, lvf, zmin, zmax, xo, yo, w, hh, oe, ov = struct.unpack_from('<HHffBBBBII', b, p + oi + k * 24)
                    ex = np.ones((hh, w), bool)
                    if oe:
                        bits = b[p + oe:p + oe + (w * hh + 7) // 8]
                        for j in range(w * hh): ex[j // w, j % w] = bool(bits[j // 8] >> (j % 8) & 1)
                    water.append((i // 16, i % 16, lt, zmin, zmax, xo, yo, ex))
    return out, water

def region(tiles, x0, y0, x1, y1):
    """tiles touching a box (x north, y west)"""
    out = []
    for (tx, ty), t in tiles.items():
        X1, Y1 = (32 - ty) * ADT, (32 - tx) * ADT
        if X1 > x0 and X1 - ADT < x1 and Y1 > y0 and Y1 - ADT < y1: out.append((tx, ty, t))
    return out

def ground(tiles, box, res):
    """heights on a grid: res yards a cell; rows from the north, columns from the west. Holes: nan"""
    x0, y0, x1, y1 = box
    ts = region(tiles, *box)
    need([t['root'] for _, _, t in ts])
    H, W = int(round((x1 - x0) / res)), int(round((y1 - y0) / res))
    # the outer vertices of every chunk on one lattice (4.1667 yards)
    st = CH / 8
    gx1, gy1 = max((32 - ty) * ADT for _, ty, _ in ts), max((32 - tx) * ADT for tx, _, _ in ts)
    gx0, gy0 = min((31 - ty) * ADT for _, ty, _ in ts), min((31 - tx) * ADT for tx, _, _ in ts)
    nr, nc = int(round((gx1 - gx0) / st)) + 1, int(round((gy1 - gy0) / st)) + 1
    L = np.full((nr, nc), np.nan, np.float32)
    C = np.full((nr - 1, nc - 1), np.nan, np.float32)   # the middles
    hole = np.ones((nr - 1, nc - 1), bool)
    area = np.zeros((nr - 1, nc - 1), np.int32)
    wat = []
    for tx, ty, t in ts:
        if not read(t['root']): continue
        cks, water = adt_root(t['root'])
        for (iy, ix), (pos, h, ho, ar) in cks.items():
            if h is None: continue
            r0 = int(round((gx1 - (32 - ty) * ADT) / st)) + iy * 8
            c0 = int(round((gy1 - (32 - tx) * ADT) / st)) + ix * 8
            k = 0
            for r in range(17):
                if r % 2 == 0:
                    L[r0 + r // 2, c0:c0 + 9] = h[k:k + 9]; k += 9
                else:
                    C[r0 + r // 2, c0:c0 + 8] = h[k:k + 8]; k += 8
            hole[r0:r0 + 8, c0:c0 + 8] = ho
            area[r0:r0 + 8, c0:c0 + 8] = ar
        for w in water:
            wat.append((tx, ty) + w)
    return dict(L=L, C=C, hole=hole, area=area, st=st, x1=gx1, y1=gy1, water=wat, ts=ts, box=box)
