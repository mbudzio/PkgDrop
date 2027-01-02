/*
 * pkgdrop-probe: checks whether a program started through GoldHEN's BinLoader (port 9090) can reach the PS4's own
 * download service. It installs nothing, starts no download and never calls the service: it only looks its functions up.
 *
 * It waits 30 seconds for one connection to port 9096, reports there line by line and returns. Each step is announced
 * before it runs, so the last line shows where a console that stopped got to. The two libraries stay loaded in the
 * loader's process until the console restarts, because unloading them could pull them from under someone else.
 *
 * Functions are found by name, never by address, so nothing here depends on the system version.
 *
 * SPDX-License-Identifier: MIT
 */
typedef unsigned long u64;
typedef long i64;
typedef unsigned int u32;
typedef unsigned short u16;

enum { SYS_close = 6, SYS_accept = 30, SYS_socket = 97, SYS_bind = 104, SYS_setsockopt = 105, SYS_listen = 106,
       SYS_sendto = 133, SYS_poll = 209, SYS_dlsym = 591, SYS_get_list = 592, SYS_get_info = 593 };
enum { PORT = 9096, WAIT_MS = 30000, EINTR = 4, MODULES = 128 };

struct module { u64 size; char name[32]; char rest[0x138]; };
_Static_assert(sizeof(struct module) == 0x160, "module info layout");

typedef int load_fn(const char *path, u64 args, const void *argp, u32 flags, void *opt, int *result);

static i64 sys6(i64 n, i64 a, i64 b, i64 c, i64 d, i64 e)
{
    i64 r;
    unsigned char failed;
    register i64 r10 __asm__("r10") = d;
    register i64 r8 __asm__("r8") = e;
    register i64 r9 __asm__("r9") = 0;
    __asm__ volatile("syscall" : "=a"(r), "=@ccc"(failed), "+d"(c), "+r"(r10), "+r"(r8), "+r"(r9)
                     : "a"(n), "D"(a), "S"(b) : "rcx", "r11", "memory");
    return failed ? -r : r;
}

static i64 sys(i64 n, i64 a, i64 b, i64 c) { return sys6(n, a, b, c, 0, 0); }

static void say(i64 c, const char *s)
{
    u64 n = 0;
    while (s[n]) n++;
    while (n) {
        i64 w = sys6(SYS_sendto, c, (i64)s, (i64)n, 0x20000, 0); /* MSG_NOSIGNAL */
        if (w <= 0) return;
        s += w;
        n -= (u64)w;
    }
}

static void hex(i64 c, u32 v)
{
    char t[12];
    t[0] = '0'; t[1] = 'x'; t[10] = '\n'; t[11] = 0;
    for (int i = 9; i > 1; i--, v >>= 4) t[i] = (char)((v & 15) < 10 ? '0' + (v & 15) : 'a' + (v & 15) - 10);
    say(c, t);
}

static int starts(const char *s, const char *with)
{
    while (*with) if (*s++ != *with++) return 0;
    return 1;
}

static void *find(int module, const char *name)
{
    void *p = 0;
    return sys(SYS_dlsym, module, (i64)name, (i64)&p) == 0 ? p : 0;
}

/* `names` holds names separated by zeros and ends with an empty one. */
static int functions(i64 c, int module, const char *names)
{
    int missing = 0;
    while (*names) {
        int ok = find(module, names) != 0;
        say(c, ok ? "  ok       " : "  MISSING  ");
        say(c, names);
        say(c, "\n");
        missing += !ok;
        while (*names++) { }
    }
    return missing;
}

static int library(i64 c, load_fn *load, int loaded, const char *path, const char *names)
{
    say(c, path);
    if (loaded >= 0) say(c, "\n  already loaded\n");
    else {
        say(c, "\n  loading... ");
        loaded = load(path, 0, 0, 0, 0, 0);
        hex(c, (u32)loaded);
        if (loaded < 0) return 1;
    }
    return functions(c, loaded, names);
}

static void probe(i64 c)
{
    int list[MODULES];
    u64 count = 0;
    int kernel = -1, bgft = -1, inst = -1;
    say(c, "pkgdrop-probe 1\nlisting modules... ");
    i64 r = sys(SYS_get_list, (i64)list, MODULES, (i64)&count);
    hex(c, (u32)r);
    if (r != 0) goto failed;
    for (u32 i = 0; i < (u32)count && i < MODULES; i++) {
        struct module m;
        for (volatile char *p = (char *)&m; p < (char *)(&m + 1); p++) *p = 0;
        m.size = sizeof m;
        if (sys(SYS_get_info, list[i], (i64)&m, 0) != 0) continue;
        m.name[31] = 0;
        say(c, "  ");
        say(c, m.name);
        say(c, "\n");
        if (starts(m.name, "libkernel")) kernel = list[i];
        if (starts(m.name, "libSceBgft")) bgft = list[i];
        if (starts(m.name, "libSceAppInstUtil")) inst = list[i];
    }
    if (kernel < 0) { say(c, "no libkernel\n"); goto failed; }
    load_fn *load = (load_fn *)find(kernel, "sceKernelLoadStartModule");
    if (!load) { say(c, "no sceKernelLoadStartModule\n"); goto failed; }

    int bad = library(c, load, bgft, "/system/common/lib/libSceBgft.sprx",
        "sceBgftServiceIntInit\0sceBgftServiceIntDownloadRegisterTask\0sceBgftServiceIntDebugDownloadRegisterPkg\0"
        "sceBgftServiceDownloadStartTask\0sceBgftServiceDownloadPauseTask\0sceBgftServiceDownloadResumeTask\0"
        "sceBgftServiceDownloadStopTask\0sceBgftServiceDownloadGetProgress\0"
        "sceBgftServiceIntDownloadUnregisterTask\0");
    bad += library(c, load, inst, "/system/common/lib/libSceAppInstUtil.sprx",
        "sceAppInstUtilInitialize\0sceAppInstUtilAppExists\0");
    say(c, bad ? "RESULT: something is missing\n" : "RESULT: everything found\n");
    return;
failed:
    say(c, "RESULT: failed\n");
}

__attribute__((used, force_align_arg_pointer, section(".text.start"))) int _start(void)
{
    struct { unsigned char len, family; u16 port; u32 addr; u64 zero; } at = { 16, 2, (u16)((PORT & 255) << 8 | PORT >> 8), 0, 0 };
    struct { int fd; short events, revents; } wait = { 0, 1, 0 };
    int on = 1;
    i64 n, s = sys(SYS_socket, 2, 1, 0);
    if (s < 0) return 1;
    sys6(SYS_setsockopt, s, 0xffff, 4, (i64)&on, sizeof on); /* SO_REUSEADDR */
    wait.fd = (int)s;
    if (sys(SYS_bind, s, (i64)&at, sizeof at) == 0 && sys(SYS_listen, s, 1, 0) == 0) {
        do n = sys(SYS_poll, (i64)&wait, 1, WAIT_MS); while (n == -EINTR);
        if (n == 1 && (wait.revents & 1)) {
            i64 c = sys(SYS_accept, s, 0, 0);
            if (c >= 0) {
                sys6(SYS_setsockopt, c, 0xffff, 0x800, (i64)&on, sizeof on); /* SO_NOSIGPIPE */
                probe(c);
                sys(SYS_close, c, 0, 0);
            }
        }
    }
    sys(SYS_close, s, 0, 0);
    return 0;
}
