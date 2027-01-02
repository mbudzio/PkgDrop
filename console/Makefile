CF := --target=x86_64-unknown-freebsd9 -std=c11 -Os -Wall -Wextra -Werror -ffreestanding -fno-builtin -nostdlib -fPIE \
      -fno-stack-protector -fno-asynchronous-unwind-tables -mno-sse -mno-red-zone
LF := -m elf_x86_64 -pie --no-dynamic-linker -z max-page-size=0x4000 --build-id=none -T link.x -e _start
OBJCOPY ?= llvm-objcopy-18

all: pkgdrop-storage.elf pkgdrop-storage.bin pkgdrop-probe.bin

pkgdrop-storage.elf: storage.c link.x
	clang $(CF) -c storage.c -o a.o
	ld.lld $(LF) a.o -o $@

pkgdrop-storage.bin: storage.c link.x
	clang $(CF) -DSHARED_PROCESS -c storage.c -o b.o
	ld.lld $(LF) b.o -o b.elf
	$(OBJCOPY) -O binary -j .text b.elf $@

pkgdrop-probe.bin: probe.c link.x
	clang $(CF) -c probe.c -o p.o
	ld.lld $(LF) p.o -o p.elf
	$(OBJCOPY) -O binary -j .text p.elf $@
