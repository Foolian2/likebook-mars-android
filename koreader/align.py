"""Android 11 and newer want resources.arsc uncompressed and aligned. Usage: align.py <in.apk> <out.apk> (sign afterwards)"""
import sys, zipfile
a = zipfile.ZipFile(sys.argv[1])
with zipfile.ZipFile(sys.argv[2], 'w') as o:
    for i in a.infolist():
        if i.filename.startswith('META-INF/') and i.filename.endswith(('.SF', '.RSA', '.MF', '.EC')): continue
        n = zipfile.ZipInfo(i.filename, (1981, 1, 1, 1, 1, 2)); n.compress_type = 0 if i.filename == 'resources.arsc' else i.compress_type; n.external_attr = i.external_attr
        if n.compress_type == 0: n.extra = b'\0' * (-(o.fp.tell() + 30 + len(n.filename.encode())) % 4)
        o.writestr(n, a.read(i))
