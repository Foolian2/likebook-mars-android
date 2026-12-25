#!/usr/bin/env bash
# Compiles the start program and the keystore helper into out/native/. Works in Git Bash and Linux. Needs Python with: pip install ziglang
set -euo pipefail; cd "$(dirname "$0")/.."; mkdir -p out/native; ZIG=${ZIG:-python -m ziglang}
$ZIG cc -target aarch64-linux-musl -static -Os -s -Wall -Wno-unused-result -o out/native/init android14/start/init.c
$ZIG cc -target aarch64-linux-musl -shared -nostdlib -fPIC -O2 -s -fno-stack-protector -fno-sanitize=all -Wl,-soname,libsidfix.so -Wl,--allow-shlib-undefined -Wl,-z,max-page-size=4096 -o out/native/libsidfix.so android14/keystore/sidfix.c
ls -l out/native/init out/native/libsidfix.so
