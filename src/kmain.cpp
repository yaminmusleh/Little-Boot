// kmain.cpp - the C++ kernel entry point.
//
// Boot flow:
//   stage2.asm      real mode -> A20 -> GDT -> protected mode
//   entry.asm       TSS, IDT, PIC, PIT, terminal; fills the BootInfo; calls _start
//   crt0.asm        zero .bss, run constructors, call kmain(BootInfo*)
//   kmain()         serial, symbols, publishes the C++ hooks, enables interrupts,
//                   hands over to the assembly shell

#include "boot_info.hpp"
#include "crash_report.hpp"
#include "fmt.hpp"
#include "io.hpp"
#include "serial.hpp"
#include "symbols.hpp"

namespace lb
{
    BootInfo* g_boot_info = nullptr;

    namespace
    {
        void log(const LineBuf<128>& line)
        {
            serial::puts(line.c_str());
            serial::putc('\n');
        }

        // ---- 'crash cpp': nested C++ calls ending in a divide error, so the
        // ---- backtrace has real frame-pointer frames to show.
        [[gnu::noinline]] void crash_level3(std::uint32_t divisor)
        {
            volatile std::uint32_t n = 100;                 // both operands volatile:
            volatile std::uint32_t d = divisor;             // the compiler must emit a real DIV
            volatile std::uint32_t result = n / d;          // #DE
            (void)result;
        }

        [[gnu::noinline]] void crash_level2(std::uint32_t divisor)
        {
            crash_level3(divisor);
            asm volatile("");       // keep this a real call, not a tail call
        }

        [[gnu::noinline]] void crash_level1(std::uint32_t divisor)
        {
            crash_level2(divisor);
            asm volatile("");
        }
    }
}

extern "C" void kernel_serial_log(const char* message)
{
    lb::serial::puts("[shell] ");
    lb::serial::puts(message);
    lb::serial::putc('\n');
}

extern "C" void kernel_crash_test(std::uint32_t kind)
{
    (void)kind;                 // only kind 0 exists so far
    lb::crash_level1(0);
}

extern "C" [[noreturn]] void kmain(lb::BootInfo* bi)
{
    using namespace lb;

    g_boot_info = bi;
    if (bi->magic != kBootInfoMagic)
        halt_forever();         // cannot even find the shell

    bi->serial_ready = serial::init() ? 1 : 0;

    LineBuf<128> l;
    log(l);
    l.str("[kernel] Little Boot C++ kernel entered (kmain)");
    log(l); l.clear();

    l.str("[kernel] stage 2 image 0x").hex(bi->stage2_start).str("-0x").hex(bi->stage2_end)
     .str(", RAM ").dec(bi->mem_kb / 1024).str(" MB, stack top 0x").hex(bi->stack_top);
    log(l); l.clear();

    if (symbols::init(bi->symtab_addr))
        l.str("[kernel] symbol table: ").dec(symbols::count()).str(" entries");
    else
        l.str("[kernel] symbol table: NOT FOUND (backtraces will show raw addresses)");
    log(l); l.clear();

    // Publish the hooks the assembly crash path and the shell call into.
    bi->fn_crash_report = reinterpret_cast<std::uint32_t>(&kernel_crash_report);
    bi->fn_panic_page   = reinterpret_cast<std::uint32_t>(&kernel_panic_page);
    bi->fn_serial_log   = reinterpret_cast<std::uint32_t>(&kernel_serial_log);
    bi->fn_crash_test   = reinterpret_cast<std::uint32_t>(&kernel_crash_test);
    bi->fn_trace_strip  = reinterpret_cast<std::uint32_t>(&kernel_trace_strip);
    bi->kernel_ready    = 1;            // last: the hooks above are now valid

    l.str("[kernel] hooks installed, interrupts on, starting shell");
    log(l);

    asm volatile("sti");
    reinterpret_cast<void (*)()>(bi->shell_entry)();
    halt_forever();
}
