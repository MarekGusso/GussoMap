"""the raids' ground as coarse grids of heights (a letter a cell), for finding you: Lua strings for RaidMaps.lua"""
from cave import *
import sys
def grid(name, x0, y0, x1, y1, step, X, Y, Z, W=None, pct=50, mincover=.12):
    """X, Y, Z: samples (each worth W square yards) -> rows from the north, cells from the west"""
    nr, nc = int(np.ceil((x1 - x0) / step)), int(np.ceil((y1 - y0) / step)); r = ((x1 - X) // step).astype(int); c = ((y1 - Y) // step).astype(int)
    k = (r >= 0) & (r < nr) & (c >= 0) & (c < nc); r, c, Z = r[k], c[k], Z[k]; W = W[k]; o = np.lexsort((Z, r * nc + c)); r, c, Z, W = r[o], c[o], Z[o], W[o]; key = r * nc + c
    H = np.full(nr * nc, np.nan); S = np.full(nr * nc, np.nan)
    for q in np.unique(key):
        a, b = np.searchsorted(key, q), np.searchsorted(key, q, 'right'); w = np.cumsum(W[a:b]); 
        if w[-1] < mincover * step * step: continue
        H[q] = Z[a:b][np.searchsorted(w, w[-1] * pct / 100)]; S[q] = Z[a:b][np.searchsorted(w, w[-1] * .9)] - Z[a:b][np.searchsorted(w, w[-1] * .1)]
    lo, hi = np.nanmin(H), np.nanmax(H); unit = max(1, np.ceil((hi - lo) / 88 * 10) / 10); base = np.floor(lo)
    ch = []; safe = [chr(i) for i in range(35, 127) if chr(i) not in '\\"']
    for v in H: ch.append(' ' if np.isnan(v) else safe[int(round((v - base) / unit))])
    s = ''.join(ch); rows = [s[i * nc:(i + 1) * nc] for i in range(nr)]
    print(f'{name}: {nr}x{nc} step {step}, {np.isfinite(H).sum()} cells, heights {lo:.0f}..{hi:.0f} unit {unit}, spread median {np.nanmedian(S):.0f}, 90% {np.nanpercentile(S,90):.0f}')
    return dict(x1=float(x1), y1=float(y1), step=step, nc=nc, base=float(base), unit=float(unit), rows=rows, safe=''.join(safe)), H.reshape(nr, nc)
out = {}
# Hyjal's summit: the ground where you may go
g = np.load('x_hyjal/ground.npz'); m = np.load('hyjal_masks.npz'); W0 = m['land'].shape[1]; V = View(-5868, 3617, -4488, 5687, W0); Z = terrain(V, g); land = m['land'] & np.isfinite(Z) & ~m['pit']; r, c = np.nonzero(land); X, Y = V.world(c + .5, r + .5)
ring = (np.hypot(X + 5050, Y - 4870) < 1); out['summit'], _ = grid('summit', -5890, 3730, -4570, 5590, 30, X, Y, Z[land], np.full(len(X), 1 / V.k ** 2))
def rooms(M, groups, zlo=-1e9, zhi=1e9, drop=(), nz=.75):
    k = np.isin(M['g'], groups) & (M['n'][:, 2] > nz) & ~np.isin(M['m'], drop); t = M['t'][k]; c = M['v'][t].mean(1); k2 = (c[:, 2] > zlo) & (c[:, 2] < zhi); t, a = t[k2], (M['area'][k] * M['n'][k][:, 2])[k2]
    # many points in the big ones
    n = np.maximum(1, np.ceil(a / 12)).astype(int); i = np.repeat(np.arange(len(t)), n); rng = np.random.RandomState(1); u = rng.rand(len(i), 2); f = u.sum(1) > 1; u[f] = 1 - u[f]; T = M['v'][t[i]]
    p = T[:, 0] + (T[:, 1] - T[:, 0]) * u[:, :1] + (T[:, 2] - T[:, 0]) * u[:, 1:]; return p[:, 0], p[:, 1], p[:, 2], (a / n)[i]
M = load('hyjal')
out['under'], _ = grid('under', -5620, 3590, -4570, 4790, 30, *rooms(M, [1, 2, 4, 5], zhi=560), pct=35)
out['ante'], _ = grid('ante', -5170, 4850, -4965, 5150, 15, *rooms(M, [45, 47], zlo=1015, zhi=1100, drop=(35, 36, 37, 43, 24, 65535)), pct=35)
M = load('barrow'); G = {x['group']: i for i, x in enumerate(M['info'])}
main = [G[q] for q in (3, 4, 2, 5, 6, 10, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 40)]; low = [G[q] for q in (0, 1, 7, 8, 11, 12, 31, 32, 33, 34, 35, 36, 37, 38, 39)]
out['barrow'], _ = grid('barrow', 130, -90, 1300, 790, 20, *rooms(M, main, drop=(128, 65535)), pct=30)
out['prison'], _ = grid('prison', 520, -520, 1400, 180, 20, *rooms(M, low, zlo=500, zhi=626, drop=(65535,)), pct=30)
json.dump(out, open('ground.json', 'w'))
for n in ('under', 'ante'): print('\n'.join(out[n]['rows']))
