// Loads the ELF the way elfldr does and answers its FreeBSD system calls through ptrace. Linux x86-64 only, for tests.
#define _GNU_SOURCE
#include <elf.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <signal.h>
#include <unistd.h>
#include <sys/mman.h>
#include <sys/ptrace.h>
#include <sys/uio.h>
#include <sys/user.h>
#include <sys/wait.h>
struct fs { unsigned version, type; unsigned long flags, bsize, iosize, blocks, bfree; long bavail; unsigned long files; long ffree; unsigned long io[4], spare[10]; unsigned namemax, owner; unsigned long fsid; char rest[2400]; };
// Stands in for sceKernelLoadStartModule; the forked program calls it directly.
static int refuse;
static int fake_load(const char *p, unsigned long a, const void *b, unsigned f, void *o, int *r) {
  if (((unsigned long)__builtin_frame_address(0) & 15) || a || b || f || o || r) __builtin_trap();
  return refuse ? (int)0x80020002 : strstr(p, "Bgft") ? 0x60 : strstr(p, "AppInstUtil") ? 0x61 : -1;
}
int main(int c, char **v) {
  refuse = !strcmp(v[2], "refuse");
  const char *mode = v[2]; FILE *f = fopen(v[1], "rb"); static unsigned char e[1 << 20]; size_t n = fread(e, 1, sizeof e, f); int raw = e[0] != 0x7f; (void)c;
  Elf64_Ehdr *h = (void *)e; Elf64_Phdr *p = (void *)(e + h->e_phoff); int out[2]; if (pipe(out)) return 9;
  pid_t k = fork();
  if (!k) {
    unsigned char *m = mmap(0, 1 << 16, 7, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0); memset(m, 0xA5, 1 << 16);
    if (raw) memcpy(m, e, n); else for (int i = 0; i < h->e_phnum; i++) if (p[i].p_type == PT_LOAD) memcpy(m + p[i].p_vaddr, e + p[i].p_offset, p[i].p_filesz);
    mprotect(m, 1 << 16, PROT_READ | PROT_EXEC);
    ptrace(PTRACE_TRACEME, 0, 0, 0); raise(SIGSTOP); int rr = raw ? ((int (*)(void))m)() : (((void (*)(void))(m + h->e_entry))(), 99); syscall(1000, rr); _exit(98);
  }
  int st, calls = 0, writes = 0; waitpid(k, &st, 0);
  for (;;) {
    ptrace(PTRACE_SYSCALL, k, 0, 0); waitpid(k, &st, 0);
    if (!WIFSTOPPED(st) || WSTOPSIG(st) != SIGTRAP) { fprintf(stderr, "crashed, status %x\n", st); return 8; }
    struct user_regs_struct r; ptrace(PTRACE_GETREGS, k, 0, &r);
    long nr = r.orig_rax; calls++;
    if (nr == 1000) { fprintf(stderr, "[returned %lld, %d calls]\n", r.rdi, calls); kill(k, SIGKILL); return (int)r.rdi; }
    { // network calls run for real, with FreeBSD numbers and constants translated
      long to = nr == 97 ? 41 : nr == 105 ? 54 : nr == 104 ? 49 : nr == 106 ? 50 : nr == 209 ? 7 : nr == 30 ? 43 : nr == 133 ? 44 : nr == 6 ? 3 : 0;
      if (to) {
        struct user_regs_struct z = r; z.orig_rax = to;
        if (nr == 209 && getenv("WAIT")) { if (r.rdx != 60000) return 4; z.rdx = atoi(getenv("WAIT")); }
        if (nr == 105) { if (r.rsi != 0xffff) return 4; z.rsi = 1; z.rdx = r.rdx == 4 ? 2 : 9; }
        if (nr == 133) { if (r.r10 != 0x20000) return 4; z.r10 = 0x4000; }
        if (nr == 104) { unsigned short fam = 2; struct iovec a = {&fam, 2}, b = {(void *)r.rsi, 2}; unsigned short was; struct iovec w = {&was, 2}; process_vm_readv(k, &w, 1, &b, 1, 0); if (was != 0x0210) return 4; process_vm_writev(k, &a, 1, &b, 1, 0); }
        ptrace(PTRACE_SETREGS, k, 0, &z); ptrace(PTRACE_SYSCALL, k, 0, 0); waitpid(k, &st, 0);
        if (!WIFSTOPPED(st) || WSTOPSIG(st) != SIGTRAP) { fprintf(stderr, "signal %d\n", WSTOPSIG(st)); return 8; }
        struct user_regs_struct x; ptrace(PTRACE_GETREGS, k, 0, &x); long v2 = (long)x.rax; int bad = v2 < 0 && v2 > -4096;
        r.rax = bad ? -v2 : v2; r.rdx = 0xDEAD; r.rcx = r.rip; r.eflags = (r.eflags & ~1ul) | bad; r.orig_rax = -1; ptrace(PTRACE_SETREGS, k, 0, &r); continue;
      }
    }
    if (nr == 1) { fprintf(stderr, "[exit %lld, %d calls]\n", r.rdi, calls); kill(k, SIGKILL); waitpid(k, &st, 0); return (int)r.rdi; }
    long ret = 0; int fail = 0;
    if (nr == 396) {
      char path[64] = {0}; struct iovec l = {path, 63}, q = {(void *)r.rdi, 63}; process_vm_readv(k, &l, 1, &q, 1, 0);
      struct fs s; memset(&s, 0x5A, sizeof s); s.version = 0x20030518; s.bsize = 4096; s.fsid = 1; s.blocks = 100000; s.bfree = 5000; s.bavail = 400;
      int user = !strcmp(path, "/user"), ext = !strcmp(path, "/mnt/ext0"), usb = !strcmp(path, "/mnt/usb1");
      if (user) { s.fsid = 2; s.blocks = 223000000; s.bfree = 120000000; s.bavail = 102939453; }
      if (ext && strcmp(mode, "plain")) { s.fsid = 3; s.blocks = 488000000; s.bfree = 300000000; s.bavail = 290000000; }
      if (usb && strcmp(mode, "plain")) { s.fsid = 4; s.bsize = 32768; s.blocks = 1900000; s.bfree = s.bavail = 1000000; }
      if (!strcmp(mode, "full") && user) s.bavail = -5;
      if (!strcmp(mode, "junk")) { s.version = 7; }
      if (!strcmp(mode, "denied")) { fail = 1; ret = 13; }
      size_t sz = !strcmp(mode, "big") ? 2344 : 472;
      if (!fail) { struct iovec a = {&s, sz}, b = {(void *)r.rsi, sz}; if (process_vm_writev(k, &a, 1, &b, 1, 0) != (long)sz) return 7; }
    } else if (nr == 592) {
      int l[3] = {0, 0x2001, 0x60}; unsigned long cnt = !strcmp(mode, "loaded") ? 3 : 2;
      if (!strcmp(mode, "denied")) { fail = 1; ret = 1; }
      else { struct iovec a[2] = {{l, cnt * 4}, {&cnt, 8}}, b[2] = {{(void *)r.rdi, cnt * 4}, {(void *)r.rdx, 8}}; process_vm_writev(k, a, 2, b, 2, 0); }
    } else if (nr == 593) {
      unsigned long size; struct iovec a = {&size, 8}, b = {(void *)r.rsi, 8}; process_vm_readv(k, &a, 1, &b, 1, 0); if (size != 0x160) return 4;
      char nm[32] = {0}; strcpy(nm, r.rdi == 0 ? "eboot.bin" : r.rdi == 0x60 ? "libSceBgft.sprx" : "libkernel_sys.sprx");
      struct iovec x = {nm, 32}, y = {(void *)(r.rsi + 8), 32}; process_vm_writev(k, &x, 1, &y, 1, 0);
    } else if (nr == 591) {
      char nm[64] = {0}; struct iovec l = {nm, 63}, q = {(void *)r.rsi, 63}; process_vm_readv(k, &l, 1, &q, 1, 0);
      void *at = r.rdi == 0x2001 && !strcmp(nm, "sceKernelLoadStartModule") ? (void *)fake_load : (r.rdi == 0x60 && !strncmp(nm, "sceBgft", 7)) || (r.rdi == 0x61 && !strncmp(nm, "sceAppInst", 10)) ? (void *)1 : 0;
      if (!strcmp(mode, "missing") && strstr(nm, "Pause")) at = 0;
      if (!at) { fail = 1; ret = 3; } else { struct iovec a = {&at, 8}, b = {(void *)r.rdx, 8}; process_vm_writev(k, &a, 1, &b, 1, 0); }
    } else if (nr == 4) {
      char b[4096]; long len = r.rdx > 50 ? 50 : r.rdx; // short writes
      struct iovec l = {b, len}, q = {(void *)r.rsi, len}; process_vm_readv(k, &l, 1, &q, 1, 0); if (r.rdi != 1) return 6; fwrite(b, 1, len, stdout); ret = len; writes++;
    } else { fprintf(stderr, "unexpected call %ld\n", nr); return 5; }
    struct user_regs_struct z = r; z.orig_rax = 39; ptrace(PTRACE_SETREGS, k, 0, &z);
    ptrace(PTRACE_SYSCALL, k, 0, 0); waitpid(k, &st, 0);
    r.rax = ret; r.rdx = 0xDEAD; r.rcx = r.rip; r.eflags = (r.eflags & ~1ul) | (fail ? 1 : 0); r.orig_rax = -1; ptrace(PTRACE_SETREGS, k, 0, &r);
  }
}
