"""ornaments drawn on the floors: ours, after how the places look in the game"""
from cave import *

def patch(img, V, x, y, r, paint, size=None, AA=2):
    """paint(rgb, alpha, c, q): draws a round thing of radius r yards round (x, y) on a patch of its own, q pixels its radius"""
    k = V.k; n = int(np.ceil(r * k)) * 2 + 3; N = n * AA; rgb = np.zeros((N, N, 3), np.float32); al = np.zeros((N, N), np.float32)
    a, b = V.px(x, y); x0, y0 = int(np.floor(a)) - n // 2, int(np.floor(b)) - n // 2
    paint(rgb, al, ((a - x0) * AA, (b - y0) * AA), r * k * AA)
    rgb, al = cv2.resize(rgb, (n, n), interpolation=cv2.INTER_AREA), cv2.resize(al, (n, n), interpolation=cv2.INTER_AREA)
    H, W = img.shape[:2]; a0, b0, a1, b1 = max(x0, 0), max(y0, 0), min(x0 + n, W), min(y0 + n, H)
    if a1 <= a0 or b1 <= b0: return img
    s = (slice(b0 - y0, b1 - y0), slice(a0 - x0, a1 - x0)); d = (slice(b0, b1), slice(a0, a1))
    img[d] = img[d] * (1 - al[s][..., None]) + rgb[s]          # (rgb already times alpha)
    return img

class Pen:
    """strokes with alpha on a patch: each one laid over the last"""
    def __init__(s, rgb, al): s.rgb, s.al = rgb, al
    def lay(s, m, col, a=1.):
        m = np.clip(m, 0, 1) * a; s.rgb[:] = s.rgb * (1 - m[..., None]) + np.array(col, np.float32) * m[..., None]; s.al[:] = s.al * (1 - m) + m
    def mask(s): return np.zeros(s.al.shape, np.uint8)
    def line(s, pts, w, col, a=1.):
        m = s.mask(); cv2.polylines(m, [np.int32(np.round(np.array(pts) * 16))], False, 255, max(1, int(round(w))), cv2.LINE_AA, 4); s.lay(m / 255., col, a)
    def poly(s, pts, col, a=1.):
        m = s.mask(); cv2.fillPoly(m, [np.int32(np.round(np.array(pts) * 16))], 255, cv2.LINE_AA, 4); s.lay(m / 255., col, a)
    def disc(s, c, r, col, a=1.):
        m = s.mask(); cv2.circle(m, (int(round(c[0] * 16)), int(round(c[1] * 16))), int(round(r * 16)), 255, -1, cv2.LINE_AA, 4); s.lay(m / 255., col, a)
    def ring(s, c, r, w, col, a=1.):
        m = s.mask(); cv2.circle(m, (int(round(c[0] * 16)), int(round(c[1] * 16))), int(round(r * 16)), 255, max(1, int(round(w))), cv2.LINE_AA, 4); s.lay(m / 255., col, a)
    def vine(s, pts, w, col, dark, light):
        """a thick stem: dark edge, body, a light along its side"""
        s.line(pts, w * 1.5, dark, .95); s.line(pts, w, col); q = np.array(pts) + np.array([-w * .18, -w * .18]); s.line(q, max(1, w * .32), light, .7)

def pol(c, r, a): return (c[0] + r * np.sin(a), c[1] - r * np.cos(a))

def seal(rgb, al, c, q):
    """the mosaic of the Emerald Antechamber: a green rosette set in stone"""
    P = Pen(rgb, al); T = np.pi * 2
    P.disc(c, q, (92, 120, 92)); P.ring(c, q * .955, q * .045, (58, 74, 52)); P.disc(c, q * .90, (104, 148, 112))
    for i in range(16):
        a = T * i / 16; P.line([pol(c, q * .30, a), pol(c, q * .90, a)], q * .012, (52, 78, 58), .8)
    for i in range(8):       # petals
        a = T * i / 8; p = [pol(c, q * (.30 + .56 * np.sin(np.pi * t)), a + (t - .5) * .74) for t in np.linspace(0, 1, 25)]
        P.poly(p, (128, 176, 132)); P.line(p + p[:1], q * .016, (46, 72, 52), .95)
        p = [pol(c, q * (.34 + .36 * np.sin(np.pi * t)), a + (t - .5) * .42) for t in np.linspace(0, 1, 17)]; P.poly(p, (166, 208, 160)); P.line(p + p[:1], q * .010, (60, 92, 66), .8)
    for i in range(8):
        a = T * (i + .5) / 8; P.disc(pol(c, q * .76, a), q * .062, (186, 220, 172)); P.ring(pol(c, q * .76, a), q * .062, q * .014, (50, 78, 54))
    P.disc(c, q * .31, (92, 136, 104)); P.ring(c, q * .31, q * .022, (46, 70, 50)); P.disc(c, q * .20, (150, 200, 150)); P.ring(c, q * .20, q * .016, (50, 78, 56))
    s = [pol(c, q * (.17 if j % 2 == 0 else .07), T * j / 16) for j in range(16)]; P.poly(s, (224, 244, 206)); P.line(s + s[:1], q * .010, (58, 92, 64))

def pinnacle(rgb, al, c, q):
    """the floor on top of the great tree: stones and winding stems round a star"""
    P = Pen(rgb, al); T = np.pi * 2; rng = np.random.RandomState(3)
    dark, bark, lite = (58, 36, 18), (134, 92, 54), (188, 144, 92)
    P.disc(c, q, (70, 48, 28)); P.ring(c, q * .975, q * .05, (104, 72, 42)); P.ring(c, q * .945, q * .012, (44, 28, 14))
    # paving
    P.disc(c, q * .93, (96, 78, 54))
    for i in range(24):
        a0, a1 = T * i / 24 + .012, T * (i + 1) / 24 - .012; r0 = q * (.70 if i % 3 else .60); r1 = q * .915; sh = rng.uniform(.9, 1.08)
        p = [pol(c, r1, a) for a in np.linspace(a0, a1, 7)] + [pol(c, r0, a) for a in np.linspace(a1, a0, 7)]; P.poly(p, tuple(v * sh for v in (164, 162, 146))); P.line(p + p[:1], q * .008, (66, 56, 42))
    # the wood in the middle
    P.disc(c, q * .60, (106, 74, 44)); P.ring(c, q * .60, q * .018, (56, 36, 18))
    for i in range(72):
        a = T * i / 72 + rng.uniform(-.03, .03); l = rng.uniform(.32, .56); w = rng.uniform(.10, .30); p = [pol(c, q * t, a + w * (t - .14)) for t in np.linspace(.14, l + .02, 9)]; P.line(p, q * rng.uniform(.005, .013), (70, 45, 24) if i % 2 else (150, 108, 66), .75)
    # winding stems, two ways round, over and under
    def stem(a, s, r0, r1, turn, w):
        t = np.linspace(0, 1, 60); r = r0 + (r1 - r0) * np.sin(np.pi * t) ** .8; return [pol(c, q * r_, a + s * turn * (t_ - .5)) for r_, t_ in zip(r, t)], w
    st = [stem(T * i / 8, 1, .47, .90, T * .335, .040) for i in range(8)] + [stem(T * (i + .5) / 8, 1, .20, .60, T * .40, .026) for i in range(8)]
    for p, w in st: P.vine(p, q * w, bark, dark, lite)
    # stones with signs between them
    for i in range(8):
        a = T * i / 8; m = pol(c, q * .765, a); p = [(m[0] + q * r_ * np.sin(b), m[1] - q * r_ * np.cos(b)) for b, r_ in zip(np.linspace(0, T, 9)[:-1] + a, (.098, .086, .094, .088, .098, .086, .094, .088))]
        P.poly(p, (186, 186, 172)); P.line(p + p[:1], q * .012, (60, 50, 38)); blue = i % 2 == 0; col = (70, 138, 176) if blue else (96, 92, 82)
        if blue: P.disc(m, q * .044, col); P.disc((m[0] + q * .020, m[1] - q * .010), q * .038, (186, 186, 172))
        else:
            z = [(-.030, .036), (.004, -.040), (.012, .002), (.034, -.012), (.002, .042), (-.004, .006)]; P.poly([(m[0] + q * u, m[1] + q * v) for u, v in z], col)
    # the star
    P.disc(c, q * .150, (88, 60, 36)); P.ring(c, q * .150, q * .016, dark); P.disc(c, q * .118, (62, 96, 112))
    s = [pol(c, q * (.112 if j % 2 == 0 else .050), T * j / 16) for j in range(16)]; P.poly(s, (128, 196, 220)); P.line(s + s[:1], q * .008, (34, 62, 80)); P.disc(c, q * .034, (232, 246, 246))

def crown(img, lum, a, b, r, rng, S, col=(86, 108, 48), colt=(142, 156, 78), op=1., AA=3):
    """a crown of leaves from above, r pixels, at pixel (a, b)"""
    H, W = img.shape[:2]; n = int(r * 3.4) * 2 + 1; c = n * AA // 2; q = r * AA; M_ = np.zeros((n * AA, n * AA), np.float32)
    an = np.linspace(0, 2 * np.pi, 13)[:-1] + rng.uniform(0, 1)
    for u in an: cv2.circle(M_, (int(c + np.cos(u) * q * .66), int(c + np.sin(u) * q * .66)), int(q * rng.uniform(.32, .44)), 1., -1)
    cv2.circle(M_, (c, c), int(q * .8), 1., -1); er = cv2.erode(M_, np.ones((3, 3)), iterations=max(1, int(.07 * q))); I = M_ - er
    for u in rng.uniform(0, 2 * np.pi, 6): cv2.ellipse(I, (int(c + np.cos(u) * q * .42), int(c + np.sin(u) * q * .42)), (int(q * .26), int(q * .26)), 0, 200, 330, .7, max(1, int(.05 * q)))
    yy, xx = np.mgrid[0:n * AA, 0:n * AA].astype(np.float32); li = np.clip(.5 - ((xx - c) + (yy - c)) / (3.2 * q), 0, 1)
    M_, I, li = (cv2.resize(m, (n, n), interpolation=cv2.INTER_AREA) for m in (M_, I, li))
    tile = mix(np.broadcast_to(np.array(col, np.float32), (n, n, 3)).copy(), colt, li); tile = mix(tile, (44, 30, 14), I * .9)
    y0, x0 = int(round(b)) - n // 2, int(round(a)) - n // 2
    if y0 < 0 or x0 < 0 or y0 + n > H or x0 + n > W: return img
    so = int(2.2 * S); sm = blur(np.pad(M_, so * 2), .9 * S)[so * 2 - so:so * 2 - so + n, so * 2 - so:so * 2 - so + n]; s = (slice(y0, y0 + n), slice(x0, x0 + n))
    img[s] *= (1 - .32 * sm * (1 - M_) * op)[..., None]; img[s] = mix(img[s], tile * lum[s][..., None], M_ * op)
    return img
