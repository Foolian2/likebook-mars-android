#!/usr/bin/env bash
# Compiles the EGL shim for both word sizes into out/eglfix/. Needs Python with: pip install ziglang
set -euo pipefail; cd "$(dirname "$0")"; O=../../out/eglfix; mkdir -p "$O"; ZIG=${ZIG:-python -m ziglang}; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; echo 'int likebook_unused;' > "$T/s.c"
for x in 64:aarch64-linux-musl 32:arm-linux-musleabi; do b=${x%%:*}; F="-target ${x#*:} -shared -nostdlib -fPIC -O2 -s -fno-stack-protector -fno-sanitize=all -fno-unwind-tables -fno-exceptions -Wl,--allow-shlib-undefined -Wl,-z,max-page-size=4096"
  $ZIG cc $F -Wl,-soname,libpvr_egl_driver.so -o "$T/libpvr_egl_driver.so" "$T/s.c"; $ZIG cc $F -Wl,-soname,libdl.so -o "$T/libdl.so" "$T/s.c"; $ZIG cc $F -Wl,-soname,libEGL_POWERVR_ROGUE.so -Wl,--no-as-needed '-Wl,-rpath,$ORIGIN' -o "$O/eglfix$b.so" eglfix.c "$T/libpvr_egl_driver.so" "$T/libdl.so"; done; ls -l "$O"
