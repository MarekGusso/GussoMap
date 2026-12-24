#!/usr/bin/env python3
"""GussoMap/DungeonTiles.lua: maps of WoW Forever's own dungeons, made of the game's own minimap tiles
placed where they lie in the dungeon's world, for your arrow on them (Dungeon.lua, Locate.lua).

  dungeon_tiles.py <files dir> <wmominimaptexture.csv> <map.csv> <out.lua>
  dungeon_tiles.py --need <stage> <files dir> <wmominimaptexture.csv> <map.csv>
      the FileDataIDs to extract (casc_local.py extract ... @list) before the next stage:
      wdt, obj0, wmo, tiles (tiles: their first 32 bytes are enough, --head 32; those of the maps in
      CHECKED whole), terrain (whole: where they show nothing is left out, with Pillow and numpy)

<files dir> holds the game's files by FileDataID (casc_local.py extract, from the game's own install);
the two tables are the game's (public exports: github.com/Vladinator/wow-dbc-archive, wow_forever).

What's taken from where:
- the dungeons: Map.db2's instances (party, raid) new in Forever (ID 2700 and on), with their WDT;
- the WDT: the ADT tiles the map has, each one's minimap texture (MAID) and its object file (obj0);
- obj0: the WMOs placed (MODF: FileDataID, position, rotation, scale);
- the WMO's root: its ID (MOHD) and its groups' boxes (MOGI);
- WMOMinimapTexture.db2: each group's minimap tiles (block x, y); their pictures' sizes from the tiles.
  An outdoor group's (MOGI flag 0x8, not 0x2000) only where the terrain's tiles show nothing (elsewhere
  they show it already). The maps in CHECKED: a group only where its pictures agree with the terrain's
  under them, or lies mostly beyond them (some of their groups' tiles are drawn where other rooms are).
- the terrain's minimap tiles, by their 16 x 16 chunks: where they show nothing (the minimap's flat grey
  or black, flat chunks joined to it, and the edges mostly of its colours) left out - whole tiles, or
  the rectangles of a tile that show something (cells(), rects()).
The parts shown: the map's something, its terrain's and its rooms' tiles, grouped where they lie apart.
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
        # (its box, and whether it's an outdoor group: the terrain's own tiles may show it already)
        groups.append(g[1:7] + (bool(g[0] & 0x8) and not g[0] & 0x2000,))
    return {'wmoid': struct.unpack_from('<I', c['MOHD'], 32)[0], 'groups': groups}


CH = ADT / 16            # a chunk's side: a terrain tile is 16 x 16 of them
FLAT = 3                 # a chunk this even (its colours' standard deviation) is of one colour


def nothing_colour(rgb):
    """The minimap's colours for nothing: its flat grey (no texture), black."""
    mx, mn = max(rgb), min(rgb)
    return (mx - mn <= 12 and 90 <= sum(rgb) / 3 <= 140) or mx <= 16


def components(keys, around):
    seen, out = set(), []
    for k in keys:
        if k in seen:
            continue
        comp, todo = {k}, [k]
        seen.add(k)
        while todo:
            for n in around(todo.pop()):
                if n in keys and n not in seen:
                    seen.add(n)
                    comp.add(n)
                    todo.append(n)
        out.append(comp)
    return out


def cells(files, adts):
    """What each terrain tile shows, by its 16 x 16 chunks: (x, y) -> 256 of 0 (nothing), 1 (one flat
    colour, as round a place: drawn, but no part of where it is) or 2 (the place), row by row from the
    north-west. Nothing: chunks of the minimap's flat grey or black, those joined to them almost all of
    those colours, and next to them the chunks half or more of those colours (their edges); bits of
    something under 30 chunks are left out, holes of nothing under 24 chunks inside something filled.
    A tile whose picture isn't among the files (whole) or can't be read: not in it (all something).
    (Needs Pillow and numpy; without them, none is.)"""
    try:
        import numpy as np
        from PIL import Image
    except ImportError:
        return {}
    info = {}
    for t in adts:
        f = t['minimap']
        p = f and os.path.join(files, str(f))
        if not p or not os.path.exists(p) or os.path.getsize(p) <= 64:
            continue
        try:
            a = np.asarray(Image.open(p).convert('RGB'), dtype=np.float32)
        except Exception:
            continue
        n = a.shape[0] // 16
        if n < 1 or a.shape[1] < n * 16:
            continue
        a = a[:n * 16, :n * 16]
        mx, mn, av = a.max(axis=2), a.min(axis=2), a.mean(axis=2)
        nothing = ((mx - mn <= 12) & (av >= 90) & (av <= 140)) | (mx <= 16)
        b = a.reshape(16, n, 16, n, 3)
        info[(t['x'], t['y'])] = (b.mean(axis=(1, 3)), b.std(axis=(1, 3)).max(axis=2),
                                  nothing.reshape(16, n, 16, n).mean(axis=(1, 3)))
    # the map's chunks: (x * 16 + column, y * 16 + row)
    flat, seed, part, even = set(), set(), {}, {}
    for (tx, ty), (mean, sd, part_) in info.items():
        for r in range(16):
            for c in range(16):
                k = (tx * 16 + c, ty * 16 + r)
                part[k], even[k] = float(part_[r, c]), float(sd[r, c])
                if sd[r, c] < FLAT:
                    flat.add(k)
                    if nothing_colour(tuple(float(v) for v in mean[r, c])):
                        seed.add(k)

    def around(k):
        x, y = k
        return ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1))

    void, todo = set(seed), list(seed)
    while todo:
        for n in around(todo.pop()):
            if n not in void and (n in seed or (n in part and part[n] >= 0.85 and even[n] < 16)):
                void.add(n)
                todo.append(n)
    void |= {n for k in void for n in around(k) if n in part and n not in void
             and (part[n] >= 0.5 or (part[n] >= 0.4 and even[n] < 16))}
    some = set(part) - void
    for comp in components(some, around):
        if len(comp) < 30:
            some -= comp
    for comp in components(set(part) - some, around):
        if len(comp) < 24 and all(n in part for k in comp for n in around(k)):
            some |= comp
    return {(tx, ty): [(2 if k not in flat else 1) if k in some else 0
                       for k in ((tx * 16 + c, ty * 16 + r) for r in range(16) for c in range(16))] for (tx, ty) in info}


def rects(mask):
    """A tile's chunks that show something (16 x 16, row by row) as rectangles (column, row, the column and
    row after): runs along each row, the same runs in the rows under it joined."""
    out, runs_open = [], {}
    for r in range(17):
        runs, c = [], 0
        while r < 16 and c < 16:
            if mask[r * 16 + c]:
                c0 = c
                while c < 16 and mask[r * 16 + c]:
                    c += 1
                runs.append((c0, c))
            else:
                c += 1
        nxt = {run: runs_open.pop(run, r) for run in runs}
        out += [(c0, r0, c1, r) for (c0, c1), r0 in runs_open.items()]
        runs_open = nxt
    return sorted(out, key=lambda q: (q[1], q[0]))


def shown_box(x, y, mask):
    """The part of a terrain tile (north edge x, west edge y) that shows the place (not only flat colour):
    x0, y0, x1, y1 (None: none of it)."""
    if mask is None:
        return x - ADT, y - ADT, x, y
    rows = [i // 16 for i, v in enumerate(mask) if v == 2]
    cols = [i % 16 for i, v in enumerate(mask) if v == 2]
    if not rows:
        return None
    return x - (max(rows) + 1) * CH, y - (max(cols) + 1) * CH, x - min(rows) * CH, y - min(cols) * CH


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


# Maps whose rooms' tiles are in part not where their rooms are (groups of them drawn where other rooms
# are: the game's own minimap, and its terrain's tiles, show something else there): a group of rooms there
# is kept where it agrees with the terrain's tiles under it, or lies mostly where they show nothing (a way
# on beyond them); the others are left out. Their tiles are needed whole (not only their first 32 bytes).
CHECKED = set()          # (The Barrow Deeps was one, before it was drawn)
# Maps drawn for Gusso Map (GussoMap/RaidMaps.lua): none of tiles for them
DRAWN = {2981, 3052}     # Hyjal Summit, The Barrow Deeps
LIKE, DIFF, BEYOND = 0.55, 50, 0.3   # kept: correlated this well, differing this little (0..255); or
#                                      this little of it over the terrain's something


def agreeing(files, terrain, wtiles, group_of):
    """The tiles of the groups of rooms that agree with the terrain's tiles under them (agrees()), and
    how many groups were kept and left out."""
    groups = defaultdict(list)
    for i, key in enumerate(group_of):
        groups[key].append(i)
    keep, kept, out = set(), 0, 0
    for key, idx in groups.items():
        ok = agrees(files, terrain, [wtiles[i] for i in idx])
        if ok:
            keep.update(idx)
            kept += 1
        else:
            out += 1
    return [t for i, t in enumerate(wtiles) if i in keep], (kept, out)


def agrees(files, terrain, tiles):
    """Whether a group of rooms' tiles agree with the terrain's tiles under them, both drawn as the map
    draws them, a yard a pixel: over the terrain's something (not nothing, nor a part left out) less than
    BEYOND of the rooms' something, else their brightness correlated LIKE or better and differing DIFF
    or less on average. A tile not among the files whole: no telling (kept)."""
    import numpy as np
    from PIL import Image
    xs = [t[1] + s * math.hypot(t[3], t[4]) / 2 for t in tiles for s in (-1, 1)]
    ys = [t[2] + s * math.hypot(t[3], t[4]) / 2 for t in tiles for s in (-1, 1)]
    x0, x1, y0, y1 = min(xs), max(xs), min(ys), max(ys)
    w, h = int(math.ceil(y1 - y0)) + 1, int(math.ceil(x1 - x0)) + 1

    def picture(fid):
        p = os.path.join(files, str(fid))
        if not os.path.exists(p) or os.path.getsize(p) <= 64:
            return None
        try:
            return Image.open(p).convert('RGBA')
        except Exception:
            return None

    rooms = Image.new('RGBA', (w, h), (0, 0, 0, 0))
    for tf, x, y, sw, sh, ang, _, _, _ in tiles:
        im = picture(tf)
        if im is None:
            return True
        im = im.resize((max(1, int(round(sw))), max(1, int(round(sh))))).rotate(ang, expand=True, resample=Image.BILINEAR)
        rooms.paste(im, (int(round(y1 - y - im.width / 2)), int(round(x1 - x - im.height / 2))), im)
    ground = Image.new('RGBA', (w, h), (0, 0, 0, 0))
    side = int(round(ADT))
    for tf, x, y, mask in terrain:
        if x - ADT > x1 or x < x0 or y - ADT > y1 or y < y0:
            continue
        im = picture(tf)
        if im is None:
            return True
        im = im.resize((side, side))
        if mask is not None:
            m16 = Image.new('L', (16, 16), 0)
            m16.putdata([255 if v else 0 for v in mask])
            im.putalpha(m16.resize((side, side), Image.NEAREST))
        ground.paste(im, (int(round(y1 - y)), int(round(x1 - x))), im)
    r, g = np.asarray(rooms).astype(np.float32), np.asarray(ground).astype(np.float32)

    def something(a):
        rgb = a[..., :3]
        mx, mn, av = rgb.max(axis=2), rgb.min(axis=2), rgb.mean(axis=2)
        return (a[..., 3] > 200) & ~(((mx - mn <= 12) & (av >= 90) & (av <= 140)) | (mx <= 16))

    sr, sg = something(r), something(g)
    both = sr & sg
    if not sr.any() or both.sum() < BEYOND * sr.sum():
        return True
    a, b = r[..., :3][both].mean(axis=1), g[..., :3][both].mean(axis=1)
    a, b = a - a.mean(), b - b.mean()
    like = float((a * b).sum() / math.sqrt(float((a * a).sum() * (b * b).sum()) + 1e-9))
    diff = float(np.abs(r[..., :3][both] - g[..., :3][both]).mean())
    return like >= LIKE and diff <= DIFF


def build(files, mmt_csv, map_csv, need=None):
    maps = dungeons(map_csv)
    tiles_of = defaultdict(list)
    for r in csv.DictReader(open(mmt_csv)):
        tiles_of[int(r['WMOID'])].append((int(r['GroupNum']), int(r['BlockX']), int(r['BlockY']), int(r['FileDataID'])))
    if need == 'wdt':
        return sorted(m[0] for m in maps.values())
    wanted, out = set(), {}
    for mid, (wdt, name, raid) in sorted(maps.items()):
        if mid in DRAWN:
            continue
        b = read(files, wdt)
        if not b:
            continue
        adts = wdt_tiles(b)
        if need == 'obj0':
            wanted.update(t['obj0'] for t in adts if t['obj0'])
            continue
        if need == 'terrain':
            wanted.update(t['minimap'] for t in adts if t['minimap'])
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
        # the map: terrain tiles (where they show something), then the WMOs' tiles
        some = cells(files, adts)
        void = sum(1 for mask in some.values() for v in mask if not v) / (256 * len(some)) if some else 0
        terrain, has = [], {(t['x'], t['y']) for t in adts if t['minimap']}
        for t in adts:
            mask = some.get((t['x'], t['y']))
            if not t['minimap'] or (mask is not None and not any(mask)):
                continue
            terrain.append((t['minimap'], T - t['y'] * ADT, T - t['x'] * ADT, mask))

        def on_terrain(x, y):
            """Whether the terrain's tiles show the place at x, y (not nothing, nor flat colour)."""
            tx, ty = int((T - y) // ADT), int((T - x) // ADT)
            mask = some.get((tx, ty))
            if mask is None:
                return (tx, ty) in has
            r = min(15, max(0, int(((T - x) - ty * ADT) // CH)))
            c = min(15, max(0, int(((T - y) - tx * ADT) // CH)))
            return mask[r * 16 + c] == 2

        wtiles, boxes, outdoor, group_of = [], [], [0, 0], []
        for uid, p in places.items():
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
                if g >= len(r['groups']) or r['groups'][g] is None:
                    continue
                hb = read(files, tf)
                if not hb or hb[:4] != b'BLP2':
                    continue
                w, h = struct.unpack_from('<II', hb, 12)
                bb = r['groups'][g]
                lw, lh = w / 2, h / 2
                cx, cy = bb[0] + BLOCK * bx + lw / 2, bb[1] + BLOCK * by + lh / 2
                c = apply(m, (cx, cy, (bb[2] + bb[5]) / 2))
                if bb[6]:
                    # (an outdoor group's tile: left out where the terrain's tiles show it already)
                    if on_terrain(W[0] + sc * c[0], W[1] + sc * c[1]):
                        outdoor[0] += 1
                        continue
                    outdoor[1] += 1
                zs = [W[2] + sc * apply(m, (x, y, z))[2] for x in (bb[0], bb[3]) for y in (bb[1], bb[4]) for z in (bb[2], bb[5])]
                wtiles.append((tf, W[0] + sc * c[0], W[1] + sc * c[1], lw * sc, lh * sc, ang, min(zs), max(zs), bb[6]))
                group_of.append((uid, g))
        checked = None
        if mid in CHECKED and wtiles:
            wtiles, checked = agreeing(files, terrain, wtiles, group_of)
        if not (wtiles or terrain):
            continue
        out[mid] = {'name': name, 'raid': raid, 'terrain': terrain, 'wmo': sorted(wtiles, key=lambda t: (t[6], t[0])),
                    'checked': checked,
                    'placed': boxes, 'outdoor': outdoor, 'void': void}
    return sorted(wanted) if need else out


def clusters(items, link=500):
    """Items (x0, y0, x1, y1, weight, z0, z1: None for terrain) grouped where they lie less than `link`
    yards apart: each group's box, weight, rooms (how many) and their lowest and highest z."""
    n = len(items)
    parent = list(range(n))

    def find(a):
        while parent[a] != a:
            parent[a] = parent[parent[a]]
            a = parent[a]
        return a

    order = sorted(range(n), key=lambda i: items[i][0])
    for k, i in enumerate(order):
        for j in order[k + 1:]:
            if items[j][0] - items[i][2] > link:
                break
            a, b = items[i], items[j]
            gx = max(0, max(a[0], b[0]) - min(a[2], b[2]))
            gy = max(0, max(a[1], b[1]) - min(a[3], b[3]))
            if math.hypot(gx, gy) < link:
                parent[find(i)] = find(j)
    groups = defaultdict(list)
    for i in range(n):
        groups[find(i)].append(items[i])
    out = []
    for g in groups.values():
        zs = [z for it in g if it[5] is not None for z in it[5:7]]
        out.append({'box': (min(it[0] for it in g), min(it[1] for it in g), max(it[2] for it in g), max(it[3] for it in g)),
                    'w': sum(it[4] for it in g), 'rooms': sum(1 for it in g if it[5] is not None),
                    'z': (min(zs), max(zs)) if zs else None})
    return out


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


def outdoor_first(m):
    """A map made where its terrain shows something (half or more of its terrain's tiles the minimap's
    nothing: its rooms are caves and houses in it), or of few rooms: its terrain is its map."""
    return m['void'] >= 0.5 or len(m['wmo']) < 10


def room_item(t, weight=None):
    _, x, y, sw, sh, _, z0, z1, _ = t
    r = math.hypot(sw, sh) / 2
    return (x - r, y - r, x + r, y + r, sw * sh / CH / CH if weight is None else weight, z0, z1)


def areas(m):
    """The parts of the map shown, each a floor of its own (the first the dungeon's own, the others named
    by which way they are from it):
    - a map made where its terrain shows something: where it has something - its terrain's tiles (what
      of them shows something) and its rooms' - grouped where they lie apart, the heaviest first (by
      their chunks' worth), small ones apart from it left out;
    - a map of few rooms: all its terrain;
    - else where its rooms are, grouped where they lie apart, the most rooms first; small groups apart
      from it left out.
    A part of few rooms: their heights widened (its terrain's are its own)."""
    tiles = m['wmo']
    pad = 0.06
    if m['void'] >= 0.5:
        items = [room_item(t) for t in tiles]
        items += [shown_box(x, y, mask) + (256 if mask is None else mask.count(2), None, None)
                  for _, x, y, mask in m['terrain'] if shown_box(x, y, mask)]
        cs = sorted(clusters(items), key=lambda c: -c['w'])
        keep = [c for c in cs if c is cs[0] or c['w'] >= max(150, 0.05 * cs[0]['w']) or c['rooms'] >= max(20, 0.15 * len(tiles))]
    elif len(tiles) < 10:
        if not m['terrain']:
            return []
        pts = [shown_box(x, y, None) for _, x, y, _ in m['terrain']]
        zs = [z for t in tiles for z in t[6:8]]
        keep = [{'box': (min(p[0] for p in pts), min(p[1] for p in pts), max(p[2] for p in pts), max(p[3] for p in pts)),
                 'z': (min(zs), max(zs)) if zs else None, 'rooms': len(tiles)}]
        pad = 0
    else:
        cs = sorted(clusters([room_item(t, 1) for t in tiles]), key=lambda c: -c['rooms'])
        keep = [c for c in cs if c is cs[0] or c['rooms'] >= max(20, 0.15 * len(tiles))]
    out, names = [], set()
    mx, my = (keep[0]['box'][0] + keep[0]['box'][2]) / 2, (keep[0]['box'][1] + keep[0]['box'][3]) / 2
    for i, c in enumerate(keep):
        name = None
        if i > 0:
            cx, cy = (c['box'][0] + c['box'][2]) / 2, (c['box'][1] + c['box'][3]) / 2
            way = WAYS[int(round(math.degrees(math.atan2(cy - my, cx - mx)) / 45)) % 8]
            name, k = way, 1
            while name in names:
                k += 1
                name = '%s %d' % (way, k)
            names.add(name)
        z = c['z']
        if z and c['rooms'] < 10:
            z = (z[0] - 100, z[1] + 100)
        out.append({'box': widen(*c['box'], pad=pad), 'z': z, 'name': name})
    return out


def num(v):
    s = ('%.1f' % v).rstrip('0').rstrip('.')
    return '0' if s in ('-0', '') else s


def lua(maps):
    out = ['-- GENERATED by tools/dungeon_tiles.py from the game\'s own files and tables - do not edit.',
           '-- WoW Forever\'s own dungeons: the game\'s minimap tiles where they lie in the dungeon\'s world (yards: x',
           '-- north, y west). a: its parts, a floor each (x0, y0, x1, y1, its rooms\' lowest and highest z, and',
           '-- which way it is from the first, the dungeon\'s own); t: terrain tiles, by three: texture, north and',
           '-- west edge (533.33 yards a side); c: of those that show something only in part (by their number in',
           '-- t), the rectangles that do, in 16ths of the tile (column, row from the north-west, column and row',
           '-- after); w: tiles of its buildings and caves, by eight: texture, middle x,',
           '-- y, size across and up (yards), turn (degrees, anticlockwise), the room\'s lowest and highest point',
           '-- (z). Lowest rooms first. n: its name (raid: a raid), for one the places\' list hasn\'t yet. o: its',
           '-- terrain is its map (its rooms are caves and houses in it, or few). g: the rooms (by their number in',
           '-- w) of outdoor groups (where the terrain shows nothing): shown outdoors too.',
           'local _, ns = ...',
           'ns.DungeonTiles = {']
    for mid, m in sorted(maps.items()):
        parts = areas(m)
        out.append('  [%d] = { -- %s' % (mid, m['name']))
        out.append('    n = "%s",%s%s' % (m['name'].replace('"', '\\"'), ' raid = true,' if m['raid'] else '',
                                          ' o = true,' if outdoor_first(m) else ''))
        a = []
        for p in parts:
            v = [num(c) for c in p['box']]
            v += [num(c) for c in p['z']] if p['z'] else ['nil', 'nil']
            if p['name']:
                v.append('"%s"' % p['name'])
            a.append('{ %s }' % ', '.join(v))
        out.append('    a = { %s },' % ', '.join(a))
        t, cut = [], []
        for tf, x, y, mask in m['terrain']:
            # (only the tiles near a part shown)
            if any(x - ADT < p['box'][2] and x > p['box'][0] and y - ADT < p['box'][3] and y > p['box'][1] for p in parts):
                t += [str(tf), num(x), num(y)]
                if mask is not None and not all(mask):
                    cut.append('      [%d] = { %s },' % (len(t) // 3, ', '.join(str(v) for q in rects(mask) for v in q)))
        out.append('    t = { %s },' % ', '.join(t))
        if cut:
            out.append('    c = {')
            out += cut
            out.append('    },')
        w = []
        g = []
        for tf, x, y, sw, sh, ang, z0, z1, out_ in m['wmo']:
            w.append(', '.join([str(tf), num(x), num(y), num(sw), num(sh), num(ang), num(z0), num(z1)]))
            if out_:
                g.append(str(len(w)))
        out.append('    w = {')
        for i in range(0, len(w), 4):
            out.append('      ' + ', '.join(w[i:i + 4]) + ',')
        out.append('    },')
        if g:
            out.append('    g = { %s },' % ', '.join(g))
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
        print(mid, m['name'], len(m['terrain']), 'terrain (%d in part),' % sum(1 for t in m['terrain'] if t[3] and not all(t[3])),
              len(m['wmo']), 'tiles (outdoor: %d left out, %d kept),' % tuple(m['outdoor']),
              len(areas(m)), 'part(s)' + (', rooms checked: %d groups kept, %d left out' % m['checked'] if m.get('checked') else ''),
              file=sys.stderr)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
