#!/usr/bin/env python3
"""zipalign + APK Signature Scheme v2 signing for the Godot-exported unsigned APK.
usage: sign_apk.py IN.apk OUT.apk  (key/cert are created next to this script on first use)"""
import os, sys, zipfile, importlib.util
HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("repack", os.path.join(HERE, "..", "..", "hoop-legacy", "tools", "repack.py"))
repack = importlib.util.module_from_spec(spec); spec.loader.exec_module(repack)

def align(src, dst):
    with zipfile.ZipFile(src) as zin, open(dst, "wb") as fp:
        with zipfile.ZipFile(fp, "w") as zout:
            for zi in zin.infolist():
                if zi.filename.startswith("META-INF/") and zi.filename.split("/")[-1].split(".")[-1] in ("SF", "RSA", "MF", "DSA", "EC"):
                    continue
                data = zin.read(zi.filename)
                ni = zipfile.ZipInfo(zi.filename, date_time=zi.date_time)
                ni.compress_type = zi.compress_type
                ni.external_attr = zi.external_attr
                if ni.compress_type == zipfile.ZIP_STORED:
                    off = fp.tell() + 30 + len(ni.filename.encode())
                    # .so files must be page aligned (4096) for uncompressed native libs, others 4
                    a = 4096 if ni.filename.endswith(".so") else 4
                    ni.extra = b"\0" * ((a - off % a) % a)
                zout.writestr(ni, data)

key, cert = repack.load_or_make_key(os.path.join(HERE, "thaw-key.pem"), os.path.join(HERE, "thaw-cert.der"))
align(sys.argv[1], sys.argv[2])
repack.v2_sign(sys.argv[2], key, cert)
print("signed", sys.argv[2], os.path.getsize(sys.argv[2]))
