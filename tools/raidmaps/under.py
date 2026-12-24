"""what lies under Hyjal's summit: under.py <width> under|ante (the Undergrove, the Emerald Antechamber)"""
from cave import *
import sys
W = int(sys.argv[1]) if len(sys.argv) > 1 else 2048; which = sys.argv[2]
M = load('hyjal')
if which == 'under':
    # the Undergrove: a green hollow deep under the summit
    P = {45: (128, 146, 84), 43: (150, 128, 84), 44: (140, 132, 78), 7: (120, 104, 76), 57: (146, 126, 82), (42, 41): (124, 140, 72), (8, 16, 26, 15, 9, 35, 6, 5): (124, 110, 86), (33, 32, 37): (152, 158, 138), 30: (134, 146, 112), 39: (138, 172, 150), 59: (160, 150, 116), 65535: (124, 110, 86)}
    V = View(-5097 - 575, 4164 - 575 * 1.5, -5097 + 575, 4164 + 575 * 1.5, W); G = [1, 2, 4, 5]
    img, q = draw(M, V, G, palette(P, (128, 112, 84)), seed=43, water=(86, 140, 140), zhi=700)
elif which == 'ante':
    from decor import *
    P = {2: (176, 170, 140), 0: (166, 152, 118), 1: (150, 134, 102), (3, 20): (140, 126, 94), (30,): (104, 82, 54), 32: (118, 98, 66), 33: (130, 112, 78), (35,): (122, 96, 62), (9, 10): (142, 124, 82), (13, 14, 15, 11, 5, 12): (134, 138, 82),
         24: (172, 160, 126), 23: (138, 124, 96), 26: (126, 156, 120), 27: (156, 144, 112), 43: (158, 148, 120), 41: (120, 128, 100), 21: (120, 128, 108), 28: (112, 104, 88), 65535: (134, 122, 96)}
    V = View(-5053 - 128, 5010 - 192, -5053 + 128, 5010 + 192, W); G = [45, 47]
    def decor(la, q):
        on = (q['mat'] == 26) & (q['z'] < 1043); m = smooth_mask(on, .5 * q['k']); t = la.copy(); t = patch(t, V, -5048.8, 5029.1, 31.0, seal); return mix(la, t * q['lum'][..., None], m * .92)
    leaves = lambda M: np.isin(M['m'], (36, 37)) | ((M['m'] == 65535) & (M['v'][M['t']][..., 2].max(1) > 1062))
    def leaves(M, f=leaves): c = M['v'][M['t']].mean(1); return f(M) | (np.isin(M['m'], (0, 2)) & (c[:, 0] > -4990) & (c[:, 1] > 4960))
    img, q = draw(M, V, G, palette(P, (128, 112, 84)), seed=47, top=1101, drop=leaves, keep=[(-5049, 5029), (-5050, 4897)], decor=decor, gap=4)
print(V.x0, V.x1, V.y0, V.y1, 'z', [round(float(v), 1) for v in np.percentile(q['z'][q['mask']], [0, 5, 25, 50, 75, 95, 100])])
np.save(f'{which}_z.npy', np.where(q['mask'], q['z'], np.nan))
img = worn(img, 43, W / 1024); Image.fromarray(img.clip(0, 255).astype(np.uint8)).save(f'{which}.png')
