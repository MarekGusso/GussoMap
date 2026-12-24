"""a picture as BLP2/DXT1 with its smaller copies (mips): the game's own way of keeping textures"""
import numpy as np, struct, sys
from PIL import Image

def bc1(rgb):
    """rgb: H x W x 3 (uint8, sides multiples of 4) -> DXT1 blocks: the block's main axis, then a few least-squares rounds"""
    H, W, _ = rgb.shape; n = H * W // 16
    B = rgb.reshape(H // 4, 4, W // 4, 4, 3).transpose(0, 2, 1, 3, 4).reshape(n, 16, 3).astype(np.float32)
    mean = B.mean(1, keepdims=True); D = B - mean; C = np.einsum('nij,nik->njk', D, D)
    v = np.ones((n, 3), np.float32)
    for _ in range(8): v = np.einsum('njk,nk->nj', C, v); v /= np.maximum(np.linalg.norm(v, axis=1, keepdims=True), 1e-6)
    p = np.einsum('nij,nj->ni', D, v); lo, hi = p.min(1), p.max(1)
    # (the ends drawn in a little: the four steps closer to what's there)
    d = (hi - lo) / 16; a, b = mean[:, 0] + (hi - d)[:, None] * v, mean[:, 0] + (lo + d)[:, None] * v
    def q565(c):
        c = np.clip(c, 0, 255); r = np.round(c[:, 0] / 255 * 31).astype(np.int32); g = np.round(c[:, 1] / 255 * 63).astype(np.int32); b_ = np.round(c[:, 2] / 255 * 31).astype(np.int32); return (r << 11) | (g << 5) | b_
    def un(q):
        r, g, b_ = (q >> 11) & 31, (q >> 5) & 63, q & 31; return np.stack([(r << 3) | (r >> 2), (g << 2) | (g >> 4), (b_ << 3) | (b_ >> 2)], 1).astype(np.float32)
    w = np.array([1, 0, 2 / 3, 1 / 3], np.float32); best = None
    for it in range(4):
        q0, q1 = q565(a), q565(b); sw = q0 < q1; q0, q1 = np.where(sw, q1, q0), np.where(sw, q0, q1)
        c0, c1 = un(q0), un(q1); pal = c0[:, None] * w[None, :, None] + c1[:, None] * (1 - w)[None, :, None]
        e = ((B[:, :, None] - pal[:, None]) ** 2).sum(-1); idx = e.argmin(-1); err = e.min(-1).sum(-1)
        if best is None: best = [q0, q1, idx, err]
        else:
            k = err < best[3]
            for j, x in enumerate((q0, q1, idx, err)): best[j] = np.where(k[:, None] if x.ndim == 2 else k, x, best[j])
        t = w[idx]; s = 1 - t; aa, bb, ab = (t * t).sum(1), (s * s).sum(1), (t * s).sum(1); det = aa * bb - ab * ab; ok = det > 1e-4; det = np.where(ok, det, 1)
        ta, tb = np.einsum('ni,nij->nj', t, B), np.einsum('ni,nij->nj', s, B)
        a = np.where(ok[:, None], (ta * bb[:, None] - tb * ab[:, None]) / det[:, None], a); b = np.where(ok[:, None], (tb * aa[:, None] - ta * ab[:, None]) / det[:, None], b)
    q0, q1, idx, err = best; same = q0 == q1; idx = np.where(same[:, None], 0, idx)
    bits = (idx.astype(np.uint32) << (2 * np.arange(16, dtype=np.uint32))[None]).sum(1).astype(np.uint32)
    out = np.zeros(n, np.dtype([('a', '<u2'), ('b', '<u2'), ('i', '<u4')])); out['a'], out['b'], out['i'] = q0, q1, bits
    return out.tobytes(), float(np.sqrt(err.sum() / (n * 48)))

def blp(path, im, size=None):
    """im: a PIL picture (its left top part of the texture, the rest its last row and column drawn on)"""
    a = np.asarray(im.convert('RGB')); h, w = a.shape[:2]; W, H = size or (w, h)
    t = np.empty((H, W, 3), np.uint8); t[:h, :w] = a; t[h:, :w] = a[h - 1:h]; t[:, w:] = t[:, w - 1:w]
    if h < H: t[min(H, h + 16):] = a[h - 1].mean(0).astype(np.uint8)      # (nothing to see further down: one colour, packs to nothing)
    mips, L, cur = [], [], t.astype(np.float32); worst = 0
    while True:
        ch, cw = cur.shape[:2]; p = np.clip(np.round(cur), 0, 255).astype(np.uint8)
        if ch < 4 or cw < 4: p = np.pad(p, ((0, max(0, 4 - ch)), (0, max(0, 4 - cw)), (0, 0)), 'edge')
        d, e = bc1(p); mips.append(d); worst = max(worst, e) if len(mips) > 1 else e; first = e if len(mips) == 1 else first
        if ch == 1 and cw == 1: break
        nh, nw = max(1, ch // 2), max(1, cw // 2); cur = cur[:nh * 2 if ch > 1 else 1, :nw * 2 if cw > 1 else 1].reshape(nh, 2 if ch > 1 else 1, nw, 2 if cw > 1 else 1, 3).mean((1, 3))
    off, offs, sizes = 148 + 1024, [], []
    for d in mips: offs.append(off); sizes.append(len(d)); off += len(d)
    offs += [0] * (16 - len(offs)); sizes += [0] * (16 - len(sizes))
    head = b'BLP2' + struct.pack('<I4B2I', 1, 2, 0, 0, 1, W, H) + struct.pack('<16I', *offs) + struct.pack('<16I', *sizes) + bytes(1024)
    open(path, 'wb').write(head + b''.join(mips)); return off, first

if __name__ == '__main__':
    src, dst, W, H = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4]); n, e = blp(dst, Image.open(src), (W, H)); print(dst, n, 'bytes, off by', round(e, 2), 'of 255 (rms)')
