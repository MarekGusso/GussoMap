"""the Dreambound Pinnacle, Hyjal's last fight: a platform of roots in the crown of the great tree. pinnacle.py [width]"""
from decor import *
import sys
W = int(sys.argv[1]) if len(sys.argv) > 1 else 2048
M = load('pinnacle'); cx, cy = -4792.6, 14273.7
V = View(cx - 88, cy - 132, cx + 88, cy + 132, W)
P = {(2, 3): (132, 100, 62), (0, 1): (112, 126, 62), (4, 5, 6): (112, 84, 52), 11: (120, 88, 52), 65535: (132, 100, 62), 7: (110, 100, 70)}
r_, c_ = np.mgrid[0:V.H, 0:W]; X, Y = V.world(c_ + .5, r_ + .5); R = np.hypot(X - cx, Y - cy).astype(np.float32)
img, q = draw(M, V, [0], palette(P), seed=59, zlo=300, gap=9, liq=False, drop=lambda M: np.isin(M['m'], (0, 1, 7)))
pap = paper(V.H, W, 59, W / 1024); S = W / 1024
n = noise(V.H, W, 90 * S, 8, 4); fade = np.clip(1.0 - (R + 9 * n - 58) / 44, 0, 1) ** 1.3 * .88
img = mix(pap, img, fade); lum = pap.mean(2) / blur(pap.mean(2), 40 * S)
# the leaves round it
c = M['v'][M['t']].mean(1); rr = np.hypot(c[:, 0] - cx, c[:, 1] - cy); k = np.isin(M['m'], (0, 1)) & (rr > 44) & (rr < 96) & (c[:, 2] > 880); rng = np.random.RandomState(12)
pts = []
for i in rng.permutation(np.nonzero(k)[0]):
    if all((c[i, 0] - u[0]) ** 2 + (c[i, 1] - u[1]) ** 2 > 5.2 ** 2 for u in pts): pts.append((c[i, 0], c[i, 1], c[i, 2]))
pts.sort(key=lambda u: -u[0]); print(len(pts), 'leaves')
lay = img.copy()
for x, y, z in pts:
    a, b = V.px(x, y); lay = crown(lay, lum, float(a), float(b), rng.uniform(5.0, 8.0) * V.k, rng, S)
edge = np.clip(1.0 - (R + 7 * noise(V.H, W, 46 * S, 18, 4) - 64) / 26, 0, 1); edge = edge * edge * (3 - 2 * edge); img = mix(img, lay, edge)
sh = np.exp(-np.clip((R - 47) * V.k, 0, None) / (10 * S)) * (R > 40); img *= (1 - .45 * sh)[..., None]
lum = pap.mean(2) / blur(pap.mean(2), 40 * S); d = patch(img.copy(), V, cx, cy, 48.5, pinnacle); m = np.clip((48.6 - R) * V.k + .5, 0, 1); img = mix(img, d * (lum[..., None] ** 1.2) * (1 + .05 * noise(V.H, W, 40 * S, 3, 4))[..., None], m)
D = (R - 48.5) * V.k; img = ink(img, np.exp(-(D / (1.5 * S)) ** 2), (44, 27, 12), .96)
img = worn(img, 59, S); Image.fromarray(img.clip(0, 255).astype(np.uint8)).save('pinnacle.png'); print(V.x0, V.y0, V.x1, V.y1)
