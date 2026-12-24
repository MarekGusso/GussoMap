"""The Barrow Deeps: barrow.py [width] 1|2 (the caves; the prison and the Shadow Expanse)"""
from cave import *
import sys
W = int(sys.argv[1]) if len(sys.argv) > 1 else 2048; which = sys.argv[2] if len(sys.argv) > 2 else '1'
M = load('barrow')
P = {(12, 116): (150, 129, 98), (106, 104, 118, 121, 123, 108, 113, 110, 111, 117, 124): (128, 107, 78), 25: (178, 160, 122),
     82: (126, 118, 70), 128: (170, 158, 96), (83, 84, 85, 86): (120, 116, 66), 45: (166, 146, 104), (40, 41): (174, 156, 118), 1: (196, 186, 154), 81: (170, 160, 120),
     (69, 71, 131, 139, 64, 70, 13): (142, 114, 78), 60: (138, 104, 62), 65: (164, 132, 84), 66: (112, 100, 58), 32: (136, 104, 68), (34, 22, 21, 20, 19): (116, 90, 58), 68: (128, 104, 78), (36, 37, 38, 11, 134): (110, 86, 56), (67, 6, 8): (120, 90, 58),
     90: (188, 180, 200), 91: (196, 200, 212), (77, 76): (214, 224, 226), 75: (176, 194, 202), 92: (136, 190, 208), 93: (112, 156, 176), (79, 94, 89, 78): (134, 142, 152), 18: (120, 116, 134), 43: (156, 92, 190), 96: (108, 128, 138), 47: (178, 172, 150),
     55: (184, 154, 112), (53, 54, 52, 42): (116, 108, 98), (51, 3): (150, 140, 108), 56: (104, 168, 70), 65535: (140, 118, 84)}
C = palette(P)
G = {x['group']: i for i, x in enumerate(M['info'])}
main = [G[q] for q in (1, 3, 4, 2, 5, 6, 10, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 40)]
def caps(la, q):
    # the great mushrooms' caps: a light on each, gills towards the rim, a few pale spots
    from decor import patch, Pen
    k_ = np.nonzero(np.isin(M['g'], main) & (M['m'] == 128))[0]; tt = M['t'][k_]
    import scipy.sparse as sp; from scipy.sparse.csgraph import connected_components as cc
    # (pieces that share corners, or lie on one another's)
    vv = np.round(M['v'][tt.reshape(-1)] / .5).astype(np.int64); _, inv = np.unique(vv, axis=0, return_inverse=True); inv = inv.reshape(-1, 3); n = inv.max() + 1
    g_ = sp.coo_matrix((np.ones(len(inv) * 2), (np.r_[inv[:, 0], inv[:, 1]], np.r_[inv[:, 1], inv[:, 2]])), (n, n)); _, lab = cc(g_, False); lt = lab[inv[:, 0]]
    rng = np.random.RandomState(5); lay = la.copy(); tops = []
    for u in np.unique(lt):
        p = M['v'][tt[lt == u].reshape(-1)]; c = (p[:, :2].max(0) + p[:, :2].min(0)) / 2; r = float(np.hypot(*(p[:, :2] - c).T).max())
        if r > 9: tops.append((p[:, 2].max(), c[0], c[1], r))
    tops.sort(); print(len(tops), 'caps', [round(t[3]) for t in tops][:30])
    owner = np.full(la.shape[:2], -1, np.int32); r_, c_ = np.mgrid[0:V.H, 0:W]; X, Y = V.world(c_ + .5, r_ + .5)
    for j, (z, x, y, r) in enumerate(tops):
        d = np.hypot(X - x, Y - y); on = (d < r * 1.02) & (q['mat'] == 128) & (np.abs(q['z'] - z) < 26); owner[on] = j
        def paint(rgb, al, c, R, seed=j):
            P = Pen(rgb, al); g2 = np.random.RandomState(seed + 70)
            P.disc(c, R * 1.02, (150, 132, 78)); P.disc(c, R * .93, (172, 154, 92)); P.disc((c[0] - R * .10, c[1] - R * .10), R * .70, (190, 174, 110), .75); P.disc((c[0] - R * .18, c[1] - R * .18), R * .40, (208, 194, 134), .65)
            for a in np.linspace(0, 2 * np.pi, 41)[:-1]:
                a = a + g2.uniform(-.04, .04); P.line([(c[0] + np.cos(a) * R * g2.uniform(.74, .86), c[1] + np.sin(a) * R * g2.uniform(.74, .86)), (c[0] + np.cos(a) * R, c[1] + np.sin(a) * R)], max(1, R * .012), (98, 78, 40), .55)
            for _ in range(int(5 + r / 5)):
                a, b, s_ = g2.uniform(0, 2 * np.pi), g2.uniform(.12, .66), g2.uniform(.045, .10); m_ = P.mask(); cv2.ellipse(m_, (int(c[0] + np.cos(a) * R * b), int(c[1] + np.sin(a) * R * b)), (max(1, int(R * s_)), max(1, int(R * s_ * .8))), np.degrees(a), 0, 360, 255, -1, cv2.LINE_AA); P.lay(m_ / 255., (222, 212, 162), .75)
        t = patch(lay.copy(), V, x, y, r * 1.02, paint); lay = np.where((owner == j)[..., None], t * q['lum'][..., None], lay)
    return lay
def stairs(la, q):
    # the way down to the prison: darker the deeper
    m = (M['g'][q['tri']] == G[1]) & q['mask']; z = q['z']; dp = np.clip((619 - z) / 46, 0, 1); f = 1 - .80 * dp ** .8
    st = np.abs(((z * 1.0) % 5) / 5 - .5) < .16; f = f * np.where(st, .72, 1.)
    return la * np.where(m, f, 1.)[..., None].astype(np.float32)
if which == '1':
    V = View(90, -330, 1270, 0, W); xc, yc, h = 690, 350, 1230; V = View(xc - h / 2, yc - h * .75, xc + h / 2, yc + h * .75, W); print(V.W, V.H, V.k)
    img, q = draw(M, V, main, C, seed=31, decor=lambda la, q: stairs(caps(la, q), q))
elif which == '2':
    low = [G[q] for q in (0, 1, 7, 8, 9, 11, 12, 31, 32, 33, 34, 35, 36, 37, 38, 39)]
    xc, yc, h = 962, -276, 990; V = View(xc - h / 2, yc - h * .75, xc + h / 2, yc + h * .75, W); print(V.W, V.H, V.k)
    def chasm(la, q):
        # the depths under the Shadow Expanse's bridges: dark, far below
        m = (q['z'] < 430) & q['mask']; n = noise(V.H, W, 60 * q['S'], 77, 4); f = (.50 + .07 * n)[..., None]; dk = mix(la * f, (58, 60, 74), np.full(la.shape[:2], .34, np.float32)); return np.where(m[..., None], dk, la).astype(np.float32)
    img, q = draw(M, V, low, C, seed=37, decor=chasm)
img = worn(img, 31 if which == '1' else 37, W / 1024); Image.fromarray(img.clip(0, 255).astype(np.uint8)).save(f'barrow{which}.png')
