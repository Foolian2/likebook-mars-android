#!/usr/bin/env python3
"""Helpers for android14/build.sh. Standard library only (bundle also calls readelf and patchelf).
  a14.py ramdisk <boot.img> <dir>                       unpack the files of a stock ramdisk
  a14.py startfiles <start-files.json> <ramdisk> <dir>  rebuild the merged start files from Boyue's own ones
  a14.py mapping <platform.cil> <system_ext.cil> <10/27.0.cil> <10/28.0.cil> <14/28.0.cil> <out>
  a14.py seccomp <policy dir>                           print mediacodec.policy in the form Android 8.1 understands
  a14.py properties <vendor contexts> <platform contexts...>   print vendor contexts without duplicates
  a14.py bundle <Android 10 system> <Android 14 system> <vendor>   copy the libraries adbd and healthd need
  a14.py boot <boot.img> <resource.img> <init> <outdir>  same kernel, ramdisk with only our start program"""
import glob, gzip, hashlib, json, os, re, shutil, struct, subprocess, sys

def ramdisk(src, out):
    b = open(src, 'rb').read(); ks, _, rs, _, _, _, _, ps = struct.unpack('<8I', b[8:40]); o = ps + (ks + ps - 1) // ps * ps
    r = gzip.decompress(b[o:o + rs]); i = 0; os.makedirs(out, exist_ok=True)
    while r[i:i + 6] == b'070701':
        h = [int(r[i + 6 + 8 * k:i + 14 + 8 * k], 16) for k in range(13)]; n = r[i + 110:i + 109 + h[11]].decode(); d = (i + 113 + h[11]) & ~3
        if n == 'TRAILER!!!': break
        if h[1] & 0o170000 == 0o100000 and '/' not in n: open(os.path.join(out, n), 'wb').write(r[d:d + h[6]])
        i = (d + h[6] + 3) & ~3

def startfiles(table, rd, out):
    """Each step is a line of ours, or [stock file, first line, count] with comments and blank lines left out."""
    def lines(f): return [' '.join(l.split()) for l in open(os.path.join(rd, f), encoding='utf8', errors='replace') if l.strip() and not l.lstrip().startswith('#')]
    for name, steps in json.load(open(table)).items():
        r = []
        for s in steps: r += [s] if isinstance(s, str) else lines(s[0])[s[1]:s[1] + s[2]]
        open(os.path.join(out, name), 'w', newline='\n').write('\n'.join(r) + '\n'); print(name, len(r), 'lines')

def mapping(plat, ext, a27, a28, n28, out):
    """Android 14 has no compatibility rules for 8.1 vendors. Take Android 10's and carry over what changed for 9 (28.0) since."""
    rd = lambda p: re.sub(r';[^\n]*', '', open(p, encoding='utf8').read())
    def parse(p):
        t = rd(p); return ({m[1]: set(m[2].split()) for m in re.finditer(r'\(typeattributeset (\w+) \(([^()]*)\)\)', t)}, set(re.findall(r'\(type (\w+)\)', t)), dict(re.findall(r'\(expandtypeattribute \((\w+)\) (\w+)\)', t)))
    known = set()
    for p in (plat, ext): known |= set(re.findall(r'\((?:type|typeattribute) (\w+)\)', rd(p)))
    o27, _, e27 = parse(a27); o28 = parse(a28)[0]; m28, tn28, _ = parse(n28); types = set(); rows = []
    for x in sorted(o27):
        if not x.endswith('_27_0'): continue
        b = x[:-5]; k = b + '_28_0'; s = (m28[k] | (o27[x] - o28.get(k, set()))) if k in m28 else set(o27[x]); r = set()
        for y in s:
            if y in known: r.add(y)
            elif y == b or y in tn28: types.add(y); r.add(y)   # removed since: declare it, as Android does itself
        if not r: types.add(b); r = {b}
        rows.append((x, r))
    with open(out, 'w', newline='\n') as f:
        for t in sorted(types): f.write(f'(type {t})\n')
        for x in ('binder_in_vendor_violators', 'hal_wifi_offload', 'hal_wifi_offload_client', 'hal_wifi_offload_server'):
            if x not in known: f.write(f'(typeattribute {x})\n')
        f.write('(typeattributeset hal_omx_server (mediacodec_27_0))\n' if 'hal_omx_server' in o27 else '')
        for x, r in rows: f.write(f'(typeattribute {x})\n(expandtypeattribute ({x}) {e27.get(x, "true")})\n(typeattributeset {x} ({" ".join(sorted(r))}))\n')

def seccomp(d):
    seen = set()
    def rd(f):
        for l in open(os.path.join(d, f)):
            l = l.strip(); k = l.split(':')[0]
            if not l or l[0] == '#': continue
            if l.startswith('@include'): rd(l.split('/')[-1])
            elif k not in seen: seen.add(k); print(l.replace('MREMAP_MAYMOVE', '1'))
    rd('mediacodec.policy')

def properties(vendor, *plat):
    rd = lambda p: [l.split() for l in open(p) if l.strip() and not l.lstrip().startswith('#')]; have = {l[0] for p in plat for l in rd(p)}
    for l in rd(vendor):
        if l[0] not in have: print(*l); have.add(l[0])

def bundle(ten, new, ven):
    run = lambda *a: subprocess.run(a, capture_output=True, text=True, stdin=subprocess.DEVNULL, check=True).stdout
    skip = {'libc.so', 'libm.so', 'libdl.so', 'ld-android.so', 'libdl_android.so', 'libvndksupport.so'}; bins = [f'{ven}/bin/a10-adbd', f'{ven}/bin/a10-healthd']; lib = f'{ven}/a10/lib64'
    need = lambda f: [l.split('[')[1].split(']')[0] for l in run('readelf', '-d', f).splitlines() if 'NEEDED' in l]
    def syms(f):
        d, u = set(), set()
        for l in run('readelf', '-W', '--dyn-syms', f).splitlines():
            m = re.search(r' (LOCAL|GLOBAL|WEAK) +\S+ +(\S+) +([^\s@]+)', l)
            if m: (u if m[2] == 'UND' and m[1] != 'WEAK' else d).add(m[3])
        return d, u
    q = [n for b in bins for n in need(b)]; seen = set()
    while q:
        n = q.pop()
        if n in seen or n in skip: continue
        seen.add(n); shutil.copyfile(f'{ten}/lib64/{n}', f'{lib}/{n}'); q += need(f'{ten}/lib64/{n}')
    for n in seen: run('patchelf', '--set-rpath', '$ORIGIN', f'{lib}/{n}')
    for b in bins: run('patchelf', '--set-rpath', '$ORIGIN/../a10/lib64', b)
    own = bins + glob.glob(lib + '/*'); rt = f'{new}/system_ext/apex/com.android.runtime/lib64/bionic/'
    have = set().union(*(syms(f)[0] for f in own + [rt + x for x in ('libc.so', 'libm.so', 'libdl.so')] + [f'{new}/lib64/libvndksupport.so']))
    miss = sorted({x for f in own for x in syms(f)[1]} - have); print('bundled', len(seen), 'libraries')
    if miss: sys.exit('Missing symbols: ' + ' '.join(miss))

def boot(src, res, init, out):
    ino = [300000]
    def cp(name, mode, data=b''):
        ino[0] += 1; n = name.encode() + b'\0'; e = b'070701' + b''.join(b'%08X' % x for x in (ino[0], mode, 0, 0, 1, 0, len(data), 0, 0, 0, 0, len(n), 0)) + n
        e += b'\0' * (-len(e) % 4) + data; return e + b'\0' * (-len(e) % 4)
    def nofstab(b):   # same length; keeps Android from mounting system and vendor a second time
        assert b.count(b'android,fstab\0') == 1; return b.replace(b'android,fstab\0', b'android,fstaX\0')
    b = open(src, 'rb').read(); ks, ka, rs, ra, ss, sa, ta, ps, un, osv = struct.unpack('<10I', b[8:48]); up = lambda x: (x + ps - 1) // ps * ps
    k = b[ps:ps + ks]; o = ps + up(ks) + up(rs); s = nofstab(b[o:o + ss]); i = open(init, 'rb').read(); assert i[:4] == b'\x7fELF' and i[18:20] == b'\xb7\0'
    c = cp('dev', 0o40755) + cp('init', 0o100755, i) + cp('TRAILER!!!', 0); r = gzip.compress(c + b'\0' * (-len(c) % 512), 9, mtime=0); r += b'\0' * (-len(r) % 16)
    assert not (len(k) | len(r) | len(s)) & 3   # the bootloader needs multiples of 4
    P = lambda x: struct.pack('<I', x); pad = lambda x: x + b'\0' * (-len(x) % ps); h = bytearray(b[:ps]); cmd = (b[64:576].rstrip(b'\0') + b' androidboot.init_fatal_reboot_target=loader').ljust(512, b'\0'); assert len(cmd) == 512   # U-Boot currently ignores it
    h[64:576] = cmd; h[8:48] = struct.pack('<10I', ks, ka, len(r), ra, len(s), sa, ta, ps, un, osv)
    h[576:608] = hashlib.sha1(b''.join([k, P(ks), r, P(len(r)), s, P(len(s)), P(ta), P(ps), P(un), P(osv), b[48:64], cmd])).digest().ljust(32, b'\0')
    d = bytes(h) + pad(k) + pad(r) + pad(s); assert len(d) <= 32 << 20; open(os.path.join(out, 'boot.img'), 'wb').write(d)
    R = nofstab(open(res, 'rb').read()); assert R[:len(s)] == s; open(os.path.join(out, 'resource.img'), 'wb').write(R); print('boot.img and resource.img done')

if __name__ == '__main__':
    if len(sys.argv) < 3: sys.exit(__doc__)
    {f.__name__: f for f in (ramdisk, startfiles, mapping, seccomp, properties, bundle, boot)}[sys.argv[1]](*sys.argv[2:])
