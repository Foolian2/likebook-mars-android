#!/usr/bin/env bash
# Patches KOReader so its full refreshes work on this port, and signs it with your own key (created on first run). Output: out/koreader-likebook.apk
set -euo pipefail; cd "$(dirname "$0")/.."; T=tools; S=':'; case "$(uname -s)" in MINGW*|MSYS*) S=';';; esac; mkdir -p out keys
[ -s keys/app.pk8 ] || { MSYS_NO_PATHCONV=1 openssl req -x509 -newkey rsa:2048 -nodes -days 10000 -subj /CN=likebook-port -keyout keys/app.pem -out keys/app.x509.pem 2>/dev/null; openssl pkcs8 -topk8 -nocrypt -in keys/app.pem -outform DER -out keys/app.pk8; }
B=$(mktemp -d -p .); trap 'rm -rf "$B"' EXIT; java -jar $T/apktool.jar -q d -f -r -o $B/ko $T/koreader.apk; python koreader/patch.py $B/ko; java -jar $T/apktool.jar -q b $B/ko -o $B/r.apk; python koreader/align.py $B/r.apk $B/u.apk
javac -cp $T/apksig.jar -d $B/s screenandlight/Sign.java; java -cp "$T/apksig.jar$S$B/s" Sign keys/app.pk8 keys/app.x509.pem $B/u.apk out/koreader-likebook.apk
