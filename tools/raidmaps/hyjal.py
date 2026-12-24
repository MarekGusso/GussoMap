"""Hyjal Summit, the summit: its ground, rock, snow, water, trees and buildings, seen from above. hyjal.py [width] [out.png]"""
from base import *
from art import *
import sys, time
W = int(sys.argv[1]) if len(sys.argv) > 1 else 2048
out = sys.argv[2] if len(sys.argv) > 2 else 'hyjal.png'
t0 = time.time()
def tick(s): print('%5.1f %s' % (time.time() - t0, s))
V = View(-5868, 3617, -4488, 5687, W); H = V.H; k = V.k; S = W / 1024      # S: how many times the 1024-wide drawing
print(W, H, 'px/yd %.3f' % k)
g = np.load('x_hyjal/ground.npz'); w = np.load('x_hyjal/wmo.npz'); info = json.load(open('x_hyjal/info.json')); pj = json.load(open('x_hyjal/props.json'))
Z = terrain(V, g); Zf = np.nan_to_num(Z, nan=float(np.nanmin(Z))).astype(np.float32); tick('terrain')
r_, c_ = np.mgrid[0:H, 0:W]; X, Y = V.world(c_ + .5, r_ + .5); X, Y = X.astype(np.float32), Y.astype(np.float32)
# what the ground is made of
tj = json.load(open('x_hyjal/ground_tex.json')); top = np.asarray(Image.open('x_hyjal/top.png'))
def sample(a, soft=0):
    mx, my = ((tj['y1'] - Y) / tj['st'] - .5).astype(np.float32), ((tj['x1'] - X) / tj['st'] - .5).astype(np.float32)
    return cv2.remap(a, mx, my, cv2.INTER_LINEAR if soft else cv2.INTER_NEAREST, borderMode=cv2.BORDER_CONSTANT, borderValue=0)
def cover(ids, s=1.2):
    """how much of a kind of ground is here, softly"""
    m = np.isin(top, ids).astype(np.float32); m = cv2.GaussianBlur(m, (0, 0), s / tj['st']); return sample(m, 1)
rock, snow, grass, leaf, cob, ice, bed = cover([1], 1.6), cover([2], 1.6), cover([6], 1.4), cover([7], 1.4), cover([9], 1.0), cover([24, 25], 1.4), cover([8], 1.4)
tick('ground kinds')
# buildings: seen from above
v, t, gi = w['v'], w['t'], w['g']
nrm = np.cross(v[t[:, 1]] - v[t[:, 0]], v[t[:, 2]] - v[t[:, 0]]); nl = np.maximum(np.linalg.norm(nrm, axis=1), 1e-9); nrm = nrm / nl[:, None]
wid = np.array([x['wmo'] for x in info['groups']]); skip = np.isin(wid, [7660554, 7377922, 7385605, 1719973])      # (1719973: walls nobody sees, round where you may go)
for q in (46, 47): skip[q] = False      # the Rootspire's top, and the way down in it
# where you may go: inside those walls
RING = [(-5118, 5143), (-4981, 5143), (-4851, 5160), (-4742, 5175), (-4613, 5215), (-4484, 5215), (-4465, 5197), (-4465, 4916), (-4384, 4823), (-4323, 4836), (-4323, 4562), (-4425, 4450), (-4527, 4357), (-4571, 4231), (-4556, 4097),
    (-4558, 3958), (-4670, 3866), (-4780, 3793), (-4906, 3793), (-5006, 3734), (-5133, 3735), (-5196, 3747), (-5237, 3831), (-5277, 3958), (-5390, 4085), (-5460, 4163), (-5515, 4266), (-5541, 4387), (-5577, 4520), (-5603, 4655),
    (-5709, 4784), (-5816, 4869), (-5890, 4958), (-5892, 5080), (-5892, 5215), (-5853, 5346), (-5741, 5420), (-5629, 5489), (-5519, 5571), (-5430, 5441), (-5430, 5316), (-5452, 5259), (-5389, 5226), (-5319, 5216), (-5253, 5180), (-5188, 5144)]
allow = np.zeros((H, W), np.uint8); cv2.fillPoly(allow, [np.array([[float(a) for a in V.px(x, y)] for x, y in RING]).round().astype(np.int32)], 1)
allow |= ((X > -5110) & (X < -4985) & (Y > 5100) & (Y < 5205)).astype(np.uint8)      # (the way in)
allow = ndi.binary_dilation(allow > 0, iterations=max(1, int(5 * k)))
use = (nrm[:, 2] > 0.02) & ~skip[gi] & ~((gi == 47) & (v[t][..., 2].max(1) < 1088))
tid = np.nonzero(use)[0].astype(np.int32)
zb, ib = rast(V, v, t[use], tid)
bz = np.where(ib >= 0, zb, np.nan)
high = blur(Zf, 14 * k) > 1015
spire = np.hypot(X + 5050.5, Y - 4870) < 33
B = (ib >= 0) & (np.nan_to_num(bz, nan=-1e9) > Zf + .4) & high & allow
B |= (ib >= 0) & spire & np.isin(gi[np.maximum(ib, 0)], (46, 47)) & (np.hypot(X + 5050.5, Y - 4870) < 30.6)
lb_, nb_ = ndi.label(ndi.binary_closing(B, iterations=2)); ab_ = np.bincount(lb_.ravel()) / k ** 2; sl_ = ndi.find_objects(lb_)
for q, o in enumerate(sl_, 1):      # (slivers: walls seen edge on, ropes)
    e1, e2 = (o[0].stop - o[0].start) / k, (o[1].stop - o[1].start) / k
    if ab_[q] < 22 or ab_[q] < .16 * e1 * e2 and min(e1, e2) > 3 or min(e1, e2) < 2.2: B[o] &= lb_[o] != q
tick('buildings')
# water: the ground under the level
wat = g['water']; lev = np.full((H, W), np.nan, np.float32); cell = 25 / 6
sel = (wat[:, 0] > V.x0) & (wat[:, 0] < V.x1 + cell) & (wat[:, 1] > V.y0) & (wat[:, 1] < V.y1 + cell) & (wat[:, 2] > 1060)
for x, y, z, lt in wat[sel]:
    a, b = V.px(x, y); e = cell * k
    r0, r1, c0, c1 = int(b - e * .9), int(b + e * 1.9) + 1, int(a - e * .9), int(a + e * 1.9) + 1
    r0, c0 = max(r0, 0), max(c0, 0); sub = lev[r0:r1, c0:c1]; sub[...] = np.where(np.isnan(sub), z, np.maximum(sub, z))
depth = np.nan_to_num(lev, nan=-9999) - blur(Zf, .8 * k); watr = (depth > 0.05) & allow
tick('water')
# where you can go
zs = blur(Zf, 2.2 * k); gy, gx = np.gradient(zs, 1 / k); slope = np.hypot(gx, gy)
soft = high & (slope < .66) & (blur(rock, 3.5 * k) < .45) & np.isfinite(Z)
Bz = ndi.binary_closing(B, iterations=max(1, int(1.2 * k)))
soft |= ndi.binary_dilation(Bz, iterations=int(2 * k) + 1) & (slope < 1.3)
soft |= watr
soft = ndi.binary_opening(soft, structure=np.ones((3, 3)), iterations=max(1, int(2.2 * k)))
lab, n = ndi.label(soft); keep = np.zeros(n + 1, bool)
for x, y in [(-5046, 4800), (-4703, 4662), (-5046, 4530), (-5057, 4181), (-5033, 3871), (-5316, 5003), (-5618, 5138), (-5552, 5327), (-5040, 5100), (-5050, 4330), (-5300, 4600)]:
    c, r = (int(q) for q in V.px(x, y)); keep[lab[r, c]] = True
area = np.bincount(lab.ravel(), minlength=n + 1) / k ** 2
keep |= (area > 700) & (np.bincount(lab.ravel(), weights=watr.ravel(), minlength=n + 1) / np.maximum(np.bincount(lab.ravel(), minlength=n + 1), 1) > .4)
keep[0] = False
land = keep[lab] & allow
land = ndi.binary_closing(land, structure=np.ones((3, 3)), iterations=max(1, int(3.5 * k)))
hol, nh = ndi.label(~land); ha = np.bincount(hol.ravel()) / k ** 2; land |= (ha < 260)[hol] & (hol > 0)
pit = ndi.binary_fill_holes(~np.isfinite(Z) & (np.hypot(X + 4783, Y - 4545) < 90)); ring = ~np.isfinite(Z) & (np.hypot(X + 5050, Y - 4870) < 45)
land |= ring
tick('land')
L = smooth_mask(land & ~pit, 1.7 * k, .9 * S, 5); PIT = smooth_mask(pit, 1.6 * k)
WAT = smooth_mask(watr & land, 1.1 * k) * L
D = dist(L)
np.savez_compressed('hyjal_masks.npz', land=land, watr=watr, B=B, pit=pit)
# --- the drawing
pap = paper(H, W, 21, S); img = pap.copy(); lum = (pap.mean(2) / blur(pap.mean(2), 40 * S))
# the mountains round it: the ground's own shape in sepia, fading into the paper
hz = blur(Zf, 1.6 * k); hy_, hx_ = np.gradient(hz, 1 / k); sl = np.hypot(hx_, hy_)
sh = (hx_ * .55 + hy_ * .55 + 1.0) / np.sqrt(1 + sl ** 2)              # light from the north-west
hz2 = blur(Zf, 6 * k); y2, x2 = np.gradient(hz2, 1 / k); sh2 = (x2 * .55 + y2 * .55 + 1.0) / np.sqrt(1 + x2 ** 2 + y2 ** 2)
rel = np.clip(.62 * sh + .5 * sh2, 0, 1.7)
inside = (Zf > 1000) & np.isfinite(Z)
edge = blur(ndi.binary_erosion(inside, iterations=int(10 * k)).astype(np.float32), 16 * k)
fade = np.clip(1.25 - D / k / 150, 0, 1) ** 1.2 * edge
da = cv2.distanceTransform((~allow).astype(np.uint8), cv2.DIST_L2, 5) / k; fade = fade * np.clip(1.12 - (da + 14 * noise(H, W, 40 * S, 91, 3)) / 105, 0, 1)
mount = mix(np.broadcast_to(np.array((64, 42, 22), np.float32), img.shape).copy(), (214, 184, 130), np.clip((rel - .12) / 1.05, 0, 1))
img = mix(img, mount * lum[..., None], fade * .82)
# ink in the clefts between the rocks
lap = blur(Zf, .9 * k) - blur(Zf, 3.2 * k); cre = np.clip(-lap / 1.5 - .25, 0, 1)
img = ink(img, blur(cre, .5 * S) * fade, (50, 31, 14), .8)
tick('mountains')
# the land: a wash for each kind of ground
def wash(c): return np.broadcast_to(np.array(c, np.float32), img.shape).copy()
la = wash((150, 124, 78))
la = mix(la, (104, 122, 60), grass * .95 + leaf * .7)
la = mix(la, (78, 98, 46), leaf * .75)
la = mix(la, (134, 116, 84), rock * .85)
la = mix(la, (196, 172, 124), cob * .95)
la = mix(la, (214, 218, 214), snow)
la = mix(la, (150, 188, 202), ice)
sn = blur(((snow + bed * .6 + ice) > .4).astype(np.float32), 30 * k)
bare = np.clip(1 - rock - snow - grass - leaf - cob - ice - bed, 0, 1)
la = mix(la, (176, 160, 128), bare * np.clip(sn * 1.4, 0, 1))
# (the wash runs a little, darker where it stops)
la = .55 * la + .45 * blur(la, 3.2 * k)
v1, v2 = noise(H, W, 46 * S, 31, 4), noise(H, W, 15 * S, 37, 4)
la *= (1 + .07 * v1 + .045 * v2)[..., None]
la *= np.clip(.80 + .22 * sh + .0 * sh2, .62, 1.16)[..., None]
la *= lum[..., None] ** 1.3
# (a rim of light inside the edge, then shade)
la = mix(la, (222, 198, 146), np.exp(-np.clip(-D, 0, None) / (2.2 * S)) * .25)
la *= (1 - .30 * np.exp(-np.clip(-D, 0, None) / (5.5 * S)))[..., None]
# the river
sea = wash((92, 134, 148)); sea = mix(sea, (62, 100, 122), np.clip(depth / 14, 0, 1)); sea = mix(sea, (176, 206, 212), np.clip(sn * 1.2, 0, 1) * .45)
dw = dist(WAT); sea = mix(sea, (190, 214, 208), np.exp(-np.abs(-dw - 3.2 * S) / (.75 * S)) * .5)
sea *= (1 + .05 * v2)[..., None]; sea *= lum[..., None]
la = mix(la, sea, WAT)
la = ink(la, np.exp(-(dw / (.85 * S)) ** 2), (44, 52, 52), .75)
# falls: where the level steps down
lv = np.nan_to_num(lev, nan=0); lo_ = -cv2.dilate(-np.where(np.isnan(lev), 1e9, lev).astype(np.float32), np.ones((int(9 * k) | 1,) * 2)); hi_ = cv2.dilate(lv, np.ones((int(9 * k) | 1,) * 2))
fall = blur(((hi_ - lo_ > 6) & (lo_ < 1e8) & watr).astype(np.float32), 1.2 * k) * WAT
la = mix(la, (236, 242, 240), fall * (.55 + .45 * np.clip(noise(H, W, 5 * S, 77, 2) * 1.6, -1, 1)))
img = mix(img, la, L)
# the edge in ink, a shadow outside it
img = img * (1 - .42 * np.exp(-np.clip(D, 0, None) / (6.5 * S)) * (1 - L))[..., None]
wob = 1 + .35 * noise(H, W, 30 * S, 41, 3)
img = ink(img, np.exp(-(D / (1.25 * S * wob)) ** 2), (46, 28, 12), .95)
tick('land drawn')
# the pit down to the Undergrove
dp = dist(PIT); img = mix(img, (26, 18, 12), PIT * np.clip(.55 + -dp / (22 * S), 0, .97)); img = ink(img, np.exp(-(dp / (1.4 * S)) ** 2), (40, 24, 10), .95)
# buildings: stone from above, their edges in ink
bm = smooth_mask(B, .35 * k)
bzf = np.where(ib >= 0, zb, Zf).astype(np.float32); by, bx = np.gradient(blur(bzf, .35 * k), 1 / k)
nzp = np.where(ib >= 0, nrm[np.maximum(ib, 0)][..., 2], 1).astype(np.float32); nxp = np.where(ib >= 0, nrm[np.maximum(ib, 0)][..., 0], 0).astype(np.float32); nyp = np.where(ib >= 0, nrm[np.maximum(ib, 0)][..., 1], 0).astype(np.float32)
lit = np.clip(.60 + .34 * nzp + .30 * (nxp * .6 + nyp * .6), .35, 1.15)
st = wash((186, 160, 118)) * lit[..., None]; st = mix(st, (222, 200, 158), np.clip((bzf - Zf) / 70, 0, 1) * .5)
step = np.maximum(np.abs(bzf - cv2.erode(bzf, np.ones((3, 3)))), 0); edges = np.clip((step - 1.4) / 3.2, 0, 1)
gn = np.stack([nxp, nyp, nzp], -1); fold = np.zeros((H, W), np.float32)
for dy, dx in ((0, 1), (1, 0)):
    q = np.roll(gn, (dy, dx), (0, 1)); fold = np.maximum(fold, 1 - (gn * q).sum(-1))
deep = np.clip((1189 - bzf) / 70, 0, 1) * spire; st *= (1 - .72 * deep)[..., None]
st = ink(st, np.clip(blur(edges, .45 * S) * 1.5 + blur(np.clip(fold * 2.2, 0, 1), .4 * S) * .55, 0, 1), (52, 34, 18), .85)
st *= lum[..., None]
shd = blur(np.roll(bm, (int(3 * S), int(3 * S)), (0, 1)), 1.6 * S); img = img * (1 - .45 * shd * (1 - bm))[..., None]
img = mix(img, st, bm); db = dist(bm); img = ink(img, np.exp(-(db / (.95 * S)) ** 2), (48, 30, 14), .9)
tick('buildings drawn')
# trees
size = pj['size']; rng = np.random.RandomState(9); tr = []
for f, x, y, z, rot, sc in pj['props']:
    s = size.get(str(f))
    if not s or z < 1000: continue
    wd, ht = max(s[3] - s[0], s[4] - s[1]) * sc, (s[5] - s[2]) * sc
    if ht < 27 or wd > 64 or wd < 7 or ht / wd < .85: continue
    a, b = V.px(x, y)
    if not (0 <= a < W and 0 <= b < H): continue
    tr.append((float(b), float(a), wd, ht, float(sn[int(b), int(a)]), float(fade[int(b), int(a)]), bool(land[int(b), int(a)])))
tr.sort()
AA = 3; lay = np.zeros((H, W, 3), np.float32); al = np.zeros((H, W), np.float32)
for b, a, wd, ht, cold, fd, on in tr:
    if not on and fd < .25: continue
    r = np.clip(wd * .30, 5.5, 11.5) * k * (1 if on else .85); n = int(r * 3.4) * 2 + 1; c = n * AA // 2; q = r * AA
    T, I, M_ = np.zeros((n * AA, n * AA), np.float32), np.zeros((n * AA, n * AA), np.float32), np.zeros((n * AA, n * AA), np.float32)
    if cold > .35:       # a fir: three boughs
        for i, (yy, ww) in enumerate(((.95, .82), (.15, .66), (-.62, .46))):
            p = np.array([(c - q * ww, c + q * yy), (c + q * ww, c + q * yy), (c, c + q * (yy - 1.15))], np.int32)
            cv2.fillPoly(M_, [p], 1.); cv2.polylines(I, [p], True, 1., max(1, int(.10 * q)))
        col, colt = (118, 140, 128), (204, 214, 208)
    else:                # a crown of leaves
        an = np.linspace(0, 2 * np.pi, 13)[:-1] + rng.uniform(0, 1)
        for u in an: cv2.circle(M_, (int(c + np.cos(u) * q * .66), int(c + np.sin(u) * q * .66)), int(q * .40), 1., -1)
        cv2.circle(M_, (c, c), int(q * .8), 1., -1); er = cv2.erode(M_, np.ones((3, 3)), iterations=max(1, int(.07 * q))); I = M_ - er
        for u in rng.uniform(0, 2 * np.pi, 4): cv2.ellipse(I, (int(c + np.cos(u) * q * .35), int(c + np.sin(u) * q * .35)), (int(q * .3), int(q * .3)), 0, 200, 330, .7, max(1, int(.06 * q)))
        col, colt = ((86, 108, 48), (142, 156, 78)) if on else ((112, 98, 58), (160, 138, 88))
    yy, xx = np.mgrid[0:n * AA, 0:n * AA].astype(np.float32); li = np.clip(.5 - ((xx - c) + (yy - c)) / (3.2 * q), 0, 1)
    M_, I, li = (cv2.resize(m, (n, n), interpolation=cv2.INTER_AREA) for m in (M_, I, li))
    tile = mix(np.broadcast_to(np.array(col, np.float32), (n, n, 3)).copy(), colt, li); tile = mix(tile, (44, 30, 14), I * .9)
    y0, x0 = int(round(b)) - n // 2, int(round(a)) - n // 2
    if y0 < 0 or x0 < 0 or y0 + n > H or x0 + n > W: continue
    so = int(2.2 * S); sm = blur(np.pad(M_, so * 2), .9 * S)[so * 2 - so:so * 2 - so + n, so * 2 - so:so * 2 - so + n]
    op = 1. if on else fd * .8
    img[y0:y0 + n, x0:x0 + n] *= (1 - .32 * sm * (1 - M_) * op)[..., None]
    img[y0:y0 + n, x0:x0 + n] = mix(img[y0:y0 + n, x0:x0 + n], tile * lum[y0:y0 + n, x0:x0 + n][..., None], M_ * op)
print(len(tr), 'trees'); tick('trees')
img = worn(img, 21, S)
Image.fromarray(img.clip(0, 255).astype(np.uint8)).save(out); tick('saved')
json.dump(dict(x0=V.x0, y0=V.y0, x1=V.x1, y1=V.y1), open(out[:-4] + '.json', 'w'))
