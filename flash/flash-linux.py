#!/usr/bin/env python3
"""Flash the Likebook Mars (T80D) images from Linux via the Rockchip loader (2207:330a).

Mirrors the repository's flash/flash.ps1 + flash/rkloader.ps1:
  - only writes the known partition range and never touches uboot/trust/wbf
  - detects the 0 / 0x2000 LBA offset used by the loader
  - verifies built images against SHA256SUMS before writing
  - reads every written partition back and compares it to the source file
  - resets the device when done

Run with sudo. Examples from the repository root:
  sudo ./flash/flash-linux.py --check
  sudo ./flash/flash-linux.py --wipe                        # Android 10 images in out/
  sudo ./flash/flash-linux.py --dir out/android14 --wipe    # Android 14 images
  sudo ./flash/flash-linux.py --dir out/android14 --parts vendor
"""
import argparse
import hashlib
import os
import shutil
import subprocess
import sys
import tempfile
import time

RK = os.environ.get("RKDEVELOPTOOL", "rkdeveloptool")

# LBA base, sector count (512-byte sectors), from flash/rkloader.ps1
PARTITIONS = {
    "misc": (0x8000, 0x2000),
    "resource": (0xA000, 0x8000),
    "boot": (0x22000, 0x10000),
    "system": (0x18C000, 0x400000),
    "vendor": (0x594000, 0x100000),
    "data": (0x796400, 0x2000),  # first 4 MiB only, to blank userdata
}
SECTOR = 512


def run_rk(args, capture=True):
    p = subprocess.run([RK] + args, text=True,
                       stdout=subprocess.PIPE if capture else None,
                       stderr=subprocess.STDOUT if capture else None)
    return p.returncode, (p.stdout or "")


def rk_available():
    rc, out = run_rk(["list"])
    return rc == 0 and ("DevNo=" in out or "Vid=" in out), out


def wait_for_loader(seconds):
    print("Waiting for Rockchip loader device 2207:330a ...")
    print("  Connect the reader with the cable in the PC, then either:")
    print("    - from Android with USB debugging: adb reboot loader")
    print("    - or push a pin into the hole next to the USB port while restarting with the power button")
    deadline = time.time() + seconds
    told = False
    while True:
        ok, out = rk_available()
        if ok:
            print(out.strip())
            return True
        if time.time() > deadline:
            print(f"ERROR: no loader device after {seconds}s. Last output: {out.strip()}", file=sys.stderr)
            print("If Android shows 'No command', that is recovery mode (USB was not detected in time): retry.", file=sys.stderr)
            return False
        if not told and seconds >= 30:
            print("(still waiting; you can run 'lsusb | grep 2207' in another terminal)")
            told = True
        time.sleep(1)


def rk_read(lba, nbytes, tmpdir):
    path = os.path.join(tmpdir, "read.bin")
    try:
        os.unlink(path)
    except FileNotFoundError:
        pass
    rc, out = run_rk(["read", str(lba), str(nbytes), path])
    if rc != 0:
        raise RuntimeError(f"rkdeveloptool read {lba} {nbytes} failed (rc={rc}): {out.strip()}")
    with open(path, "rb") as f:
        data = f.read()
    if len(data) != nbytes:
        raise RuntimeError(f"rkdeveloptool read {lba} returned {len(data)} bytes, expected {nbytes}")
    return data


def detect_offset(tmpdir):
    chosen = None
    for off in (0, 0x2000):
        r = rk_read(0xA000 - off, SECTOR, tmpdir)
        b = rk_read(0x22000 - off, SECTOR, tmpdir)
        s = rk_read(0x18C002 - off, SECTOR, tmpdir)
        v = rk_read(0x594002 - off, SECTOR, tmpdir)
        ok = (r[:4] == b"RSCE" and b[:8] == b"ANDROID!"
              and s[56:58] == b"\x53\xef" and v[56:58] == b"\x53\xef")
        print(f"offset 0x{off:x}: resource={r[:4]!r} boot={b[:8]!r} "
              f"system={s[56:58].hex()} vendor={v[56:58].hex()} -> {'OK' if ok else 'no'}")
        if ok and chosen is None:
            chosen = off
    if chosen is None:
        raise RuntimeError("Partition layout not recognised; nothing written.")
    print(f"Using offset 0x{chosen:x}")
    return chosen


def verify_checksums(directory, parts):
    sums_path = os.path.join(directory, "SHA256SUMS")
    if not os.path.exists(sums_path):
        print("Warning: no SHA256SUMS in image directory; skipping pre-write checksum check.")
        return
    expected = {}
    with open(sums_path) as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            h, name = line.split(None, 1)
            expected[name.lstrip("*")] = h
    for p in parts:
        name = p + ".img"
        if name not in expected:
            continue
        h = hashlib.sha256()
        with open(os.path.join(directory, name), "rb") as f:
            for chunk in iter(lambda: f.read(1 << 20), b""):
                h.update(chunk)
        if h.hexdigest() != expected[name]:
            raise RuntimeError(f"{name} does not match SHA256SUMS; refusing to write.")
        print(f"checksum ok: {name}")


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def write_and_verify(name, lba, directory, tmpdir):
    src = os.path.join(directory, name + ".img")
    size = os.path.getsize(src)
    padded = (size + SECTOR - 1) // SECTOR * SECTOR
    write_path = src
    if padded != size:
        write_path = os.path.join(tmpdir, name + ".padded")
        with open(src, "rb") as fin, open(write_path, "wb") as fout:
            shutil.copyfileobj(fin, fout)
            fout.write(b"\0" * (padded - size))
    t0 = time.time()
    print(f"writing {name} ({padded} bytes at LBA 0x{lba:x}) ...", flush=True)
    rc, out = run_rk(["write", str(lba), write_path])
    if rc != 0:
        raise RuntimeError(f"write {name} failed (rc={rc}): {out.strip()}")
    dt = time.time() - t0
    mb = padded / (1024 * 1024)
    print(f"  written in {dt:.1f}s ({mb / dt:.1f} MiB/s); reading back to verify ...", flush=True)
    t1 = time.time()

    read_path = os.path.join(tmpdir, name + ".readback")
    try:
        os.unlink(read_path)
    except FileNotFoundError:
        pass
    rc, out = run_rk(["read", str(lba), str(padded), read_path])
    if rc != 0:
        raise RuntimeError(f"read-back {name} failed (rc={rc}): {out.strip()}")
    if os.path.getsize(read_path) != padded:
        raise RuntimeError(f"read-back size mismatch for {name}")
    if sha256_file(read_path) != sha256_file(write_path):
        raise RuntimeError(f"VERIFICATION FAILED: {name} read-back does not match the image")
    os.unlink(read_path)
    if write_path != src:
        os.unlink(write_path)
    dt_read = time.time() - t1
    print(f"  read-back match: True ({name}) in {dt_read:.1f}s ({mb / dt_read:.1f} MiB/s)", flush=True)


def main():
    ap = argparse.ArgumentParser(description="Flash Likebook Mars (T80D) images from Linux via Rockchip loader")
    BASE = os.path.dirname(os.path.abspath(__file__))
    ap.add_argument("--dir", default=os.path.join(BASE, "..", "out"),
                    help="directory with system.img, vendor.img, boot.img, resource.img, data.img, SHA256SUMS")
    ap.add_argument("--parts", default="system,vendor,resource,boot",
                    help="comma-separated parts to write (default: system,vendor,resource,boot)")
    ap.add_argument("--wipe", action="store_true",
                    help="also write data (first 4 MiB, blanks userdata) or misc if no data.img; erases all reader data")
    ap.add_argument("--check", action="store_true", help="detect partition layout only; write nothing")
    ap.add_argument("--yes", action="store_true", help="do not ask for the wipe confirmation")
    ap.add_argument("--wait", type=int, default=900, help="seconds to wait for loader device")
    args = ap.parse_args()

    if os.geteuid() != 0:
        print("Please run with sudo (USB/LBA access to the Rockchip loader).", file=sys.stderr)
        sys.exit(1)
    if shutil.which(RK) is None:
        print(f"ERROR: {RK} not found. Install it with: sudo apt-get install -y rkdeveloptool", file=sys.stderr)
        sys.exit(1)
    directory = os.path.realpath(args.dir)
    if not os.path.isdir(directory):
        print(f"ERROR: image directory not found: {directory}", file=sys.stderr)
        sys.exit(1)

    parts = [p.strip() for p in args.parts.split(",") if p.strip()]
    if args.wipe:
        parts += ["data" if os.path.exists(os.path.join(directory, "data.img")) else "misc"]
    for p in parts:
        if p not in PARTITIONS:
            print(f"ERROR: unknown partition: {p}", file=sys.stderr)
            sys.exit(1)
        f = os.path.join(directory, p + ".img")
        if not os.path.isfile(f):
            print(f"ERROR: missing image: {f}", file=sys.stderr)
            sys.exit(1)
        size = os.path.getsize(f)
        max_size = PARTITIONS[p][1] * SECTOR
        if size > max_size:
            print(f"ERROR: {p}.img is too large ({size} > {max_size})", file=sys.stderr)
            sys.exit(1)

    if not args.check:
        verify_checksums(directory, parts)

    if not wait_for_loader(args.wait):
        sys.exit(1)
    print("Device in loader mode: keep the cable connected and do not touch the reader while writing.")

    started = time.time()
    tmpdir = tempfile.mkdtemp(prefix="likebook-flash-")
    try:
        off = detect_offset(tmpdir)
        if args.check:
            print("Layout recognised. Nothing was written.")
            return

        if args.wipe and not args.yes:
            answer = input("This erases ALL data on the reader. Type ERASE to continue: ")
            if answer != "ERASE":
                print("Aborted; nothing written.")
                sys.exit(1)

        for p in parts:
            base, _sectors = PARTITIONS[p]
            write_and_verify(p, base - off, directory, tmpdir)

        print(f"All parts verified in {time.time() - started:.1f}s. Resetting the reader ...")
        rc, out = run_rk(["reset"])
        if rc != 0:
            print(f"warning: reset returned rc={rc}: {out.strip()}")
        else:
            print("Reset sent. First Android 14 start can take several minutes.")
    finally:
        shutil.rmtree(tmpdir, ignore_errors=True)


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        print("\nInterrupted.", file=sys.stderr)
        sys.exit(130)
    except Exception as e:
        print(f"ERROR: {e}", file=sys.stderr)
        sys.exit(1)
