"""drawing maps the way the game's own dungeon maps look: paper, ink, washes"""
import numpy as np, cv2
from scipy import ndimage as ndi

def blur(a, s):
    if s <= 0: return a
    a = np.asarray(a, np.float32)
    if s > 24:      # (wide ones small)
        f = max(2, int(s / 6)); h, w = a.shape[:2]
        b = cv2.resize(a, (max(4, w // f), max(4, h // f)), interpolation=cv2.INTER_AREA)
        b = cv2.GaussianBlur(b, (0, 0), s / f, borderType=cv2.BORDER_REPLICATE)
        return cv2.resize(b, (w, h), interpolation=cv2.INTER_CUBIC)
    return cv2.GaussianBlur(a, (0, 0), s, borderType=cv2.BORDER_REPLICATE)

def noise(h, w, size, seed, octaves=4, gain=.55):
    """soft noise, about -1..1: size pixels a blotch"""
    rng = np.random.RandomState(seed); out = np.zeros((h, w), np.float32); amp, tot = 1., 0.
    for o in range(octaves):
        s = max(size / 2 ** o, 1.); gh, gw = int(h / s) + 4, int(w / s) + 4
        g = rng.randn(gh, gw).astype(np.float32)
        big = cv2.resize(g, (int(gw * s) + 1, int(gh * s) + 1), interpolation=cv2.INTER_CUBIC)
        oy, ox = rng.randint(0, max(1, big.shape[0] - h)), rng.randint(0, max(1, big.shape[1] - w))
        out += big[oy:oy + h, ox:ox + w] * amp; tot += amp * amp; amp *= gain
    return out / np.sqrt(tot) / 1.6

def mix(a, b, t):
    t = np.clip(t, 0, 1)
    if t.ndim == 2: t = t[..., None]
    return a * (1 - t) + np.asarray(b, np.float32) * t

def paper(h, w, seed=1, k=1.):
    """old paper: warm, blotched, worn dark at its torn edges. k: how many times the 1024-wide size"""
    base = np.empty((h, w, 3), np.float32); base[:] = (158, 126, 78)
    n1, n2, n3 = noise(h, w, 420 * k, seed, 3), noise(h, w, 130 * k, seed + 1, 5), noise(h, w, 34 * k, seed + 2, 5, .7)
    base = mix(base, (186, 154, 102), np.clip(.45 + .5 * n1 + .25 * n2, 0, 1) * .75)
    base = mix(base, (122, 92, 50), np.clip(.1 - .75 * n2 - .35 * n1, 0, 1) * .8)
    base = mix(base, (168, 118, 60), np.clip(noise(h, w, 210 * k, seed + 7, 4) - .55, 0, 1) * .45)     # (rusty stains)
    base *= (1 + .055 * n3 + .030 * noise(h, w, 9 * k, seed + 8, 4, .8))[..., None]
    grain = np.random.RandomState(seed + 3).randn(h, w).astype(np.float32); grain = blur(grain, .7 * k) * 2.2 * k ** .5
    fib = cv2.GaussianBlur(np.random.RandomState(seed + 4).randn(h, w).astype(np.float32), (0, 0), sigmaX=9 * k, sigmaY=.6 * k) * 4
    base *= (1 + .026 * grain + .030 * fib)[..., None]
    # creases: where it was folded once, and fine cracks
    r_ = np.random.RandomState(seed + 9); cr = np.zeros((h, w), np.uint8)
    for _ in range(26):
        x, y, a = r_.uniform(0, w), r_.uniform(0, h), r_.uniform(0, 2 * np.pi); pts = []
        for _s in range(int(r_.uniform(10, 34))):
            pts.append((x, y)); a += r_.normal(0, .42); x += np.cos(a) * 7 * k; y += np.sin(a) * 7 * k
        cv2.polylines(cr, [np.int32(np.array(pts) * 8)], False, int(r_.uniform(50, 130)), 1, cv2.LINE_AA, 3)
    cr = blur(cr.astype(np.float32) / 255, .45 * k); base = mix(base, (104, 76, 42), cr * .8); base = mix(base, (206, 176, 124), np.roll(cr, (1, 1), (0, 1)) * .5)
    # specks
    rng = np.random.RandomState(seed + 5); sp = np.zeros((h, w), np.float32)
    for _ in range(int(140)):
        x, y, r = rng.randint(0, w), rng.randint(0, h), rng.gamma(1.4, .9) * k; cv2.ellipse(sp, (x, y), (int(r + 1), int(r * rng.uniform(.4, 1) + 1)), rng.uniform(0, 180), 0, 360, float(rng.uniform(.2, .8)), -1, cv2.LINE_AA)
    base = mix(base, (84, 58, 30), blur(sp, .6 * k) * .7)
    return base

def worn(img, seed=1, k=1.):
    """the paper's edges: darkened, and torn"""
    h, w = img.shape[:2]
    y, x = np.mgrid[0:h, 0:w].astype(np.float32)
    d = np.minimum(np.minimum(x, w - 1 - x), np.minimum(y, h - 1 - y)) / k
    n = noise(h, w, 60 * k, seed + 20, 5, .65); n2 = noise(h, w, 260 * k, seed + 21, 3)
    dd = d + 9 * n + 14 * n2
    img = mix(img, np.array((74, 48, 22), np.float32), np.exp(-np.clip(dd, 0, None) / 40) * .78)
    # corners darker
    cx, cy = (x / w - .5) * 2, (y / h - .5) * 2
    img = img * (1 - .30 * np.clip((np.abs(cx) ** 3.2 + np.abs(cy) ** 3.2) / 1.6, 0, 1))[..., None]
    tear = d + 4.5 * noise(h, w, 26 * k, seed + 22, 4, .75) + 3 * n2
    img = mix(img, np.array((30, 19, 10), np.float32), 1 - np.clip((tear - 3.2) / 2.0, 0, 1))
    return img

def smooth_mask(m, s, wob=0, seed=0):
    """a mask with its edge drawn smoothly (0..1, soft one pixel), its line unsteady by wob pixels"""
    a = blur(m.astype(np.float32), s)
    if wob:
        h, w = m.shape; dx, dy = noise(h, w, 40, seed, 3) * wob, noise(h, w, 40, seed + 1, 3) * wob
        yy, xx = np.mgrid[0:h, 0:w].astype(np.float32); a = cv2.remap(a, xx + dx.astype(np.float32), yy + dy.astype(np.float32), cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE)
    g = np.hypot(cv2.Sobel(a, cv2.CV_32F, 1, 0, ksize=3) / 8, cv2.Sobel(a, cv2.CV_32F, 0, 1, ksize=3) / 8)
    return np.clip((a - .5) / np.maximum(g, 1e-3) + .5, 0, 1) * (a > .02)

def dist(mask):
    """pixels to the mask's edge: + outside, - inside"""
    b = (mask > .5).astype(np.uint8)
    return cv2.distanceTransform(1 - b, cv2.DIST_L2, 5) - cv2.distanceTransform(b, cv2.DIST_L2, 5)

def ink(img, line, col=(58, 36, 16), a=1.):
    return mix(img, np.array(col, np.float32), np.clip(line, 0, 1) * a)
