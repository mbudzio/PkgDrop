# pkgdrop-storage

The small program that PkgDrop sends to the PS4 when you press "Check space". It reads the size and free space of the console's drives, hands the result to the Mac and ends. It stays in memory only: nothing is installed or written to the console.

- `storage.c` is the whole source. It uses only basic system calls with fixed numbers, so it doesn't depend on the system version.
- `make` builds `pkgdrop-storage.bin` (GoldHEN's BinLoader, port 9090) and `pkgdrop-storage.elf` (elfldr, port 9021). It needs clang, lld and llvm-objcopy.
- `sim.c` runs both files on x86-64 Linux with simulated PS4 system calls.
- PkgDrop carries the `.bin` in `Sources/PkgDropCore/StorageProgram.swift`. After a change, rebuild and run `python3 console/embed.py`.

Tested on a PS4 with system 13.50 and GoldHEN. License: MIT.
