#!/usr/bin/env python3
"""GussoMap/DungeonTiles.lua: maps of WoW Forever's own dungeons, made of the game's own minimap tiles
placed where they lie in the dungeon's world, for your arrow on them (Dungeon.lua, Locate.lua).

  dungeon_tiles.py <files dir> <wmominimaptexture.csv> <map.csv> <out.lua>
  dungeon_tiles.py --need <stage> <files dir> <wmominimaptexture.csv> <map.csv>
      the FileDataIDs to extract (casc_local.py extract ... @list) before the next stage:
      wdt, obj0, wmo, tiles (tiles: their first 32 bytes are enough, --head 32)

<files dir> holds the game's files by FileDataID (casc_local.py extract, from the game's own install);
the two tables are the game's (public exports: github.com/Vladinator/wow-dbc-archive, wow_forever).

What's taken from where:
- the dungeons: Map.db2's instances (party, raid) new in Forever (ID 2700 and on), with their WDT;
- the WDT: the ADT tiles the map has, each one's minimap texture (MAID) and its object file (obj0);
- obj0: the WMOs placed (MODF: FileDataID, position, rotation, scale);
- the WMO's root: its ID (MOHD) and its groups' boxes (MOGI);
- WMOMinimapTexture.db2: each group's minimap tiles (block x, y); their pictures' sizes from the tiles.
A group's tile (bx, by), w x h pixels at 2 a yard: x from the group's min x + 128 bx, y from its min y +
128 by (the picture's top the higher y); placed in the world by the WMO's position, turned by
Rz(ry + 180) Ry(rx) Rx(rz) and scaled. (Checked against the groups' geometry and the placements' boxes.)
"""
import csv
import math
import os
import struct
import sys
from collections import defaultdict

T = 32 * 533.3333333     # the world's middle from a map's corner (yards)
ADT = 533.3333333        # an ADT tile's side
BLOCK = 128              # a WMO minimap tile's side (yards), 256 pixels


def chunks(b):
    pos = 0
    while pos + 8 <= len(b):
        tag = b[pos:pos + 4][::-1].decode('latin1')
        size = struct.unpack_from('<I', b, pos + 4)[0]
        yield tag, b[pos + 8:pos + 8 + size]
        pos += 8 + size


def read(d, fid):
    p = os.path.join(d, str(fid))
    return open(p, 'rb').read() if os.path.exists(p) else None


def dungeons(map_csv):
    out = {}
    for r in csv.DictReader(open(map_csv, encoding='utf-8')):
        if r['InstanceType'] in ('1', '2') and int(r['ID']) >= 2700 and int(r['WdtFileDataID'] or 0):
            out[int(r['ID'])] = (int(r['WdtFileDataID']), r['MapName_lang'], r['InstanceType'] == '2')
    return out


def wdt_tiles(b):
    c = {}
    for tag, d in chunks(b):
        c.setdefault(tag, d)
    tiles = []
    for i in range(4096):
        if 'MAIN' in c and struct.unpack_from('<I', c['MAIN'], i * 8)[0] & 1 and 'MAID' in c:
            f = struct.unpack_from('<8I', c['MAID'], i * 32)
            tiles.append({'x': i % 64, 'y': i // 64, 'obj0': f[1], 'minimap': f[7]})
    return tiles


def placements(b):
    out = {}
    for tag, d in chunks(b):
        if tag != 'MODF':
            continue
        for i in range(len(d) // 64):
            e = struct.unpack_from('<II3f3f6fHHHH', d, i * 64)
            if not e[14] & 0x8:      # (a name, not a FileDataID: none in these maps)
                continue
            out[e[1]] = {'fid': e[0], 'pos': e[2:5], 'rot': e[5:8], 'ext': e[8:14],
                         'scale': e[17] / 1024 if e[14] & 0x4 else 1.0}
    return out


def root(b):
    c = {}
    for tag, d in chunks(b):
        c.setdefault(tag, d)
    if 'MOHD' not in c:
        return None
    groups = []
    mogi = c.get('MOGI', b'')
    for i in range(len(mogi) // 32):
        g = struct.unpack_from('<I6fi', mogi, i * 32)
        groups.append(g[1:7])
    return {'wmoid': struct.unpack_from('<I', c['MOHD'], 32)[0], 'groups': groups}


def matrix(rot):
    def rz(a):
        c, s = math.cos(a), math.sin(a)
        return ((c, -s, 0), (s, c, 0), (0, 0, 1))

    def ry(a):
        c, s = math.cos(a), math.sin(a)
        return ((c, 0, s), (0, 1, 0), (-s, 0, c))

    def rx(a):
        c, s = math.cos(a), math.sin(a)
        return ((1, 0, 0), (0, c, -s), (0, s, c))

    def mul(a, b):
        return tuple(tuple(sum(a[i][k] * b[k][j] for k in range(3)) for j in range(3)) for i in range(3))

    return mul(mul(rz(math.radians(rot[1] + 180)), ry(math.radians(rot[0]))), rx(math.radians(rot[2])))


def apply(m, v):
    return tuple(sum(m[i][k] * v[k] for k in range(3)) for i in range(3))


def build(files, mmt_csv, map_csv, need=None):
    maps = dungeons(map_csv)
    tiles_of = defaultdict(list)
    for r in csv.DictReader(open(mmt_csv)):
        tiles_of[int(r['WMOID'])].append((int(r['GroupNum']), int(r['BlockX']), int(r['BlockY']), int(r['FileDataID'])))
    if need == 'wdt':
        return sorted(m[0] for m in maps.values())
    wanted, out = set(), {}
    for mid, (wdt, name, raid) in sorted(maps.items()):
        b = read(files, wdt)
        if not b:
            continue
        adts = wdt_tiles(b)
        if need == 'obj0':
            wanted.update(t['obj0'] for t in adts if t['obj0'])
            continue
        places = {}
        for t in adts:
            ob = t['obj0'] and read(files, t['obj0'])
            if ob:
                places.update(placements(ob))
        if need == 'wmo':
            wanted.update(p['fid'] for p in places.values())
            continue
        roots = {}
        for p in places.values():
            if p['fid'] not in roots:
                rb = read(files, p['fid'])
                roots[p['fid']] = rb and root(rb)
        if need == 'tiles':
            for r in roots.values():
                if r:
                    wanted.update(t[3] for t in tiles_of.get(r['wmoid'], []))
            continue
        # the map: terrain tiles, then the WMOs' tiles
        terrain = [(t['minimap'], T - t['y'] * ADT, T - t['x'] * ADT) for t in adts if t['minimap']]
        wtiles, boxes = [], []
        for p in places.values():
            W = (T - p['pos'][2], T - p['pos'][0], p['pos'][1])
            e = p['ext']
            boxes.append((T - e[5], T - e[3], T - e[2], T - e[0]))   # (x0, y0, x1, y1) of what's placed
            r = roots.get(p['fid'])
            if not r:
                continue
            m, sc = matrix(p['rot']), p['scale']
            ax = apply(m, (1, 0, 0))
            ang = math.degrees(math.atan2(ax[0], -ax[1])) % 360   # the picture's right, on the map
            for g, bx, by, tf in tiles_of.get(r['wmoid'], []):
                if g >= len(r['groups']):
                    continue
                hb = read(files, tf)
                if not hb or hb[:4] != b'BLP2':
                    continue
                w, h = struct.unpack_from('<II', hb, 12)
                bb = r['groups'][g]
                lw, lh = w / 2, h / 2
                cx, cy = bb[0] + BLOCK * bx + lw / 2, bb[1] + BLOCK * by + lh / 2
                c = apply(m, (cx, cy, (bb[2] + bb[5]) / 2))
                zs = [W[2] + sc * apply(m, (x, y, z))[2] for x in (bb[0], bb[3]) for y in (bb[1], bb[4]) for z in (bb[2], bb[5])]
                wtiles.append((tf, W[0] + sc * c[0], W[1] + sc * c[1], lw * sc, lh * sc, ang, min(zs), max(zs)))
        if not (wtiles or terrain):
            continue
        out[mid] = {'name': name, 'raid': raid, 'terrain': terrain, 'wmo': sorted(wtiles, key=lambda t: (t[6], t[0])), 'placed': boxes}
    return sorted(wanted) if need else out


def clusters(tiles, link=500):
    """The map's parts: its tiles grouped where they lie less than `link` yards apart; largest first."""
    n = len(tiles)
    parent = list(range(n))

    def find(a):
        while parent[a] != a:
            parent[a] = parent[parent[a]]
            a = parent[a]
        return a

    rects = []
    for t in tiles:
        r = math.hypot(t[3], t[4]) / 2
        rects.append((t[1] - r, t[2] - r, t[1] + r, t[2] + r))
    order = sorted(range(n), key=lambda i: rects[i][0])
    for k, i in enumerate(order):
        for j in order[k + 1:]:
            if rects[j][0] - rects[i][2] > link:
                break
            a, b = rects[i], rects[j]
            gx = max(0, max(a[0], b[0]) - min(a[2], b[2]))
            gy = max(0, max(a[1], b[1]) - min(a[3], b[3]))
            if math.hypot(gx, gy) < link:
                parent[find(i)] = find(j)
    groups = defaultdict(list)
    for i in range(n):
        groups[find(i)].append(i)
    out = []
    for g in groups.values():
        out.append({'n': len(g), 'box': (min(rects[i][0] for i in g), min(rects[i][1] for i in g),
                                         max(rects[i][2] for i in g), max(rects[i][3] for i in g)),
                    'z': (min(tiles[i][6] for i in g), max(tiles[i][7] for i in g))})
    return sorted(out, key=lambda c: -c['n'])


def widen(x0, y0, x1, y1, pad=0.06):
    """Padded, and widened to the art's 3:2 (across is y, up is x)."""
    p = max(x1 - x0, y1 - y0) * pad + 20
    x0, y0, x1, y1 = x0 - p, y0 - p, x1 + p, y1 + p
    w, h = y1 - y0, x1 - x0
    if w < h * 1.5:
        d = (h * 1.5 - w) / 2
        y0, y1 = y0 - d, y1 + d
    else:
        d = (w / 1.5 - h) / 2
        x0, x1 = x0 - d, x1 + d
    return x0, y0, x1, y1


WAYS = ('north', 'north-west', 'west', 'south-west', 'south', 'south-east', 'east', 'north-east')


def areas(m):
    """The parts of the map shown, each a floor of its own: where its buildings and caves are (the largest
    first; small ones apart from it left out); a map of little but terrain: its terrain."""
    tiles = m['wmo']
    if len(tiles) < 10:
        pts = [(x - ADT, y - ADT, x, y) for _, x, y in m['terrain']]
        box = (min(p[0] for p in pts), min(p[1] for p in pts), max(p[2] for p in pts), max(p[3] for p in pts))
        zs = [t[6] for t in tiles] + [t[7] for t in tiles]
        z = (min(zs) - 100, max(zs) + 100) if zs else None
        return [{'box': widen(*box, pad=0), 'z': z, 'name': None}]
    cs = clusters(tiles)
    keep = [c for c in cs if c is cs[0] or c['n'] >= max(20, 0.15 * len(tiles))]
    out = []
    mx, my = (keep[0]['box'][0] + keep[0]['box'][2]) / 2, (keep[0]['box'][1] + keep[0]['box'][3]) / 2
    for i, c in enumerate(keep):
        name = None
        if i > 0:
            cx, cy = (c['box'][0] + c['box'][2]) / 2, (c['box'][1] + c['box'][3]) / 2
            name = WAYS[int(round(math.degrees(math.atan2(cy - my, cx - mx)) / 45)) % 8]
        out.append({'box': widen(*c['box']), 'z': c['z'], 'name': name})
    return out


def num(v):
    s = ('%.1f' % v).rstrip('0').rstrip('.')
    return '0' if s in ('-0', '') else s


def lua(maps):
    out = ['-- GENERATED by tools/dungeon_tiles.py from the game\'s own files and tables - do not edit.',
           '-- WoW Forever\'s own dungeons: the game\'s minimap tiles where they lie in the dungeon\'s world (yards: x',
           '-- north, y west). a: its parts, a floor each (x0, y0, x1, y1, its rooms\' lowest and highest z, and',
           '-- which way it is from the first, the dungeon\'s own); t: terrain tiles, by three: texture, north and',
           '-- west edge (533.33 yards a side); w: tiles of its buildings and caves, by eight: texture, middle x,',
           '-- y, size across and up (yards), turn (degrees, anticlockwise), the room\'s lowest and highest point',
           '-- (z). Lowest rooms first. n: its name (raid: a raid), for one the places\' list hasn\'t yet.',
           'local _, ns = ...',
           'ns.DungeonTiles = {']
    for mid, m in sorted(maps.items()):
        parts = areas(m)
        out.append('  [%d] = { -- %s' % (mid, m['name']))
        out.append('    n = "%s",%s' % (m['name'].replace('"', '\\"'), ' raid = true,' if m['raid'] else ''))
        a = []
        for p in parts:
            v = [num(c) for c in p['box']]
            v += [num(c) for c in p['z']] if p['z'] else ['nil', 'nil']
            if p['name']:
                v.append('"%s"' % p['name'])
            a.append('{ %s }' % ', '.join(v))
        out.append('    a = { %s },' % ', '.join(a))
        t = []
        for tf, x, y in m['terrain']:
            # (only the tiles near a part shown)
            if any(x - ADT < p['box'][2] and x > p['box'][0] and y - ADT < p['box'][3] and y > p['box'][1] for p in parts):
                t += [str(tf), num(x), num(y)]
        out.append('    t = { %s },' % ', '.join(t))
        w = []
        for tf, x, y, sw, sh, ang, z0, z1 in m['wmo']:
            w.append(', '.join([str(tf), num(x), num(y), num(sw), num(sh), num(ang), num(z0), num(z1)]))
        out.append('    w = {')
        for i in range(0, len(w), 4):
            out.append('      ' + ', '.join(w[i:i + 4]) + ',')
        out.append('    },')
        out.append('  },')
    out.append('}')
    return '\n'.join(out) + '\n'


def main(argv):
    if argv and argv[0] == '--need':
        print('\n'.join(map(str, build(argv[2], argv[3], argv[4], need=argv[1]))))
        return 0
    if len(argv) != 4:
        print(__doc__, file=sys.stderr)
        return 2
    maps = build(argv[0], argv[1], argv[2])
    open(argv[3], 'w', newline='\n').write(lua(maps))
    for mid, m in sorted(maps.items()):
        print(mid, m['name'], len(m['terrain']), 'terrain,', len(m['wmo']), 'tiles', file=sys.stderr)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
