/*
 * pkgdrop-storage: reports the free space of a PS4's drives as one line of JSON.
 *
 * Two builds from this file:
 *   pkgdrop-storage.elf  for an ELF loader such as elfldr (port 9021): prints to the loader's connection and exits.
 *   pkgdrop-storage.bin  for GoldHEN's BinLoader (port 9090): stays in memory and sends a fresh line to everyone who
 *                        connects to port 9095. It returns when nobody has asked for a minute. It never exits,
 *                        because the process belongs to the loader.
 *
 * It uses a few FreeBSD system calls with fixed numbers and no libraries or kernel offsets, so nothing here depends
 * on the system version. It doesn't open, create or change any file.
 *
 * SPDX-License-Identifier: MIT
 */
typedef unsigned long u64;
typedef long i64;
typedef unsigned int u32;

typedef unsigned short u16;

enum { SYS_exit = 1, SYS_write = 4, SYS_close = 6, SYS_accept = 30, SYS_socket = 97, SYS_bind = 104, SYS_setsockopt = 105,
       SYS_listen = 106, SYS_sendto = 133, SYS_poll = 209, SYS_statfs = 396 };

/* The start of FreeBSD's struct statfs. The names after f_fsid vary between headers and aren't used. */
struct fs {
    u32 version, type;
    u64 flags, bsize, iosize, blocks, bfree;
    i64 bavail;
    u64 files;
    i64 ffree;
    u64 io[4], spare[10];
    u32 namemax, owner;
    u64 fsid;
};
_Static_assert(sizeof(struct fs) == 200, "statfs layout");

/* The kernel writes its whole struct (472 bytes on FreeBSD 9), so there's plenty of room after the part that is used. */
union fsbuf { struct fs s; u64 room[512]; };

#define STATFS_VERSION 0x20030518u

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

struct out { char b[1280]; u64 n; };

static void put(struct out *o, const char *s)
{
    while (*s && o->n < sizeof o->b) o->b[o->n++] = *s++;
}

static void num(struct out *o, u64 v)
{
    char t[21];
    int i = 20;
    t[20] = 0;
    do { t[--i] = (char)('0' + v % 10); v /= 10; } while (v);
    put(o, t + i);
}

static int query(const char *path, union fsbuf *f)
{
    for (volatile u64 *p = f->room; p < f->room + 512; p++) *p = 0;
    return sys(SYS_statfs, (i64)path, (i64)f, 0) == 0 && f->s.version == STATFS_VERSION && f->s.bsize && f->s.blocks
        && f->s.bfree <= f->s.blocks && f->s.blocks <= ~0ul / f->s.bsize;
}

static void volume(struct out *o, const char *path, const union fsbuf *f, int *count)
{
    /* bavail is negative once only the system's reserve is left. */
    u64 free = f->s.bavail > 0 ? (u64)f->s.bavail : 0;
    if (free > f->s.bfree) free = f->s.bfree;
    put(o, (*count)++ ? ",{\"path\":\"" : "{\"path\":\"");
    put(o, path);
    /* The PS4 shows the size without the system's reserve: what is used plus what can still be used. */
    put(o, "\",\"total\":"); num(o, (f->s.blocks - f->s.bfree + free) * f->s.bsize);
    put(o, ",\"free\":"); num(o, free * f->s.bsize);
    put(o, "}");
}

static int collect(struct out *o)
{
    union fsbuf f;
    int count = 0;
    o->n = 0;
    put(o, "{\"pkgdrop_storage\":1,\"volumes\":[");
    if (query("/user", &f)) volume(o, "/user", &f, &count);

    /* Without a drive these folders belong to the system's own file system, which has the same id as /mnt. */
    if (query("/mnt", &f)) {
        u64 none = f.s.fsid;
        char ext[] = "/mnt/ext0", usb[] = "/mnt/usb0";
        for (int i = 0; i < 2; i++) {
            ext[8] = (char)('0' + i);
            if (query(ext, &f) && f.s.fsid != none) volume(o, ext, &f, &count);
        }
        for (int i = 0; i < 8; i++) {
            usb[8] = (char)('0' + i);
            if (query(usb, &f) && f.s.fsid != none) volume(o, usb, &f, &count);
        }
    }
    put(o, "]}\n");
    return count;
}

#ifdef SHARED_PROCESS

enum { PORT = 9095, WAIT_MS = 60000, EINTR = 4 };

static void answer(i64 c)
{
    struct out o;
    int on = 1;
    collect(&o);
    /* A client that has already left must not raise SIGPIPE in the loader's process. */
    sys6(SYS_setsockopt, c, 0xffff, 0x800, (i64)&on, sizeof on); /* SO_NOSIGPIPE */
    for (u64 done = 0; done < o.n;) {
        i64 w = sys6(SYS_sendto, c, (i64)(o.b + done), (i64)(o.n - done), 0x20000, 0); /* MSG_NOSIGNAL */
        if (w <= 0) break;
        done += (u64)w;
    }
}

__attribute__((used, section(".text.start"))) int _start(void)
{
    struct { unsigned char len, family; u16 port; u32 addr; u64 zero; } at = { 16, 2, (u16)((PORT & 255) << 8 | PORT >> 8), 0, 0 };
    struct { int fd; short events, revents; } wait = { 0, 1, 0 };
    int on = 1;
    i64 s = sys(SYS_socket, 2, 1, 0);
    if (s < 0) return 1;
    sys6(SYS_setsockopt, s, 0xffff, 4, (i64)&on, sizeof on); /* SO_REUSEADDR */
    wait.fd = (int)s;
    /* If the port is taken, an earlier copy is still running and this one isn't needed. */
    if (sys(SYS_bind, s, (i64)&at, sizeof at) == 0 && sys(SYS_listen, s, 4, 0) == 0) {
        for (;;) {
            i64 n = sys(SYS_poll, (i64)&wait, 1, WAIT_MS);
            if (n == -EINTR) continue;
            if (n != 1 || !(wait.revents & 1)) break;
            i64 c = sys(SYS_accept, s, 0, 0);
            if (c < 0) break;
            answer(c);
            sys(SYS_close, c, 0, 0);
        }
    }
    sys(SYS_close, s, 0, 0);
    return 0;
}

#else

__attribute__((noreturn, used, section(".text.start"))) void _start(void)
{
    struct out o;
    int count = collect(&o);
    for (u64 done = 0; done < o.n;) {
        i64 w = sys(SYS_write, 1, (i64)(o.b + done), (i64)(o.n - done));
        if (w <= 0) break;
        done += (u64)w;
    }
    for (;;) sys(SYS_exit, count ? 0 : 1, 0, 0);
}

#endif
