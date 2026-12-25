#!/usr/bin/env python3
"""Firmware helpers for the Likebook Mars Android 10 port. Standard library only.
  fw.py unpack <update.img> <outdir> [names]  extract the partitions we need from Boyue's RKFW package
  fw.py unsparse <in.img> <out.raw>           Android sparse image -> raw
  fw.py patch <patches.json> <path> <in> <out>  apply one checked patch
  fw.py boot <boot.img> <resource.img> <outdir> [adbkey.pub]   dm-verity off, optional adb key"""
import gzip, hashlib, json, os, struct, sys
STOCK = '20d38e493dc87d5098daebb84c479abf22fd2fafdf3a1432bddeb9930ba3ac56'
NEED = ('boot', 'resource', 'system', 'vendor', 'misc')
def sha(p):
    h = hashlib.sha256()
    with open(p, 'rb') as f:
        for b in iter(lambda: f.read(1 << 22), b''): h.update(b)
    return h.hexdigest()
def unpack(src, out, *names):
    if sha(src) != STOCK: sys.exit('This is not the tested firmware (T80D 8.1 update-10456.img). Stopping.')
    with open(src, 'rb') as f:
        h = f.read(0x66); base = struct.unpack('<I', h[0x21:0x25])[0] if h[:4] == b'RKFW' else 0
        f.seek(base); a = f.read(2048); assert a[:4] == b'RKAF'
        for i in range(struct.unpack('<I', a[0x88:0x8c])[0]):
            e = a[0x8c + i * 112:0x8c + (i + 1) * 112]; name = e[:32].split(b'\0')[0].decode(); _, pos, _, _, left = struct.unpack('<5I', e[92:112])
            if name not in (names or NEED): continue
            f.seek(base + pos); print('unpack', name, left)
            with open(os.path.join(out, name + '.img'), 'wb') as o:
                while left: b = f.read(min(left, 1 << 22)); assert b; o.write(b); left -= len(b)
def unsparse(src, dst):
    with open(src, 'rb') as f, open(dst, 'wb') as o:
        h = struct.unpack('<IHHHHIIII', f.read(28))
        if h[0] != 0xED26FF3A: f.seek(0); [o.write(b) for b in iter(lambda: f.read(1 << 22), b'')]; return
        bs = h[5]
        for _ in range(h[7]):
            t, _r, n, _t = struct.unpack('<HHII', f.read(12))
            if t == 0xCAC1:
                left = n * bs
                while left: b = f.read(min(left, 1 << 22)); o.write(b); left -= len(b)
            elif t == 0xCAC2: v = f.read(4); o.seek(n * bs, 1) if v == b'\0' * 4 else o.write(v * (n * bs // 4))
            elif t == 0xCAC3: o.seek(n * bs, 1)
            else: f.read(4)
        o.truncate(h[6] * bs)
def patch(table, path, src, dst):
    e = next(x for x in json.load(open(table)) if x['path'] == path); d = bytearray(open(src, 'rb').read())
    if hashlib.sha256(d).hexdigest() != e['sha256']: sys.exit(f'{path}: unexpected version, not patching')
    for off, old, new in e['edits']:
        old, new = bytes.fromhex(old), bytes.fromhex(new); assert d[off:off + len(old)] == old; d[off:off + len(new)] = new
    assert hashlib.sha256(d).hexdigest() == e['patched']; open(dst, 'wb').write(d); print('patched', path, '-', e['why'])
def noverity(b):  # same length, so the device tree stays valid
    assert b.count(b'wait,verify\0') == 2; return b.replace(b'wait,verify\0', b'wait,,,,,,,\0')
def addfile(cpio, name, data):
    i = cpio.rfind(b'070701', 0, cpio.rfind(b'TRAILER!!!')); n = name.encode() + b'\0'
    e = b'070701' + b''.join(b'%08X' % x for x in (300001, 0o100644, 0, 0, 1, 0, len(data), 0, 0, 0, 0, len(n), 0)) + n
    e += b'\0' * (-len(e) % 4); e += data; e += b'\0' * (-len(e) % 4); return cpio[:i] + e + cpio[i:]
def boot(src, res, out, key=None):
    b = open(src, 'rb').read(); ks, ka, rs, ra, ss, sa, ta, ps, un, osv = struct.unpack('<10I', b[8:48]); up = lambda x: (x + ps - 1) // ps * ps
    k = b[ps:ps + ks]; o = ps + up(ks); r = b[o:o + rs]; o += up(rs); s = noverity(b[o:o + ss])
    if key: r = gzip.compress(addfile(gzip.decompress(r), 'adb_keys', open(key, 'rb').read().rstrip() + b'\n'), 9, mtime=0)
    r += b'\0' * (-len(r) % 16)  # stock lengths are multiples of 4; the bootloader fell back to recovery with an odd one
    assert not (len(k) | len(r) | len(s)) & 3
    P = lambda x: struct.pack('<I', x)
    i = hashlib.sha1(b''.join([k, P(ks), r, P(len(r)), s, P(len(s)), P(ta), P(ps), P(un), P(osv), b[48:64], b[64:576]])).digest()
    h = bytearray(b[:ps]); h[8:48] = struct.pack('<10I', ks, ka, len(r), ra, len(s), sa, ta, ps, un, osv); h[576:608] = i.ljust(32, b'\0')
    pad = lambda x: x + b'\0' * (-len(x) % ps)
    open(os.path.join(out, 'boot.img'), 'wb').write(bytes(h) + pad(k) + pad(r) + pad(s)); open(os.path.join(out, 'resource.img'), 'wb').write(noverity(open(res, 'rb').read())); print('boot.img and resource.img done')
if __name__ == '__main__':
    if len(sys.argv) < 3: sys.exit(__doc__)
    {'unpack': unpack, 'unsparse': unsparse, 'patch': patch, 'boot': boot}[sys.argv[1]](*sys.argv[2:])
