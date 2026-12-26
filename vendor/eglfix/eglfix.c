/* Sits in front of the PowerVR EGL driver. The driver has multisampled configs for windows but none for off-screen (pbuffer) surfaces, and answers such a
   request with zero configs. Flutter's Impeller asks for exactly that and crashes. So: ask again without samples. Everything else goes straight to the driver. */
typedef unsigned U; typedef int I; void *dlsym(void *, const char *);
#ifdef __LP64__
#define NEXT ((void *)-1L)
#else
#define NEXT ((void *)0xfffffffe)
#endif
enum { NONE = 0x3038, SAMPLES = 0x3031, SAMPLE_BUFFERS = 0x3032, SURFACE_TYPE = 0x3033, PBUFFER_BIT = 1 };
U eglChooseConfig(void *d, const I *a, void **c, I n, I *m) {
  static U (*real)(void *, const I *, void **, I, I *); if (!real) real = dlsym(NEXT, "eglChooseConfig");
  if (!real) return 0;
  U ok = real(d, a, c, n, m); if (!ok || !m || *m || !a) return ok;
  I b[64], i = 0, pbuffer = 0, samples = 0;
  for (; a[i] != NONE; i += 2) {
    if (i >= 62) return ok;
    b[i] = a[i]; b[i + 1] = a[i + 1];
    if (a[i] == SURFACE_TYPE && (a[i + 1] & PBUFFER_BIT)) pbuffer = 1;
    if ((a[i] == SAMPLES || a[i] == SAMPLE_BUFFERS) && a[i + 1] > 0) { b[i + 1] = 0; samples = 1; }
  }
  b[i] = NONE; return pbuffer && samples ? real(d, b, c, n, m) : ok;
}
