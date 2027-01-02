# pkgdrop-storage

The small program that PkgDrop starts on the PS4 to show its free space. It waits on port 9095 and answers each connection with one line of JSON: the size and free space of the console's drives. When nobody has asked for a minute, it ends. It lives in memory only: nothing is installed or written to the console. Anyone on your home network can read the free space while it runs, and nothing else.

- `storage.c` is the whole source. It uses only basic system calls with fixed numbers, so it doesn't depend on the system version.
- `make` builds `pkgdrop-storage.bin` (GoldHEN's BinLoader, port 9090) and `pkgdrop-storage.elf` (elfldr, port 9021). It needs clang, lld and llvm-objcopy.
- `sim.c` runs the files on x86-64 Linux with simulated PS4 system calls.
- PkgDrop carries the `.bin` in `Sources/PkgDropCore/StorageProgram.swift`. After a change, rebuild and run `python3 console/embed.py`.
- `probe.c` builds `pkgdrop-probe.bin`, a development check that PkgDrop doesn't use. It reports on port 9096 whether the console's own download service can be reached. It installs nothing. Tested only in `sim.c` so far.

The storage program is tested on a PS4 with system 13.50 and GoldHEN. License: MIT.
