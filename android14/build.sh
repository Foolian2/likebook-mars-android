#!/usr/bin/env bash
# Builds the Android 14 images into out/android14. Run as root on Linux or WSL, after ../build.sh (Android 10) and native.sh.
# Usage: sudo ./android14/build.sh <update-10456.img> <lineage-21.0-20261220-UNOFFICIAL-arm64_bvN.img.gz> [adbkey.pub]
set -euo pipefail
[ $# -ge 2 ] || { sed -n 2,3p "$0"; exit 1; }; [ "$(id -u)" = 0 ] || { echo 'Please run as root.'; exit 1; }
for t in python3 mke2fs e2fsck setfattr getfattr patchelf readelf secilc; do command -v $t >/dev/null || { echo "Missing tool: $t"; exit 1; }; done
FW=$(realpath "$1"); GSI=$(realpath "$2"); KEY=${3:+$(realpath "$3")}; H=$(cd "$(dirname "$0")" && pwd); TEN=${TEN:-$H/../out}; NAT=${NATIVE:-$H/../out/native}; OUT=${OUT:-$H/../out/android14}
for f in "$TEN"/{system,vendor,boot,resource}.img "$NAT"/{init,libsidfix.so}; do [ -s "$f" ] || { echo "Missing: $f"; exit 1; }; done; mkdir -p "$OUT"
W=$(mktemp -d "${WORK:-/var/tmp}/likebook14.XXXX"); cleanup(){ for m in s v new ten; do mountpoint -q "$W/$m" && umount "$W/$m"; done; rm -rf "$W"; }; trap cleanup EXIT; trap 'echo "Failed at line $LINENO: $BASH_COMMAND"' ERR; set -E
mkdir "$W"/{fw,rd,start,s,v,new,ten}; a14(){ python3 -I "$H/a14.py" "$@"; }; fw(){ python3 -I "$H/../scripts/fw.py" "$@"; }
echo "466edaa14aa87b7187839ced6d656ab945e2a3ba3a9ad317eb167589889e26f1  $GSI" | sha256sum -c - >/dev/null || { echo 'Wrong LineageOS file.'; exit 1; }
fw unpack "$FW" "$W/fw" boot & a=$!; gzip -dc "$GSI" > "$W/new.img" & b=$!; cp "$TEN/vendor.img" "$W/v.img" & c=$!; wait $a; wait $b; wait $c
a14 ramdisk "$W/fw/boot.img" "$W/rd"; a14 startfiles "$H/start-files.json" "$W/rd" "$W/start"
mount -o loop,ro "$W/new.img" "$W/new"; mount -o loop,ro "$TEN/system.img" "$W/ten"; N=$W/new/system; T=$W/ten; [ -d "$T/lib64/vndk-27" ] || T=$W/ten/system
label(){ setfattr -h -n security.selinux -v "u:object_r:$1:s0" "$2"; }; ctx(){ getfattr --absolute-names --only-values -n security.selinux "$1" | tr -d '\0'; }
put(){ cp "$1" "$2"; chown 0:0 "$2"; chmod 644 "$2"; label "$3" "$2"; }                                                         # new file
over(){ local c; c=$(ctx "$2"); cat "$1" > "$2"; setfattr -n security.selinux -v "$c" "$2"; }                                  # new content, same owner, mode and label
like(){ chown --reference="$1" "$2"; chmod --reference="$1" "$2"; setfattr -n security.selinux -v "$(ctx "$1")" "$2"; }

system(){
  local D=$W/s/system P=$W/p.s X=() A x l f
  truncate -s 2G "$W/s.img"; mke2fs -q -t ext4 -b 4096 -N 16384 -m 0 -L / -O '^metadata_csum,^64bit,^orphan_file,^metadata_csum_seed,^has_journal,uninit_bg' "$W/s.img"; mount -o loop "$W/s.img" "$W/s"; rmdir "$W/s/lost+found"
  # 2.55 GB have to fit into 2 GB. The unpacked modules are used, so their packed copies can go, with other VNDK versions and apps for hardware the reader lacks.
  for x in 'apex/*apex' 'system_ext/apex/*.apex' 'system_ext/apex/com.android.vndk.v2?' 'system_ext/apex/com.android.vndk.v3?' system_ext/apex/com.android.virt/{etc/fs,bin} product/app/{messaging,Aperture,ApertureLensLauncher,Backgrounds} product/priv-app/Dialer system_ext/priv-app/{ThemePicker,Seedvault,AudioFX}; do X+=("--exclude=./system/$x"); done
  tar -C "$W/new" --xattrs --xattrs-include='*' --numeric-owner --exclude=./lost+found "${X[@]}" -cf - . | tar -C "$W/s" --xattrs --xattrs-include='*' --numeric-owner -xpf -
  # library set for Android 8.1 drivers (VNDK 27), from the Android 10 image
  A=$D/system_ext/apex/com.android.vndk.v27; mkdir -p "$A"/{etc,lib,lib64}; rm -f "$D"/lib*/vndk-2[89] "$D"/lib*/vndk-sp-2[89]
  for l in lib lib64; do cp "$T/$l"/vndk-27/*.so "$T/$l"/vndk-sp-27/*.so "$A/$l/"; for x in vndk-27 vndk-sp-27; do ln -s /apex/com.android.vndk.v27/$l "$D/$l/$x"; done; done
  f=$N/system_ext/apex/com.android.vndk.v28; sed 's/com.android.vndk.v28/com.android.vndk.v27/' "$f/apex_manifest.pb" > "$A/apex_manifest.pb"; [ ! -f "$f/apex_pubkey" ] || cp "$f/apex_pubkey" "$A/"
  for x in llndk vndksp; do cp "$T/etc/$x.libraries.27.txt" "$A/etc/"; done; ls "$A/lib64" | grep -vxFf "$A/etc/vndksp.libraries.27.txt" > "$A/etc/vndkcore.libraries.27.txt"
  grep -xFf "$A/etc/vndksp.libraries.27.txt" "$f/etc/vndkprivate.libraries.28.txt" > "$A/etc/vndkprivate.libraries.27.txt" || true; : > "$A/etc/vndkproduct.libraries.27.txt"
  chown -R 0:0 "$A"; find "$A" -type d -exec chmod 755 {} +; find "$A" -type f -exec chmod 644 {} +; find "$A" -exec setfattr -n security.selinux -v u:object_r:system_file:s0 {} +; find "$A" -name '*.so' -exec setfattr -n security.selinux -v u:object_r:system_lib_file:s0 {} +
  # security rules for Android 8.1 drivers
  f=$N/etc/selinux; a14 mapping "$f/plat_sepolicy.cil" "$N/system_ext/etc/selinux/system_ext_sepolicy.cil" "$T/etc/selinux/mapping/27.0.cil" "$T/etc/selinux/mapping/28.0.cil" "$f/mapping/28.0.cil" "$P"
  for x in 27.0.cil 27.0.compat.cil; do cp "$P" "$D/etc/selinux/mapping/$x"; like "$f/mapping/28.0.cil" "$D/etc/selinux/mapping/$x"; cp "$f/mapping/28.0.compat.cil" "$P"; done
  a14 seccomp "$N/etc/seccomp_policy" > "$P"; over "$P" "$D/etc/seccomp_policy/mediacodec.policy"
  for l in lib lib64; do fw patch "$H/patches.json" $l/libhwui.so "$N/$l/libhwui.so" "$P"; over "$P" "$D/$l/libhwui.so"; done
  # USB debugging: Android 10's adbd (this kernel has no AIO), and only PCs that were allowed
  f=$D/system_ext/apex/com.android.adbd/etc/init.rc; sed -E 's#/apex/com.android.adbd/bin/adbd#/vendor/bin/a10-adbd#; s/seqpacket/stream/' "$f" > "$P"; grep -q a10-adbd "$P"; over "$P" "$f"
  grep -rlZ '^ro.adb.secure=0' "$D" --include='*.prop' | while IFS= read -r -d '' x; do sed 's/^ro.adb.secure=0/ro.adb.secure=1/' "$x" > "$P"; over "$P" "$x"; done
  if [ -n "$KEY" ]; then put "$KEY" "$W/s/adb_keys" adb_keys_file; fi
  # the image already fills its partition
  f=$D/bin/rw-system.sh; x='if ! getprop ro.vendor.build.fingerprint |grep samsung/;then'; [ "$(grep -cF "$x" "$f")" = 1 ]; python3 -I -c 'import sys; print(open(sys.argv[1]).read().replace(sys.argv[2],"if false; then # no resize or writable system: the image fills the partition"),end="")' "$f" "$x" > "$P"; sh -n "$P"; over "$P" "$f"
  # keystore: the old binder driver does not name the caller, so look it up
  cp "$N/bin/keystore2" "$P"; patchelf --add-needed libsidfix.so "$P"; over "$P" "$D/bin/keystore2"; cp "$NAT/libsidfix.so" "$D/lib64/"; like "$N/lib64/libbinder_ndk.so" "$D/lib64/libsidfix.so"
  python3 -I -c 'import os,sys; s=os.statvfs(sys.argv[1]); print("system:", s.f_bavail*s.f_frsize//(1024*1024), "MB free")' "$W/s"
}
vendor(){
  local V=$W/v P=$W/p.v X=$W/v/etc/selinux x f c; e2fsck -fy "$W/v.img" >/dev/null 2>&1 || [ $? -le 1 ]; mount -o loop "$W/v.img" "$V"
  for x in sepolicy.cil file_contexts hwservice_contexts mac_permissions.xml seapp_contexts service_contexts; do put "$X/nonplat_$x" "$X/vendor_$x" vendor_configs_file; done; rm -f "$X"/precompiled_sepolicy*
  sed -E '/(boyuedrawserver|emrcalibrate)_exec/d' "$X/nonplat_file_contexts" > "$P"; put "$P" "$X/vendor_file_contexts" vendor_configs_file; echo '; everything is in vendor_sepolicy.cil on Android 8.1 vendors' > "$P"; put "$P" "$X/plat_pub_versioned.cil" vendor_configs_file
  a14 properties "$X/nonplat_property_contexts" "$N/etc/selinux/plat_property_contexts" "$N/system_ext/etc/selinux/system_ext_property_contexts" > "$P"; put "$P" "$X/vendor_property_contexts" vendor_configs_file
  f=$V/etc/seccomp_policy/configstore@1.0.policy; { echo; for c in getpid gettid tgkill getrandom pread64 readlinkat ppoll nanosleep sched_yield; do grep -q "^$c:" "$f" || echo "$c: 1"; done; } > "$P"; cat "$P" >> "$f"   # calls made by Android 14's libc
  mkdir -p "$V"/etc/init/hw "$V"/lib/modules; for x in "$V/etc/init/hw" "$V/lib/modules"; do chown 0:2000 "$x"; chmod 755 "$x"; done; label vendor_configs_file "$V/etc/init/hw"; label vendor_file "$V/lib/modules"
  put "$W/start/init.rk30board.rc" "$V/etc/init/hw/init.rk30board.rc" vendor_configs_file; put "$W/start/fstab.rk30board" "$V/etc/fstab.rk30board" vendor_configs_file; put "$W/start/ueventd.rc" "$V/etc/ueventd.rc" vendor_configs_file; put "$W/rd/drmboot.ko" "$V/lib/modules/drmboot.ko" vendor_file
  # Android 10's battery service (Boyue's drivers have none) and adbd, with their own libraries
  mkdir -p "$V/a10/lib64"; fw patch "$H/patches.json" bin/healthd "$T/bin/healthd" "$V/bin/a10-healthd"; cp "$T/bin/adbd" "$V/bin/a10-adbd"; a14 bundle "$T" "$N" "$V"
  chown -R 0:2000 "$V"/a10 "$V"/bin/a10-*; chmod 755 "$V"/a10 "$V"/a10/lib64 "$V"/bin/a10-*; chmod 644 "$V"/a10/lib64/*; for x in "$V"/a10 "$V"/a10/lib64 "$V"/a10/lib64/* "$V"/bin/a10-*; do label vendor_file "$x"; done
  printf '%s\n' 'service healthd /vendor/bin/a10-healthd' '    class hal' '    user root' '    group root system wakelock' '    seclabel u:r:su:s0' > "$P"; put "$P" "$V/etc/init/a10-healthd.rc" vendor_configs_file
  python3 -I - "$V/manifest.xml" > "$P" <<'P'
import sys
s=open(sys.argv[1]).read(); assert 'android.hardware.health<' not in s
print(s.replace('</manifest>','    <hal format="hidl">\n        <name>android.hardware.health</name>\n        <transport>hwbinder</transport>\n        <version>2.0</version>\n        <interface>\n            <name>IHealth</name>\n            <instance>default</instance>\n        </interface>\n    </hal>\n</manifest>'),end='')
P
  over "$P" "$V/manifest.xml"
  { cat "$V/default.prop"; printf '%s\n' '' '# Android 14 port' ro.config.low_ram=true ro.vendor.build.security_patch=2019-01-05 persist.adb.nonblocking_ffs=false ro.crypto.state=unencrypted persist.debug.likebook.enforce=1; } > "$P"; over "$P" "$V/default.prop"
  # Boyue's graphics memory driver refuses Android 14's video buffers: hide its video decoders, so apps use Android's own
  python3 -I - "$V/etc/media_codecs.xml" > "$P" <<'P'
import re,sys
s=open(sys.argv[1],encoding='utf8',newline='').read(); s,n=re.subn(r'[ \t]*<MediaCodec name="OMX\.rk\.video_decoder\..*?</MediaCodec>[ \t]*\r?\n','',s,flags=re.S); assert n==8
sys.stdout.reconfigure(encoding='utf8',newline=''); print(s,end='')
P
  over "$P" "$V/etc/media_codecs.xml"
  # SELinux: our own rules, labels for the half of the graphics driver Boyue left unlabelled, and the switch that starts blocking after start-up
  { cat "$X/vendor_sepolicy.cil"; echo; cat "$H/selinux/likebook.cil"; } > "$P"; over "$P" "$X/vendor_sepolicy.cil"; put "$H/selinux/likebook-selinux.rc" "$V/etc/init/likebook-selinux.rc" vendor_configs_file
  { cat "$X/vendor_file_contexts"; printf '\n/dev/memcg(/.*)?    u:object_r:cgroup:s0\n'; for x in hw/gralloc.rk3368 hw/vulkan.rk3368 libdrm libsrv_um libusc libufwriter libIMGegl libglslcompiler libpvrANDROID_WSEGL libPVROCL; do
    printf '/(vendor|system/vendor)/lib(64)?/%s\\.so    u:object_r:same_process_hal_file:s0\n' "$x"; for l in lib lib64; do [ ! -e "$V/$l/$x.so" ] || label same_process_hal_file "$V/$l/$x.so"; done; done; } > "$P"; over "$P" "$X/vendor_file_contexts"
  x=lib64/hw/android.hardware.graphics.composer@2.1-impl.so; fw patch "$H/patches.json" "$x" "$V/$x" "$P"; over "$P" "$V/$x"
}
system & a=$!; vendor & b=$!; wait $a; wait $b
D=$W/s/system/etc/selinux; secilc -m -M true -G -N -c 30 -o "$W/policy" -f /dev/null "$D"/plat_sepolicy.cil "$D"/mapping/27.0.cil "$D"/mapping/27.0.compat.cil "$W"/s/system/system_ext/etc/selinux/system_ext_sepolicy.cil "$W"/v/etc/selinux/vendor_sepolicy.cil "$W"/v/etc/selinux/plat_pub_versioned.cil; echo 'security rules compile'
sync; umount "$W"/s "$W"/v; for i in s v; do e2fsck -fn "$W/$i.img" >/dev/null 2>&1 || { echo "File system check failed: $i"; exit 1; }; done
a14 boot "$TEN/boot.img" "$TEN/resource.img" "$NAT/init" "$OUT"; truncate -s 0 "$OUT/data.img"; truncate -s 4M "$OUT/data.img"
cp "$W/s.img" "$OUT/system.img" & cp "$W/v.img" "$OUT/vendor.img" & wait; (cd "$OUT"; sha256sum system.img vendor.img boot.img resource.img data.img | tee SHA256SUMS); echo "Done: $OUT"
