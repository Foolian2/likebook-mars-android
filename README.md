# Android 10 and 14 for the Boyue Likebook Mars (T80D)

Scripts that turn Boyue's official Android 8.1 firmware and generic LineageOS images into a working newer Android for the Likebook Mars (RK3368, 7.8" e-ink, 2 GB RAM).

| | Security updates until | Data encrypted | Start time |
|---|---|---|---|
| Android 10 (LineageOS 17.1) | August 2021 | yes | not measured |
| **Android 14** (LineageOS 21) | December 2026 | **no** | about 70 seconds |

Android 14 is built on top of the Android 10 images. Follow this page up to and including **Build**, then go to [`android14/README.md`](android14/README.md). You don't have to install Android 10 first.

This repository contains no firmware. You download the official files yourself, and the scripts apply small, checksum-verified patches.

> **Warning.** The first install erases the reader. A mistake can leave it unable to start. It was tested on one device. You do this at your own risk.

## What works on Android 10

Tested on one T80D:

- Display, touch, sleep and wake, Wi-Fi connection
- White and warm front light
- Refresh modes (Normal, Adaptive, Fast, Black and white, Fastest) and "refresh now", from an app and quick-settings tiles
- KOReader, with its automatic full refreshes

Not tested: Bluetooth connections, sound, SD card, battery life. Not ported: Boyue's own launcher, reader and handwriting service.

The changes of 26 December 2026 (sleep pictures, Wi-Fi off during sleep, no phone parts, EGL and video library) were tested on Android 14 only, as edits to an existing image. The changed build scripts have not been run from start to finish yet.

## Before you start: security

- The generic LineageOS image is signed with Android's **public test key**, and so is `ScreenAndLight.apk`. Any app signed with that key can get system rights, so only install apps you trust.
- The Android security updates end in August 2021. Only the web engine is newer.
- Startup verification (dm-verity) is turned off, because the system is modified.
- If you pass your adb key to `build.sh`, that PC can control the reader without asking. Never share images built that way.

## What you need

- The reader, charged above 50%, and a backup of your books
- Windows with the [Rockchip driver](https://goodereader.com/blog/guides/boyue/Mars-Android%208.1UpgradeInstruction-20200819EG.pdf) from Boyue's guide, and [adb](https://developer.android.com/tools/releases/platform-tools)
- **The reader already on Boyue's Android 8.1.** Follow Boyue's guide first if it still runs Android 6. The partitions differ. Keep that firmware: flashing it again is your way back.
- WSL or Linux with `python3 xz-utils e2fsprogs attr`, and about 15 GB free
- For the apps: a JDK, Python, and Git Bash or Linux

| File | Checksum (SHA-256) |
|---|---|
| `update-10456.img`, from Boyue's 8.1 download (V3.0.0-2020102111) | `20d38e493dc87d5098daebb84c479abf22fd2fafdf3a1432bddeb9930ba3ac56` |
| [`lineage-17.1-20210808-UNOFFICIAL-treble_arm64_avS.img.xz`](https://sourceforge.net/projects/andyyan-gsi/files/lineage-17.x/lineage-17.1-20210808-UNOFFICIAL-treble_arm64_avS.img.xz/download) by AndyYan | `636a5d7aed365d909abb00f02aff3fc4c547d98cd338e1781118756b08b550ac` |

## Build

```bash
./fetch-tools.sh
./screenandlight/build.sh
./vendor/nophone/build.sh; ./vendor/eglfix/build.sh   # needs: pip install ziglang
./koreader/build.sh
sudo WEBVIEW=tools/webview.apk ./build.sh update-10456.img lineage-17.1-20210808-UNOFFICIAL-treble_arm64_avS.img.xz out/ScreenAndLight.apk ~/.android/adbkey.pub
```

`WEBVIEW` is optional. It replaces the 2021 web engine (91) with LineageOS's build of version 159 from December 2026, which Readest and other web-based apps need. To renew it later, change the checksum, size and folder name in `fetch-tools.sh` and `build.sh`.

The last argument is optional but recommended: it turns on USB debugging for your PC from the first start, so you can still find the cause if the screen doesn't work. On Windows the key is `%USERPROFILE%\.android\adbkey.pub`.

## Install

In PowerShell, with the reader connected:

```powershell
.\flash\flash.ps1 -Wipe
```

If adb can't reach the reader, put it into loader mode by hand: leave the cable in the PC, push a pin into the hole next to the USB port, and restart with the power button while holding the pin. A robot with "No command" is recovery mode; it means USB wasn't detected in time, so try again.

The script only writes the partitions it knows and reads each one back. It never touches the bootloader or the `wbf` partition, which holds your screen's factory calibration.

### Linux

With `rkdeveloptool` and `python3` installed (the script only uses the standard library), put the reader into loader mode (`adb reboot loader`, or the pin hole) and run from the repository root:

```bash
sudo apt-get install -y rkdeveloptool adb   # Debian/Ubuntu
sudo ./flash/flash-linux.py --check
sudo ./flash/flash-linux.py --wipe                        # Android 10 images in out/
sudo ./flash/flash-linux.py --dir out/android14 --wipe    # Android 14 images
```

For later updates, pass `--parts vendor` (or `system,boot,resource`) with the same `--dir`. Run with `--help` for all options; the script checks `SHA256SUMS`, verifies every written partition by reading it back, and never touches the bootloader or `wbf`.

After the first start:

```powershell
adb install out\koreader-likebook.apk
adb shell settings put global window_animation_scale 0
adb shell settings put global transition_animation_scale 0
adb shell settings put global animator_duration_scale 0
adb shell "echo 'webview --disable-gpu-rasterization' > /data/local/tmp/webview-command-line"
```

The last line is for the newer web engine: the old graphics chip sometimes garbles parts of a page, so text is drawn by the processor instead.

Then edit the quick settings and add **Warm light**, **Refresh mode** and **Refresh screen**. [inkOS](https://github.com/gezimos/inkOS) is a good home screen for e-ink. [Readest](https://github.com/readest/readest) opens and turns pages with the newer web engine below, and shows a broken layout without it.

To update later without losing data, use `.\flash\flash.ps1 -Parts vendor` (or `system`, `boot`, `resource`).

## What the patches do

| Part | Problem | Change |
|---|---|---|
| `android.hardware.graphics.composer@2.1.so` | Boyue inserted its own call into the display interface, which shifts four standard calls by one | Move Boyue's call to the end |
| `hwcomposer.rk30board.so` | Waits for a vblank signal that e-ink never sends, 3 seconds per frame | Use the driver's own 17 Hz timer |
| `hwcomposer.rk30board.so` | Ignores most values of `sys.by.updatemode` | Accept every refresh mode, but leave the driver's own standby and power-off modes alone (otherwise it redraws forever with the screen off and the reader never sleeps) |
| `libEGL_POWERVR_ROGUE.so` | Offers no multisampled off-screen setup, so apps made with recent Flutter versions crash at start | A small library in front of the driver asks again without multisampling (`vendor/eglfix`) |
| Phone parts | The reader has no modem, but Android starts its phone services | Phone features removed (`vendor/likebook-nophone.xml`, `vendor/nophone`) |
| `libhwui.so` | The old PowerVR driver reports a harmless error, and Android 10 closes the app | Log the error and carry on |
| `boot`, `resource` | dm-verity rejects a modified system | Remove the `verify` flag from the device tree |
| `vendor` | Android 10 needs the library version, screen rotation and device name | Add properties, a warm light rule and the ScreenAndLight app |

Every binary change is listed in [`scripts/patches.json`](scripts/patches.json), and for Android 14 in [`android14/patches.json`](android14/patches.json).

Reading apps can request a full refresh by sending the broadcast `org.likebook.ink.FULL_REFRESH` to `org.likebook.ink` just before drawing a page.

## Credits

[LineageOS](https://lineageos.org), [phhusson](https://github.com/phhusson/treble_experimentations) and AndyYan for the generic image, [KOReader](https://github.com/koreader/koreader), and the [MobileRead](https://www.mobileread.com/forums/showthread.php?t=333824) community.

The scripts are under the MIT license. KOReader is under the AGPL-3.0. Firmware and trademarks belong to their owners. This project is not connected to Boyue.
