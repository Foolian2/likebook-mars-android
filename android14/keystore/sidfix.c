// The 2017 binder driver does not send the caller's SELinux label (BR_TRANSACTION_SEC_CTX), so libbinder returns null
// and keystore2 refuses every request. Look the label up from the caller's process instead, as servicemanager does.
extern int AIBinder_getCallingPid(void);
extern int getpidcon(int pid, char **ctx);
extern void freecon(char *ctx);
#define N 64
static char buf[N][256]; static unsigned next;
__attribute__((visibility("default"))) const char *AIBinder_getCallingSid(void) {
    char *c = 0; int pid = AIBinder_getCallingPid();
    if (pid <= 0 || getpidcon(pid, &c) || !c) return 0;
    char *b = buf[__atomic_fetch_add(&next, 1, __ATOMIC_RELAXED) % N]; unsigned i = 0;
    while (c[i] && i < 255) { b[i] = c[i]; i++; }
    int ok = !c[i]; b[i] = 0; freecon(c); return ok ? b : 0; }
