// First program in the ramdisk: mounts system as / and vendor, starts a watchdog, then runs Android's own init.
// If Android has not finished starting in time, the watchdog saves logs to the cache partition and restarts into loader mode.
#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/klog.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/sysmacros.h>
#include <time.h>
#include <unistd.h>
#ifndef LIMIT
#define LIMIT 900   // seconds until the watchdog gives up; the first start is slow
#endif
static int kmsg = -1;
static void say(const char *f, ...) { char b[400]; int n = snprintf(b, sizeof b, "<3>start14: "); va_list a; va_start(a, f); n += vsnprintf(b + n, sizeof b - n - 1, f, a); va_end(a); if (n > (int)sizeof b - 2) n = sizeof b - 2; b[n++] = '\n'; if (kmsg >= 0) write(kmsg, b, n); }
static void loader(void) { sync(); syscall(SYS_reboot, 0xfee1dead, 672274793, 0xA1B2C3D4, "loader"); for (;;) pause(); }
static void nap(int ms) { struct timespec t = { ms / 1000, (ms % 1000) * 1000000L }; nanosleep(&t, 0); }
static dev_t find(const char *name) {   // partition by name, from sysfs
    char want[64], p[300], b[1024]; snprintf(want, sizeof want, "PARTNAME=%s\n", name);
#ifdef EMULATOR   // stock kernels do not report PARTNAME
    snprintf(want, sizeof want, "DEVNAME=vda%d\n", !strcmp(name, "cache") ? 11 : !strcmp(name, "system") ? 12 : 14);
#endif
    DIR *d = opendir("/sys/class/block"); struct dirent *e; dev_t r = 0; if (!d) return 0;
    while (!r && (e = readdir(d))) { snprintf(p, sizeof p, "/sys/class/block/%s/uevent", e->d_name); int f = open(p, O_RDONLY); if (f < 0) continue;
        int n = read(f, b, sizeof b - 2); close(f); if (n <= 0) continue; if (b[n - 1] != '\n') b[n++] = '\n'; b[n] = 0;
        char *q = strstr(b, want), *x = strstr(b, "MAJOR="), *y = strstr(b, "MINOR="); if (q && x && y) r = makedev(atoi(x + 6), atoi(y + 6)); }
    closedir(d); return r; }
static int node(const char *name, const char *path) { for (int i = 0; i < 300; i++) { dev_t d = find(name); if (d) { unlink(path); if (!mknod(path, S_IFBLK | 0600, d)) return 0; say("mknod %s: %s", name, strerror(errno)); return -1; } nap(100); } say("no partition %s", name); return -1; }
static void put(const char *dst, int src) { char b[65536]; int n, o = open(dst, O_WRONLY | O_CREAT | O_TRUNC, 0644); if (o >= 0) { while ((n = read(src, b, sizeof b)) > 0) write(o, b, n); fsync(o); close(o); } close(src); }
static void savelog(void) {   // runs in the old root, where /c is the cache partition
    static char b[2 << 20]; int n = klogctl(3, b, sizeof b), o = open("/c/a14-kernel.txt", O_WRONLY | O_CREAT | O_TRUNC, 0644); if (o >= 0) { if (n > 0) write(o, b, n); fsync(o); close(o); }
    int f = open("/proc/1/mounts", O_RDONLY); if (f >= 0) put("/c/a14-mounts.txt", f); f = open("/proc/cmdline", O_RDONLY); if (f >= 0) put("/c/a14-cmdline.txt", f);
    o = open("/c/a14-processes.txt", O_WRONLY | O_CREAT | O_TRUNC, 0644); DIR *d = opendir("/proc"); struct dirent *e;
    while (d && o >= 0 && (e = readdir(d))) if (e->d_name[0] > '0' && e->d_name[0] <= '9') { char p[300], c[200]; snprintf(p, sizeof p, "/proc/%s/cmdline", e->d_name); int g = open(p, O_RDONLY); if (g < 0) continue; int m = read(g, c, sizeof c - 1); close(g); if (m > 0) { for (int i = 0; i < m; i++) if (!c[i]) c[i] = ' '; c[m] = 0; dprintf(o, "%s %s\n", e->d_name, c); } }
    if (o >= 0) { fsync(o); close(o); } if (d) closedir(d); }
static void watchdog(void) {
    if (syscall(SYS_unshare, 0x20000)) say("unshare: %s", strerror(errno)); mount(0, "/", 0, MS_REC | MS_PRIVATE, 0); umount2("/n/vendor", MNT_DETACH); umount2("/n", MNT_DETACH); setsid(); for (int s = 0; s < LIMIT; s += 5) { nap(5000); if (!access("/c/a14-started", F_OK)) { say("Android started"); savelog(); umount("/c"); _exit(0); } if (s % 15 == 10) savelog(); }
    say("Android did not start in %d s, restarting into loader mode", LIMIT); savelog(); umount("/c"); loader(); }
int main(void) {
    umask(0); mkdir("/proc", 0755); mkdir("/sys", 0755); mkdir("/dev", 0755); mkdir("/n", 0755); mkdir("/c", 0755); mkdir("/b", 0700);
    mount("proc", "/proc", "proc", 0, 0); mount("sysfs", "/sys", "sysfs", 0, 0); mknod("/dev/kmsg", S_IFCHR | 0600, makedev(1, 11)); kmsg = open("/dev/kmsg", O_WRONLY | O_CLOEXEC); say("running");
    int cache = node("cache", "/b/c") || mount("/b/c", "/c", "ext4", MS_NOATIME, ""); if (cache) say("cache: %s", strerror(errno)); else unlink("/c/a14-started");
    if (node("system", "/b/s") || mount("/b/s", "/n", "ext4", MS_RDONLY, "")) { say("system: %s", strerror(errno)); goto fail; }
    if (node("vendor", "/b/v") || mount("/b/v", "/n/vendor", "ext4", MS_RDONLY, "")) { say("vendor: %s", strerror(errno)); goto fail; }
    if (!cache) { pid_t p = fork(); if (!p) { watchdog(); } say("watchdog %d", p); }   // stays in the old root through its own mount namespace
    nap(500);
    umount2("/proc", MNT_DETACH); umount2("/sys", MNT_DETACH);
    if (chdir("/n") || mount(".", "/", 0, MS_MOVE, 0) || chroot(".") || chdir("/")) { say("switch: %s", strerror(errno)); goto fail; }
    say("starting Android's init"); execl("/system/bin/init", "/system/bin/init", (char *)0); say("exec: %s", strerror(errno));
fail: nap(3000); savelog(); loader(); }
