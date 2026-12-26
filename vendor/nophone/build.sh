#!/usr/bin/env bash
# Builds NoPhone.apk, the overlay that tells Android it can't call or text. Run after ../../screenandlight/build.sh (same tools).
set -euo pipefail; cd "$(dirname "$0")"; T=../../tools; O=../../out; S=';'; [ "$(uname -s)" = Linux ] && S=':'; B=$(mktemp -d -p .); trap 'rm -rf "$B"' EXIT; A=$(ls $T/aapt2.exe $T/aapt2 2>/dev/null | head -1)
$A compile --dir res -o $B/r.zip; $A link -I $T/android-all-10.jar --manifest AndroidManifest.xml -o $B/u.apk $B/r.zip; javac -cp $T/apksig.jar -d $B ../../screenandlight/Sign.java; java -cp "$T/apksig.jar$S$B" Sign $T/platform.pk8 $T/platform.x509.pem $B/u.apk $O/NoPhone.apk
