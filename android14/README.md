# Android 14 for the Likebook Mars

LineageOS 21 (Android 14, security updates of December 2026) on the reader's original 4.4 kernel and Android 8.1 drivers. Build the Android 10 images first: this build takes the 8.1-era libraries, the USB debugging program and the battery service from them.

> **Read this first**
> - **Installing erases the reader**, and it was tested on one device only.
> - **Your data is not encrypted.** Anyone who gets hold of the reader can read it.
> - SELinux blocks violations once Android has started; during start-up it only logs them. Startup verification is off. The kernel (4.4.103, built in October 2020) and Boyue's Android 8.1 drivers get no security updates.
> - The LineageOS image is signed with a public test key. Only install apps you trust.
> - If you pass your adb key to the build, never share the resulting images.

## State

Tested on one T80D: starting, screen, touch, white and warm light, sleep and wake, Wi-Fi, KOReader, Readest (web engine 159), files, browser. Bluetooth switches on, and Android sees the speaker.

With SELinux blocking on, the reader ran for two hours without the start-up watchdog stepping in, and full refresh requests still reached the display setting.

Not tested: deep sleep and battery life away from a charger, Bluetooth connections, SD card, going back to Android 10 from here. The fix that lets the reader sleep is in place, and with the screen off nothing is redrawn or keeps it awake, but the sleep itself has not been measured.

Known problem: Readest crashed once in the background, in its drawing code. The cause is unknown, and it could not be repeated.

The changes of 26 December 2026 (sleep pictures, Wi-Fi off during sleep, no phone parts, EGL and video fixes, SELinux blocking) were tested as edits to an existing image. The changed build scripts have not been run from start to finish yet.

Memory: with KOReader, Readest, the browser, the file manager and the settings open, about 590 MB of 2 GB were still available. Android runs in its low-memory mode (`ro.config.low_ram`), so background apps may reload.

## Build

You need WSL or Linux with `patchelf secilc binutils` in addition to the tools for Android 10, about 15 GB free, and Python with `pip install ziglang` for the two small programs.

| File | SHA-256 |
|---|---|
| `lineage-21.0-20261220-UNOFFICIAL-arm64_bvN.img.gz` by [AndyYan](https://sourceforge.net/projects/andyyan-gsi/files/) | `466edaa14aa87b7187839ced6d656ab945e2a3ba3a9ad317eb167589889e26f1` |

```bash
./android14/native.sh
sudo ./android14/build.sh update-10456.img lineage-21.0-20261220-UNOFFICIAL-arm64_bvN.img.gz ~/.android/adbkey.pub
```

The result is in `out/android14`. Pass your adb key: without it you can't look for the cause if the screen stays dark.

## Install

In PowerShell, with the reader connected:

```powershell
.\flash\flash.ps1 -Dir .\out\android14 -Wipe
```

The first start takes a few minutes. Then:

```powershell
adb install out\koreader-likebook.apk
adb shell appops set org.koreader.launcher MANAGE_EXTERNAL_STORAGE allow
adb shell settings put global window_animation_scale 0
adb shell settings put global transition_animation_scale 0
adb shell settings put global animator_duration_scale 0
adb shell "echo 'webview --disable-gpu-rasterization' > /data/local/tmp/webview-command-line"
```

[Readest](https://github.com/readest/readest) and the [inkOS](https://github.com/gezimos/inkOS) home screen work unchanged.

To go back, build the Android 10 images and install them with `-Wipe`. That erases the reader again. It has not been tried from Android 14.

## If it doesn't start

A small start program ([`start/init.c`](start/init.c)) runs before Android. If Android hasn't finished starting after 15 minutes, it writes the kernel log and the list of running programs to the cache partition and restarts into loader mode, where the reader can be flashed again. The screen is black in loader mode. If the reader shows a robot with "No command", use the pin method from the [main page](../README.md#install).

## What had to change, and why

| Problem | Change |
|---|---|
| The image has 2.55 GB, the partition 2 GB | Leave out packed duplicates of system modules, library sets for other Android versions, and apps for hardware the reader lacks |
| Android 14 dropped support for 8.1 drivers | Add the 8.1 library set (VNDK 27) and generated security rules (`27.0.cil`) |
| Android 14 can't start from Boyue's ramdisk | A start program mounts system and vendor, then hands over to Android's own `init` |
| Boyue's hardware setup lies in the old ramdisk | Rebuild it as a vendor file from Boyue's own files ([`start-files.json`](start-files.json) holds only our lines and references) |
| No battery service: the system restarts in a loop | Bring along Android 10's `healthd`, registered under the name Android 14 asks for |
| The kernel has no asynchronous I/O: no USB debugging | Bring along Android 10's `adbd` |
| The key service waits forever for the vendor's patch level | Set `ro.vendor.build.security_patch` |
| The 2017 binder driver doesn't say who is calling: the key service refuses everyone | [`keystore/sidfix.c`](keystore/sidfix.c) looks the caller up by process |
| **The screen keeps showing the boot logo while Android runs** | The 8.1 display service reported success for frames it had never prepared. One instruction makes it always prepare |
| The old graphics driver reports harmless errors, and Android closes the app | Log them and carry on |
| Video and configuration services are stopped by their system call filters | Write the filters in the old format, and allow calls Android 14's C library makes |
| MP4 video doesn't play: the video service can't load a system library, and the graphics driver refuses Android 14's video buffers | Add the 8.1 library, and hide Boyue's video decoders so apps use Android's own (720p H.264 decodes at about 40 frames a second). The built-in browser still refuses H.264 |
| SELinux couldn't block: rules for the added programs and 8.1 drivers were missing, and KOReader's screen stayed black | [`selinux/likebook.cil`](selinux/likebook.cil) adds the rules, and the whole graphics driver is labelled for use by apps. To turn blocking off: `adb shell setprop persist.debug.likebook.enforce 0`, then restart |
| The equaliser app (AudioFX) crashes in a loop | Leave it out |

The kernel also lacks eBPF, so data usage per app isn't counted.

### Notes for further work

- **Screenshots prove nothing about the panel.** They show what Android drew. To see whether frames arrive, compare `adb shell "dumpsys SurfaceFlinger | grep num_frames"` before and after changing the screen.
- Change `boot` and `resource` together: both hold the device tree.
- `flash.ps1 -Dir .\out\android14 -Parts vendor` updates one part and keeps your data.
- The ramdisk's length has to be a multiple of 4, or the bootloader starts recovery instead.
