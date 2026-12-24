from base import *
from art import *
import time

def load(name):
    w = np.load(f'x_{name}/wmo.npz'); info = json.load(open(f'x_{name}/info.json'))['groups']
    v, t = w['v'], w['t']; n = np.cross(v[t[:, 1]] - v[t[:, 0]], v[t[:, 2]] - v[t[:, 0]]); l = np.maximum(np.linalg.norm(n, axis=1), 1e-9)
    return dict(v=v, t=t, g=w['g'], m=w['m'], f=w['f'], n=(n / l[:, None]).astype(np.float32), area=l / 2, liq=w['liq'], info=info)

def draw(M, V, groups, colour, zlo=-1e9, zhi=1e9, top=1e9, keep=None, decor=None, post=None, fine=1., seed=5, water=(92, 134, 148), up=.17, drop=None, stone=(), props=None, clip=None, ground=None, paper_=None, gap=6., liq=True, tone=1.0, seam=None):
    """rooms and caves seen from above: M the model, groups which of its rooms (indices into info), colour(material array) -> rgb"""
    W, H, k, S = V.W, V.H, V.k, V.W / 1024
    t0 = time.time()
    use = np.isin(M['g'], groups) & (M['n'][:, 2] > up)
    cz = M['v'][M['t'], 2]; use &= (cz.max(1) > zlo) & (cz.min(1) < zhi) & (cz.max(1) < top)
    if drop is not None: use &= ~drop(M)
    # what's seen first; what only stops you (no texture of its own) where nothing else is
    seen = use & (M['m'] != 65535); ids = np.nonzero(seen)[0].astype(np.int32)
    z, i = rast(V, M['v'], M['t'][seen], ids)
    bare = use & ~seen
    if bare.any():
        zb_, ib_ = rast(V, M['v'], M['t'][bare], np.nonzero(bare)[0].astype(np.int32)); hole = i < 0; z[hole], i[hole] = zb_[hole], ib_[hole]
    if clip is not None:
        r_, c_ = np.mgrid[0:H, 0:W]; X, Y = V.world(c_ + .5, r_ + .5); no = ~clip(X, Y, z); i[no] = -1
    m = i >= 0
    # small gaps between the pieces closed, crumbs left out
    m2 = ndi.binary_closing(m, structure=np.ones((3, 3)), iterations=max(1, int(1.1 * k)))
    lab, n = ndi.label(m2); ar = np.bincount(lab.ravel()) / k ** 2; m2 &= (ar > 60)[lab]
    if keep is not None:      # only what hangs together with these places
        lab, n = ndi.label(m2); ok = np.zeros(n + 1, bool)
        for x_, y_ in keep:
            a_, b_ = (int(q_) for q_ in V.px(x_, y_)); ok[lab[b_, a_]] = True
        ok[0] = False; m2 = ok[lab]
    hol, nh = ndi.label(~m2); ha = np.bincount(hol.ravel()) / k ** 2; m2 |= (ha < 14)[hol] & (hol > 0)
    # what's under a closed gap: the nearest piece's
    near = ndi.distance_transform_edt(~m, return_distances=False, return_indices=True); ii = i[near[0], near[1]]; zz = z[near[0], near[1]]
    nz, nx, ny = (M['n'][ii, q].astype(np.float32) for q in (2, 0, 1))
    grp = M['g'][ii]
    col = colour(M['m'][ii], M, ii).astype(np.float32)
    # the lines between levels: where one room lies over another
    zmin, zmax = cv2.erode(np.where(m2, zz, 1e6).astype(np.float32), np.ones((3, 3))), cv2.dilate(np.where(m2, zz, -1e6).astype(np.float32), np.ones((3, 3)))
    over = m2 & (zz - zmin > gap) & (zmin > -1e5)                          # (this side the higher)
    L = smooth_mask(m2, .9 * k, .7 * S, seed); D = dist(L)
    pap = paper(H, W, seed, S) if paper_ is None else paper_.copy(); img = pap.copy(); lum = pap.mean(2) / blur(pap.mean(2), 40 * S)
    # the floor's wash
    flat = np.clip((nz - .45) / .4, 0, 1)
    soft = blur(col, .5 * k); wide = blur(np.where(m2[..., None], col, 0), 5 * k) / np.maximum(blur(m2.astype(np.float32), 5 * k), .05)[..., None]
    la = .62 * soft + .38 * wide
    la *= tone
    v1, v2 = noise(H, W, 46 * S, seed + 31, 4), noise(H, W, 14 * S, seed + 37, 4)
    la *= (1 + .08 * v1 + .055 * v2)[..., None]
    # light on what isn't level, the walls in shade
    lit = .74 + .30 * nz + .22 * (nx * .7 + ny * .7); sh = blur(np.clip(lit, .4, 1.2), .35 * k); lv = blur((nz > .86).astype(np.float32), 1.2 * k); sh = sh * (1 - lv) + (.35 * blur(sh, 9 * k) + .65) * lv
    la *= sh[..., None]; la *= (.78 + .22 * blur(flat, .5 * k))[..., None]
    la *= lum[..., None] ** 1.3
    if liq and len(M['liq']):
        q = M['liq'].reshape(-1, 4, 3); q = q[(q[:, :, 2].mean(1) > zlo) & (q[:, :, 2].mean(1) < zhi)]
        if len(q):
            pv = q.reshape(-1, 3).astype(np.float32).copy(); a = np.arange(len(q)) * 4; tt = np.concatenate([np.stack([a, a + 1, a + 2], 1), np.stack([a, a + 2, a + 3], 1)])
            wz, wi = rast(V, pv, tt); dep = np.where(wi >= 0, wz - zz, -1); wm = (dep > .05) & (dep < 60) & m2
            wm = ndi.binary_opening(wm, iterations=1)
            if wm.any():
                WM = smooth_mask(wm, .9 * k) * L; dw = dist(WM)
                sea = np.broadcast_to(np.array(water, np.float32), img.shape).copy(); sea = mix(sea, np.array(water, np.float32) * .72, np.clip(dep / 9, 0, 1)); sea = mix(sea, (196, 220, 218), np.exp(-np.abs(-dw - 2.6 * S) / (.7 * S)) * .55)
                sea *= (1 + .05 * v2)[..., None]; sea *= lum[..., None]; la = mix(la, sea, WM * .92); la = ink(la, np.exp(-(dw / (.8 * S)) ** 2), (40, 46, 48), .8)
    if decor: la = decor(la, dict(V=V, k=k, S=S, z=zz, mat=M['m'][ii], tri=ii, mask=m2, L=L, D=D, lum=lum, nz=nz))
    # steps between levels: a line, and a shade on the lower side
    ov = blur(over.astype(np.float32), .45 * S); low = blur(np.where(m2 & (zmax - zz > gap), 1., 0.).astype(np.float32), 2.6 * S)
    la *= (1 - .50 * np.clip(low * 1.5, 0, 1))[..., None]; la = ink(la, np.clip(ov * 1.7, 0, 1), (46, 29, 13), .92)
    # folds in the stone: thin ink
    gn = np.stack([nx, ny, nz], -1); fold = np.zeros((H, W), np.float32)
    for dy, dx in ((0, 1), (1, 0)): fold = np.maximum(fold, 1 - (gn * np.roll(gn, (dy, dx), (0, 1))).sum(-1))
    level = cv2.erode(nz, np.ones((3, 3))) > .86
    ft = np.clip((np.where(m2 & ~level, fold, 0) - .10) * 2.4, 0, 1); la = ink(la, np.clip(blur(ft, .42 * S) * 1.15, 0, 1), (56, 37, 18), .50)
    # its kinds of floor told apart by a faint line
    mm = M['m'][ii]; same = ((colour(mm, M, ii) - np.roll(colour(mm, M, ii), 1, 1)) ** 2).sum(-1) + ((colour(mm, M, ii) - np.roll(colour(mm, M, ii), 1, 0)) ** 2).sum(-1)
    la = ink(la, blur(((same > 900) & m2).astype(np.float32), .5 * S) * .9, (70, 48, 24), .42)
    # the rim: light, then shade
    la = mix(la, (226, 204, 152), np.exp(-np.clip(-D, 0, None) / (2.0 * S)) * .18); la *= (1 - .36 * np.exp(-np.clip(-D, 0, None) / (6 * S)))[..., None]
    # the rock round it: darker paper, hatched away from it
    halo = np.exp(-np.clip(D, 0, None) / (17 * S)) * (1 - L); img = img * (1 - .50 * halo)[..., None]
    ha = hatch(H, W, D, S, seed); img = ink(img, ha * (1 - L), (60, 40, 20), .55)
    img = mix(img, la, L)
    wob = 1 + .35 * noise(H, W, 30 * S, seed + 41, 3); img = ink(img, np.exp(-(D / (1.35 * S * wob)) ** 2), (44, 27, 12), .96)
    q = dict(mask=m2, z=zz, grp=grp, D=D, L=L, lum=lum, V=V, k=k, S=S, mat=M['m'][ii])
    if post: img = post(img, q)
    return img, q

def hatch(H, W, D, S, seed):
    """short strokes away from the walls into the rock, as old maps of caves have them"""
    gy, gx = np.gradient(blur(D, 3 * S)); rng = np.random.RandomState(seed + 60); out = np.zeros((H, W), np.uint8)
    ys, xs = np.nonzero((D > 1.5 * S) & (D < 4 * S)); n = int(len(ys) / (9.5 * S * S)); SH = 3
    if n == 0: return out.astype(np.float32)
    for j in rng.choice(len(ys), min(n, len(ys)), replace=False):
        y, x = ys[j], xs[j]; a, b = gx[y, x], gy[y, x]; q = np.hypot(a, b)
        if q < .3: continue
        a, b = a / q, b / q; ln = rng.uniform(4, 13) * S; ta = rng.uniform(-.35, .35); a, b = a * np.cos(ta) - b * np.sin(ta), a * np.sin(ta) + b * np.cos(ta); s0 = rng.uniform(0, 2) * S
        p, r = (x + a * s0, y + b * s0), (x + a * (s0 + ln), y + b * (s0 + ln))
        cv2.line(out, (int(p[0] * 2 ** SH), int(p[1] * 2 ** SH)), (int(r[0] * 2 ** SH), int(r[1] * 2 ** SH)), int(rng.uniform(70, 190)), max(1, int(round(.55 * S))), cv2.LINE_AA, SH)
    return blur(out.astype(np.float32) / 255, .35 * S) * np.exp(-np.clip(D, 0, None) / (11 * S)) * 1.5

def palette(d, default=(140, 118, 84)):
    lut = np.zeros((65536, 3), np.float32); lut[:] = default
    for ks, c in d.items():
        for q in (ks if isinstance(ks, tuple) else (ks,)): lut[q] = c
    return lambda m, M, ii: lut[m]
