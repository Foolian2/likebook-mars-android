#!/usr/bin/env bash
# Downloads the app build tools (Maven, GitHub) and AOSP's public test key into tools/. Needs curl, unzip, base64.
set -euo pipefail; cd "$(dirname "$0")"; mkdir -p tools; cd tools; G=https://dl.google.com/dl/android/maven2/com/android/tools; O=linux; case "$(uname -s)" in MINGW*|MSYS*) O=windows;; Darwin) O=osx;; esac
get(){ [ -s "$1" ] || { curl -fsSL -o "$1.part" "$2" && mv "$1.part" "$1"; }; echo "ok $1"; }
get r8.jar $G/r8/8.3.37/r8-8.3.37.jar; get apksig.jar $G/build/apksig/8.3.0/apksig-8.3.0.jar; get aapt2.jar $G/build/aapt2/8.3.0-10880808/aapt2-8.3.0-10880808-$O.jar
get android-all-10.jar https://repo1.maven.org/maven2/org/robolectric/android-all/10-robolectric-5803371/android-all-10-robolectric-5803371.jar
get apktool.jar https://github.com/iBotPeaches/Apktool/releases/download/v2.9.3/apktool_2.9.3.jar
get koreader.apk https://github.com/koreader/koreader/releases/download/v2026.07.1/koreader-android-arm64-v2026.07.1.apk
echo '89cecbe06eacd2ff7d91e37152d6beeb52809f2ca38060b6515ed8b00d152412  koreader.apk' | sha256sum -c -
B=https://android.googlesource.com/platform/build/+/refs/tags/android-10.0.0_r41/target/product/security
for k in platform.pk8 platform.x509.pem; do [ -s $k ] || { curl -fsSL "$B/$k?format=TEXT" | base64 -d > $k.part; mv $k.part $k; }; done
# LineageOS web engine 159.0.8154.80 (needs Android 10 or newer), stored with Git LFS
O=8085dc8b3504bb739e11637c634d9a7a05e2d74ce8468cee28d73bb21f858e7c; J=application/vnd.git-lfs+json
if [ ! -s webview.apk ]; then
  U=$(curl -fsSL -H "Accept: $J" -H "Content-Type: $J" -d "{\"operation\":\"download\",\"transfers\":[\"basic\"],\"objects\":[{\"oid\":\"$O\",\"size\":263033527}]}" https://review.lineageos.org/LineageOS/android_external_chromium-webview_prebuilt_arm64.git/info/lfs/objects/batch | sed -n 's/.*"href" *: *"\([^"]*\)".*/\1/p' | sed 's/\\u0026/\&/g')
  curl -fsSL -o webview.apk.part "$U"; mv webview.apk.part webview.apk
fi; echo "$O  webview.apk" | sha256sum -c -
