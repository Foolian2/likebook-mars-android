#!/usr/bin/env bash
# Builds system, vendor, boot, resource and misc images. Run as root on Linux or WSL (it loop-mounts images).
# Usage: sudo ./build.sh <update-10456.img> <lineage-17.1-20210808-UNOFFICIAL-treble_arm64_avS.img.xz> <ScreenAndLight.apk> [adbkey.pub]
# Set WEBVIEW=tools/webview.apk to replace the 2021 web engine with the one fetch-tools.sh downloads.
set -euo pipefail
[ $# -ge 3 ] || { sed -n 2,4p "$0"; exit 1; }; [ "$(id -u)" = 0 ] || { echo 'Please run as root.'; exit 1; }
for t in python3 xz e2fsck resize2fs setfattr getfattr; do command -v $t >/dev/null || { echo "Missing tool: $t"; exit 1; }; done
FW=$(realpath "$1"); GSI=$(realpath "$2"); APK=$(realpath "$3"); KEY=${4:+$(realpath "$4")}; WV=${WEBVIEW:+$(realpath "$WEBVIEW")}; H=$(cd "$(dirname "$0")" && pwd); OUT=${OUT:-$H/out}; mkdir -p "$OUT"
W=$(mktemp -d "${WORK:-/var/tmp}/likebook.XXXX"); cleanup(){ for m in sys ven stock; do mountpoint -q "$W/$m" && umount "$W/$m"; done; rm -rf "$W"; }; trap cleanup EXIT
fw(){ python3 -I "$H/scripts/fw.py" "$@"; }; P="$H/scripts/patches.json"; mkdir "$W"/{fw,sys,ven,stock}
echo "636a5d7aed365d909abb00f02aff3fc4c547d98cd338e1781118756b08b550ac  $GSI" | sha256sum -c - >/dev/null || { echo 'Wrong LineageOS file.'; exit 1; }
fw unpack "$FW" "$W/fw" & a=$!; (xz -dc "$GSI" > "$W/gsi.img"; fw unsparse "$W/gsi.img" "$W/s.img"; rm "$W/gsi.img") & b=$!; wait $a; wait $b
fw unsparse "$W/fw/system.img" "$W/stock.img"; fw unsparse "$W/fw/vendor.img" "$W/v.img"; rm "$W/fw/system.img" "$W/fw/vendor.img"
truncate -s 2147483648 "$W/s.img"; e2fsck -fy "$W/s.img" >/dev/null 2>&1 || [ $? -le 1 ]; resize2fs "$W/s.img" >/dev/null 2>&1
mount -o loop "$W/s.img" "$W/sys"; mount -o loop "$W/v.img" "$W/ven"; mount -o loop,ro "$W/stock.img" "$W/stock"
label(){ setfattr -n security.selinux -v "u:object_r:$1:s0" "$2"; }
inplace(){ local c; c=$(getfattr --absolute-names --only-values -n security.selinux "$2" | tr -d '\0'); cat "$1" > "$2"; setfattr -n security.selinux -v "$c" "$2"; }   # keeps mode, owner and label
fix(){ fw patch "$P" "$2" "$1/$2" "$W/p"; inplace "$W/p" "$1/$2"; }
echo '== system'; fix "$W/sys" lib64/libhwui.so; fix "$W/sys" lib/libhwui.so
for f in build.prop etc/prop.default; do sed 's/^ro.adb.secure=0/ro.adb.secure=1/' "$W/sys/$f" > "$W/p"; inplace "$W/p" "$W/sys/$f"; done   # ask before trusting a PC
if [ -n "$WV" ]; then   # newer web engine; a new folder name, because Android caches app details by path
  echo "8085dc8b3504bb739e11637c634d9a7a05e2d74ce8468cee28d73bb21f858e7c  $WV" | sha256sum -c - >/dev/null || { echo 'Wrong webview.apk.'; exit 1; }
  rm -r "$W/sys/product/app/webview"; D="$W/sys/product/app/webview-159"; mkdir "$D"; cp "$WV" "$D/webview.apk"; chown -R 0:0 "$D"; chmod 755 "$D"; chmod 644 "$D/webview.apk"; label system_file "$D"; label system_file "$D/webview.apk"
fi
echo '== vendor'; fix "$W/ven" lib64/hw/hwcomposer.rk30board.so
L=lib64/android.hardware.graphics.composer@2.1.so; fw patch "$P" $L "$W/stock/$L" "$W/ven/$L"; chown 0:0 "$W/ven/$L"; chmod 644 "$W/ven/$L"; label vendor_file "$W/ven/$L"
if [ -n "$KEY" ]; then sed 's/^persist.sys.usb.config=.*/persist.sys.usb.config=adb/' "$W/ven/build.prop" > "$W/p"; inplace "$W/p" "$W/ven/build.prop"; fi
cat "$W/ven/default.prop" "$H/vendor/likebook.prop" > "$W/p"; inplace "$W/p" "$W/ven/default.prop"
cp "$H/vendor/likebook-ink.rc" "$W/ven/etc/init/"; chown 0:0 "$W/ven/etc/init/likebook-ink.rc"; chmod 644 "$W/ven/etc/init/likebook-ink.rc"; label vendor_configs_file "$W/ven/etc/init/likebook-ink.rc"
D="$W/ven/app/ScreenSleepLight"; mkdir -p "$D"; cp "$APK" "$D/ScreenSleepLight.apk"; chown -R 0:2000 "$W/ven/app/ScreenSleepLight"; chmod 755 "$D"; chmod 644 "$D"/*; for x in "$W/ven/app" "$D" "$D/ScreenSleepLight.apk"; do label vendor_app_file "$x"; done
# no modem: no phone features, no calls or texts
add(){ cp "$1" "$2"; chown 0:0 "$2"; chmod 644 "$2"; label "$3" "$2"; }; for f in NoPhone.apk eglfix/eglfix32.so eglfix/eglfix64.so; do [ -s "$H/out/$f" ] || { echo "Missing: out/$f (run vendor/nophone/build.sh and vendor/eglfix/build.sh)"; exit 1; }; done
add "$H/vendor/likebook-nophone.xml" "$W/ven/etc/permissions/likebook-nophone.xml" vendor_configs_file; mkdir -p "$W/ven/overlay"; add "$H/out/NoPhone.apk" "$W/ven/overlay/NoPhone.apk" vendor_overlay_file
# shared-memory library for the video service: on Android 14 it can't reach the system's copy
for l in lib lib64; do f=$l/hw/android.hidl.memory@1.0-impl.so; add "$W/stock/$f" "$W/ven/$f" vendor_file; done
# EGL shim in front of the graphics driver, see vendor/eglfix/eglfix.c
for b in 32:lib 64:lib64; do D="$W/ven/${b#*:}/egl"; mv "$D/libEGL_POWERVR_ROGUE.so" "$D/libpvr_egl_driver.so"; add "$H/out/eglfix/eglfix${b%%:*}.so" "$D/libEGL_POWERVR_ROGUE.so" same_process_hal_file; done
sync; umount "$W/sys" "$W/ven" "$W/stock"; for i in s v; do e2fsck -fn "$W/$i.img" >/dev/null 2>&1 || { echo "File system check failed: $i"; exit 1; }; done
echo '== boot'; fw boot "$W/fw/boot.img" "$W/fw/resource.img" "$OUT" ${KEY:+"$KEY"}
cp "$W/s.img" "$OUT/system.img" & cp "$W/v.img" "$OUT/vendor.img" & wait; cp "$W/fw/misc.img" "$OUT/misc.img"; (cd "$OUT"; sha256sum system.img vendor.img boot.img resource.img misc.img | tee SHA256SUMS); echo "Done: $OUT"
