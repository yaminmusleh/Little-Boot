#!/usr/bin/env python3
"""
mksyms.py - build the kernel symbol table (symbols.bin) for backtraces.

  mksyms.py <stage2.map> <kernel.elf> <symbols.bin>

Sources
  * stage2.map  NASM `[map symbols ...]` output of the assembly image
  * kernel.elf  the C++ kernel, read with `nm -C`

Output format (little endian), see src/symbols.hpp
  u32 magic 'LBSY', u32 count, u32 entries_off, u32 strings_off
  count * { u32 address, u32 name_off }   sorted by address
  NUL-terminated names
"""
import re
import struct
import subprocess
import sys

MAGIC = 0x5953424C   # bytes "LBSY"


def asm_symbols(map_path):
    """Code/data labels of the NASM image: 'name -> address' (no locals, no equ)."""
    syms = []
    in_section = False
    row = re.compile(r'^\s+([0-9A-Fa-f]+)\s+([0-9A-Fa-f]+)\s+(\S+)\s*$')
    for line in open(map_path, errors='replace'):
        if line.startswith('---- Section'):
            in_section = True
            continue
        if line.startswith('---- No Section'):
            in_section = False
            continue
        if not in_section:
            continue
        m = row.match(line)
        if not m:
            continue
        name = m.group(3)
        if '.' in name:                  # NASM local label: shell_execute.found
            continue
        syms.append((int(m.group(2), 16), name))
    return syms


def kernel_symbols(elf_path):
    """Text symbols of the C++ kernel, demangled and without argument lists."""
    out = subprocess.check_output(['nm', '-C', '-n', '--defined-only', elf_path], text=True)
    syms = []
    for line in out.splitlines():
        parts = line.split(None, 2)
        if len(parts) != 3:
            continue
        addr, kind, name = parts
        if kind not in ('T', 't', 'W', 'w'):
            continue
        if name.startswith('__kernel_'):
            continue
        name = name.replace('(anonymous namespace)::', '')
        name = re.sub(r' \[clone .*?\]', '', name)
        name = name.split('(')[0]        # drop the argument list
        if '.' in name:                  # asm local labels such as _start.hang
            continue
        syms.append((int(addr, 16), name))
    return syms


def main():
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    map_path, elf_path, out_path = sys.argv[1:]

    syms = asm_symbols(map_path) + kernel_symbols(elf_path)
    syms.sort(key=lambda s: s[0])

    # Drop exact duplicates; keep aliases at the same address (first one wins
    # in the binary search, any is fine for display).
    seen, unique = set(), []
    for addr, name in syms:
        if (addr, name) not in seen:
            seen.add((addr, name))
            unique.append((addr, name))

    strings = bytearray()
    entries = bytearray()
    for addr, name in unique:
        entries += struct.pack('<II', addr, len(strings))
        strings += name.encode() + b'\0'

    header_size = 16
    entries_off = header_size
    strings_off = entries_off + len(entries)
    blob = struct.pack('<IIII', MAGIC, len(unique), entries_off, strings_off) + entries + strings

    with open(out_path, 'wb') as f:
        f.write(blob)
    print(f'Symbol table: {len(unique)} symbols, {len(blob)} bytes')


if __name__ == '__main__':
    main()
