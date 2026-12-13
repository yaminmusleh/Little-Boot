#pragma once

#include <cstdint>

namespace lb::symbols
{
    // The symbol table is generated at build time by tools/mksyms.py from the
    // NASM map file (assembly code) and `nm` (C++ code), sorted by address, and
    // loaded by stage 1 right after the kernel.
    //
    //   header   : u32 magic 'LBSY', u32 count, u32 entries_off, u32 strings_off
    //   entries  : count * { u32 address, u32 name_offset }   sorted by address
    //   strings  : NUL-terminated names (offsets are from strings_off)
    constexpr std::uint32_t kMagic = 0x5953424C;     // bytes "LBSY"

    bool init(std::uint32_t table_addr);             // false: no table / bad magic
    std::uint32_t count();

    // Nearest symbol at or below `addr`.  Returns nullptr if there is none or
    // the nearest one is implausibly far away (the address is not in code).
    const char* lookup(std::uint32_t addr, std::uint32_t& offset);
}
