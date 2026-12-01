#!/usr/bin/env python3
"""Read files out of a local World of Warcraft install by FileDataID (read only; nothing is written to it).

  casc_local.py builds <Data dir>
      the builds this install holds: their uid and name, and whether their files are there
  casc_local.py extract <Data dir> <build uid> <out dir> <fdid> [<fdid> ...]   (or @list.txt: one a line)
      each file as <out dir>/<fdid>; one the install hasn't, or can't be read, listed on stderr
  --head <n>: only each file's first n bytes (its header: an image's size, say)

  --keys <file>: "NAME KEY" a line (hex), for files the game keeps encrypted (Salsa20); without the
  key such a file is listed as encrypted, with its key's name

The local storage (CASC): Data/config holds the builds' configurations, Data/data the files themselves
(data.###) and where each one is in them (*.idx, by its encoded key). A build's encoding table turns a
file's content key into its encoded key, its root table a FileDataID into a content key. Files are
stored BLTE-encoded (chunks: raw, zlib, nested, encrypted).
"""
import glob
import os
import struct
import sys
import zlib

try:
    import numpy as np
except ImportError:      # (the root table is read without it, more slowly)
    np = None


def le32(b, o):
    return struct.unpack_from('<I', b, o)[0]


def be32(b, o):
    return struct.unpack_from('>I', b, o)[0]


class Encrypted(Exception):
    pass


KEYS = {}   # key name (8 bytes, as stored) -> 16-byte key


def load_keys(path):
    for line in open(path, encoding='utf-8', errors='replace'):
        parts = line.split()
        if len(parts) >= 2 and len(parts[0]) == 16 and len(parts[1]) == 32:
            try:
                KEYS[bytes.fromhex(parts[0])[::-1]] = bytes.fromhex(parts[1])
            except ValueError:
                pass


def salsa20(key, nonce, data):
    """Salsa20/20 with a 16-byte key: data xor the key stream (block counter from 0)."""
    n = len(data)
    blocks = (n + 63) // 64
    k = np.frombuffer(key + key, '<u4')
    nn = np.frombuffer(nonce, '<u4')
    c = np.frombuffer(b'expand 16-byte k', '<u4')
    st = np.zeros((blocks, 16), np.uint32)
    st[:, 0], st[:, 5], st[:, 10], st[:, 15] = c[0], c[1], c[2], c[3]
    st[:, 1:5], st[:, 11:15] = k[0:4], k[4:8]
    st[:, 6], st[:, 7] = nn[0], nn[1]
    ctr = np.arange(blocks, dtype=np.uint64)
    st[:, 8] = (ctr & 0xFFFFFFFF).astype(np.uint32)
    st[:, 9] = (ctr >> np.uint64(32)).astype(np.uint32)
    x = st.copy()

    def qr(a, b, cc, d):
        for (s1, s2, t, r) in ((a, d, b, 7), (b, a, cc, 9), (cc, b, d, 13), (d, cc, a, 18)):
            v = x[:, s1] + x[:, s2]
            x[:, t] ^= (v << np.uint32(r)) | (v >> np.uint32(32 - r))

    with np.errstate(over='ignore'):
        for _ in range(10):
            qr(0, 4, 8, 12), qr(5, 9, 13, 1), qr(10, 14, 2, 6), qr(15, 3, 7, 11)
            qr(0, 1, 2, 3), qr(5, 6, 7, 4), qr(10, 11, 8, 9), qr(15, 12, 13, 14)
        ks = (x + st).astype('<u4').tobytes()[:n]
    return (np.frombuffer(bytes(data), np.uint8) ^ np.frombuffer(ks, np.uint8)).tobytes()


def blte(b):
    if b[:4] != b'BLTE':
        raise ValueError('not BLTE')
    hsize = be32(b, 4)
    if hsize == 0:
        return chunk(b[8:], 0)
    count = int.from_bytes(b[9:12], 'big')
    sizes, pos = [], 12
    for _ in range(count):
        csize, _dsize = struct.unpack_from('>II', b, pos)
        sizes.append(csize)
        pos += 24
    out, pos = [], hsize
    for i, csize in enumerate(sizes):
        out.append(chunk(b[pos:pos + csize], i))
        pos += csize
    return b''.join(out)


def chunk(c, index):
    m = c[:1]
    if m == b'N':
        return bytes(c[1:])
    if m == b'Z':
        return zlib.decompress(c[1:])
    if m == b'F':
        return blte(c[1:])
    if m == b'E':
        n = c[1]
        name = bytes(c[2:2 + n])
        ivn = c[2 + n]
        iv = bytearray(bytes(c[3 + n:3 + n + ivn]).ljust(8, b'\0'))
        kind = c[3 + n + ivn:4 + n + ivn]
        key = KEYS.get(name)
        if key is None or kind != b'S' or np is None:
            raise Encrypted(name[::-1].hex())
        for i in range(4):
            iv[i] ^= (index >> (8 * i)) & 0xFF
        plain = salsa20(key, bytes(iv), c[4 + n + ivn:])
        return chunk(plain, index)
    raise ValueError('chunk mode %r' % m)


class Storage:
    def __init__(self, data_dir):
        self.dir = data_dir
        latest = {}
        for p in glob.glob(os.path.join(data_dir, 'data', '*.idx')):
            n = os.path.basename(p)[:-4]
            if len(n) != 10:
                continue
            bucket, ver = int(n[:2], 16), int(n[2:], 16)
            if bucket not in latest or ver > latest[bucket][0]:
                latest[bucket] = (ver, p)
        self.idx = {b: p for b, (_, p) in latest.items()}
        self.buckets = {}

    # ---- where an encoded key's file is: (data.### number, offset, size) ----
    @staticmethod
    def bucket(k9):
        x = 0
        for c in k9:
            x ^= c
        return (x & 0x0F) ^ (x >> 4)

    def _bucket(self, b):
        if b in self.buckets:
            return self.buckets[b]
        d = {}
        p = self.idx.get(b)
        if p:
            raw = open(p, 'rb').read()
            hsize = le32(raw, 0)
            _ver, _bk, _x, size_len, off_len, key_len, off_bits = struct.unpack_from('<HBBBBBB', raw, 8)
            pos = (8 + hsize + 15) & ~15
            esize = le32(raw, pos)
            pos += 8
            rec = key_len + off_len + size_len
            mask = (1 << off_bits) - 1
            for i in range(esize // rec):
                o = pos + i * rec
                k = raw[o:o + key_len]
                if k in d:
                    continue
                off = int.from_bytes(raw[o + key_len:o + key_len + off_len], 'big')
                size = int.from_bytes(raw[o + key_len + off_len:o + rec], 'little')
                d[k] = (off >> off_bits, off & mask, size)
        self.buckets[b] = d
        return d

    def where(self, ekey):
        k = ekey[:9]
        return self._bucket(self.bucket(k)).get(k)

    def read_ekey(self, ekey):
        loc = self.where(ekey)
        if not loc:
            return None
        arch, off, size = loc
        with open(os.path.join(self.dir, 'data', 'data.%03d' % arch), 'rb') as f:
            f.seek(off)
            raw = f.read(size)
        return blte(memoryview(raw)[30:])

    # ---- the builds ----
    def configs(self):
        out = []
        for p in glob.glob(os.path.join(self.dir, 'config', '*', '*', '*')):
            try:
                with open(p, 'rb') as f:
                    head = f.read(64)
                    if not head.startswith(b'# Build Configuration'):
                        continue
                    text = head + f.read()
            except OSError:
                continue
            cfg = {'_hash': os.path.basename(p)}
            for line in text.decode('utf-8', 'replace').splitlines():
                if '=' in line and not line.startswith('#'):
                    k, v = line.split('=', 1)
                    cfg[k.strip()] = v.strip()
            out.append(cfg)
        return out


class Build:
    def __init__(self, st, cfg):
        self.st, self.cfg = st, cfg
        enc = cfg['encoding'].split()
        data = st.read_ekey(bytes.fromhex(enc[1]))
        if data is None or data[:2] != b'EN':
            raise RuntimeError('encoding table not found')
        self.enc = data
        self.ck = data[3]
        page_kb = struct.unpack_from('>H', data, 5)[0]
        pages = be32(data, 9)
        espec = be32(data, 18)
        pos = 22 + espec
        self.page_size = page_kb * 1024
        first = pos + pages * (self.ck + 16)
        self.pages = [(bytes(data[pos + i * (self.ck + 16):pos + i * (self.ck + 16) + self.ck]), first + i * self.page_size)
                      for i in range(pages)]
        self.root = None

    def ekey(self, ckey):
        lo, hi = 0, len(self.pages) - 1
        while lo < hi:
            mid = (lo + hi + 1) // 2
            if self.pages[mid][0] <= ckey:
                lo = mid
            else:
                hi = mid - 1
        d, pos = self.enc, self.pages[lo][1]
        end = pos + self.page_size
        while pos < end:
            n = d[pos]
            if n == 0:
                break
            if d[pos + 6:pos + 6 + self.ck] == ckey:
                return bytes(d[pos + 6 + self.ck:pos + 6 + self.ck + 16])
            pos += 6 + self.ck + n * 16
        return None

    def read_ckey(self, ckey):
        e = self.ekey(ckey)
        return e and self.st.read_ekey(e)

    # ---- FileDataID -> content key, for the ones asked ----
    def find(self, wanted):
        data = self.read_ckey(bytes.fromhex(self.cfg['root']))
        if data is None:
            raise RuntimeError('root table not found')
        wanted = set(wanted)
        best = {}
        pos, ver, magic = 0, 0, data[:4] == b'TSFM'
        if magic:
            a, b = struct.unpack_from('<II', data, 4)
            if a in (0x14, 0x18) and b in (1, 2):
                pos, ver = a, b
            else:
                pos = 12
        n_all = len(data)
        while pos + 12 <= n_all:
            n = le32(data, pos)
            if ver >= 2:
                locale, f1, f2 = struct.unpack_from('<III', data, pos + 4)
                content = f1 | f2 | (data[pos + 16] << 17)
                pos += 17
            else:
                content, locale = struct.unpack_from('<II', data, pos + 4)
                pos += 12
            ckeys = pos + 4 * n
            if np is not None:
                deltas = np.frombuffer(data, '<i4', n, pos).astype(np.int64)
                ids = np.cumsum(deltas + 1) - 1
                hits = np.nonzero(np.isin(ids, np.fromiter(wanted, np.int64)))[0]
                found = [(int(ids[i]), int(i)) for i in hits]
            else:
                found, base = [], 0
                for i in range(n):
                    fid = base + struct.unpack_from('<i', data, pos + 4 * i)[0]
                    base = fid + 1
                    if fid in wanted:
                        found.append((fid, i))
            pos = ckeys + 16 * n
            if not (magic and content & 0x10000000):
                pos += 8 * n
            lowv = content & 0x80
            for fid, i in found:
                rank = (0 if lowv else 2) + (1 if locale & 0x2 else 0)
                if fid not in best or rank > best[fid][0]:
                    best[fid] = (rank, bytes(data[ckeys + 16 * i:ckeys + 16 * i + 16]))
        return {fid: v[1] for fid, v in best.items()}


def main(argv):
    if len(argv) >= 2 and argv[0] == 'builds':
        st = Storage(argv[1])
        for cfg in sorted(st.configs(), key=lambda c: c.get('build-name', '')):
            enc = cfg.get('encoding', '').split()
            here = len(enc) == 2 and st.where(bytes.fromhex(enc[1])) is not None
            print('%-28s %-40s %s %s' % (cfg.get('build-uid', '?'), cfg.get('build-name', '?'), 'here' if here else '-', cfg['_hash']))
        return 0
    if '--keys' in argv:
        i = argv.index('--keys')
        load_keys(argv[i + 1])
        argv = argv[:i] + argv[i + 2:]
    head = None
    if '--head' in argv:
        i = argv.index('--head')
        head = int(argv[i + 1])
        argv = argv[:i] + argv[i + 2:]
    if len(argv) >= 5 and argv[0] == 'extract':
        st = Storage(argv[1])
        cands = [c for c in st.configs() if c.get('build-uid') == argv[2] or c['_hash'] == argv[2]]
        cands = [c for c in cands if len(c.get('encoding', '').split()) == 2 and st.where(bytes.fromhex(c['encoding'].split()[1]))]
        if not cands:
            print('no such build here', file=sys.stderr)
            return 1
        cfg = sorted(cands, key=lambda c: c.get('build-name', ''))[-1]
        print('build', cfg.get('build-name'), file=sys.stderr)
        b = Build(st, cfg)
        ids = []
        for a in argv[4:]:
            if a.startswith('@'):
                ids += [int(x) for x in open(a[1:]).read().split()]
            else:
                ids.append(int(a))
        os.makedirs(argv[3], exist_ok=True)
        keys = b.find(ids)
        ok = 0
        for fid in ids:
            ck = keys.get(fid)
            if not ck:
                print('missing', fid, file=sys.stderr)
                continue
            try:
                data = b.read_ckey(ck)
            except Encrypted as e:
                print('encrypted', fid, e, file=sys.stderr)
                continue
            if data is None:
                print('not here', fid, file=sys.stderr)
                continue
            with open(os.path.join(argv[3], str(fid)), 'wb') as f:
                f.write(data[:head] if head else data)
            ok += 1
        print('extracted %d of %d' % (ok, len(ids)), file=sys.stderr)
        return 0
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
