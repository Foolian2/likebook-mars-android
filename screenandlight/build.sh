#!/usr/bin/env bash
# Builds ScreenAndLight.apk without the Android SDK. Needs a JDK, Python and tools/ from fetch-tools.sh.
set -e; cd "$(dirname "$0")"; TOOLS=${TOOLS:-../tools}; FRES=${FRES:-../tools/android-all-10.jar}; OUT=${OUT:-../out}; mkdir -p "$OUT"; S=';'; [ "$(uname -s)" = Linux ] && S=':'
B=$(mktemp -d -p .); trap 'rm -rf "$B"' EXIT; [ -e $TOOLS/aapt2.exe ] || unzip -oq $TOOLS/aapt2.jar 'aapt2*' -d $TOOLS; A=$(ls $TOOLS/aapt2.exe $TOOLS/aapt2 2>/dev/null | head -1)
$A compile --dir res -o $B/res.zip; $A link -I $FRES --manifest AndroidManifest.xml -o $B/a.apk $B/res.zip
mkdir $B/c $B/s; javac -nowarn --release 8 -cp $TOOLS/android-all-10.jar -d $B/c $(find src -name '*.java') 2>&1 | grep -v warning || true; ls $B/c/org/likebook/ink/MainActivity.class >/dev/null
(cd $B && java -cp ../$TOOLS/r8.jar com.android.tools.r8.D8 --min-api 29 --lib ../$TOOLS/android-all-10.jar --output . $(find c -name '*.class'))
(cd $B && python -c "import zipfile; zipfile.ZipFile('a.apk','a',zipfile.ZIP_DEFLATED).write('classes.dex')"); javac -cp $TOOLS/apksig.jar -d $B/s Sign.java; java -cp "$TOOLS/apksig.jar$S$B/s" Sign $TOOLS/platform.pk8 $TOOLS/platform.x509.pem $B/a.apk $OUT/ScreenAndLight.apk
