#pragma once

#include <cstddef>
#include <cstdint>

namespace lb
{
    // ------------------------------------------------------------------
    //  Physical memory map (flat, no paging yet).  Keep in sync with
    //  entry.asm / tss.asm / kernel.ld.
    //
    //    0x00007C00  stage 1 (boot sector)
    //    0x00008000  stage 2   (NASM)  up to 0x20000   (96 KB)
    //    0x00020000  kernel    (C++)   up to 0x40000   (128 KB)
    //    0x00040000  symbol table      up to 0x70000
    //    0x0007D000  panic stack  (8 KB,  top = 0x7F000)
    //    0x0007F000  #DF task stack (4 KB, top = 0x80000)
    //    0x00090000  main kernel stack top (grows down)
    // ------------------------------------------------------------------
    constexpr std::uint32_t kStage2Base      = 0x00008000;
    constexpr std::uint32_t kKernelBase      = 0x00020000;
    constexpr std::uint32_t kSymbolTableBase = 0x00040000;
    constexpr std::uint32_t kPanicStackTop   = 0x0007F000;
    constexpr std::uint32_t kDfStackTop      = 0x00080000;
    constexpr std::uint32_t kMainStackTop    = 0x00090000;

    constexpr std::uint32_t kBootInfoMagic   = 0x4942424C;   // "LBBI" (little endian)
    constexpr std::uint32_t kKernelCodeSel   = 0x08;

    // Handed to kmain() by entry.asm.  The first half is filled in by the
    // assembly side, the second half ("hooks") by kmain() so the assembly
    // crash path can call into C++ without knowing any C++ addresses.
    // Must match BI_* in entry.asm.
    struct BootInfo
    {
        // ---- filled by entry.asm ----
        std::uint32_t magic;            //  0  kBootInfoMagic
        std::uint32_t version;          //  4
        std::uint32_t stage2_start;     //  8
        std::uint32_t stage2_end;       // 12  first byte after the assembly image
        std::uint32_t mem_kb;           // 16  installed RAM in KB (CMOS)
        std::uint32_t shell_entry;      // 20  void shell_main()  (never returns)
        std::uint32_t symtab_addr;      // 24  symbol table image (see symbols.hpp)
        std::uint32_t stack_top;        // 28  top of the main kernel stack

        // ---- filled by kmain() ----
        std::uint32_t kernel_ready;     // 32  1 once the hooks below are valid
        std::uint32_t serial_ready;     // 36  1 if COM1 answered
        std::uint32_t fn_crash_report;  // 40  void (const ExceptionFrame*)   serial dump
        std::uint32_t fn_panic_page;    // 44  void (const ExceptionFrame*)   panic page 2
        std::uint32_t fn_serial_log;    // 48  void (const char*)             shell 'slog'
        std::uint32_t fn_crash_test;    // 52  void (std::uint32_t kind)      shell 'crash cpp'
        std::uint32_t fn_trace_strip;   // 56  void (const ExceptionFrame*)   one-line trace on panic page 1
    };

    static_assert(sizeof(BootInfo) == 60);
    static_assert(offsetof(BootInfo, shell_entry) == 20);
    static_assert(offsetof(BootInfo, kernel_ready) == 32);
    static_assert(offsetof(BootInfo, fn_crash_report) == 40);
    static_assert(offsetof(BootInfo, fn_crash_test) == 52);
    static_assert(offsetof(BootInfo, fn_trace_strip) == 56);

    extern BootInfo* g_boot_info;   // set first thing in kmain()
}
